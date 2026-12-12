import Foundation
import Darwin
import SwiftUI

struct ChatModel: Identifiable, Equatable {
    let id: String
    let name: String
    var efforts: [ReasoningEffort]? = nil
    var speeds: [SpeedTier]? = nil
}

/// Тариф скорости ответа. Пусто — обычная скорость CLI без наценки за ускорение.
enum SpeedTier: String, CaseIterable, Codable {
    case fast, ultra

    var title: String {
        switch self {
        case .fast: return L("Быстрая")
        case .ultra: return L("Ультрабыстрая")
        }
    }
    /// Codex принимает тариф в `service_tier`: каталог моделей называет ускорение «priority».
    var codexServiceTier: String { self == .ultra ? "ultrafast" : "priority" }
    init?(codexServiceTier id: String) {
        switch id {
        case "priority", "fast": self = .fast
        case "ultrafast": self = .ultra
        default: return nil
        }
    }
}

enum ReasoningEffort: String, CaseIterable, Codable {
    case none, minimal, low, medium, high, xhigh, max, ultra

    var title: String {
        switch self {
        case .none: return L("Без усиления")
        case .minimal: return L("Минимальное")
        case .low: return L("Низкое")
        case .medium: return L("Среднее")
        case .high: return L("Высокое")
        case .xhigh: return L("Очень высокое")
        case .max: return L("Максимальное")
        case .ultra: return L("Ультра")
        }
    }
}

// A picker can appear in several cards at once. Share the discovery and keep
// the last successful reply when the desktop goes offline.
private final class CLIModelCatalog: ObservableObject {
    static let shared = CLIModelCatalog()
    private let lock = NSLock()
    private var snapshots: [String:[ChatModel]] = [:]
    private var attempted: [String:TimeInterval] = [:]
    @Published private(set) var version = 0

    func snapshot(_ engine: Engine) -> [ChatModel]? {
        lock.lock(); defer { lock.unlock() }
        return snapshots[engine.rawValue]
    }

    func refresh(_ engine: Engine) {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        if let prior = attempted[engine.rawValue], now-prior < 295 { lock.unlock(); return }
        attempted[engine.rawValue] = now
        lock.unlock()
        DispatchQueue.global(qos:.utility).async {
            guard let models = try? Self.query(engine), !models.isEmpty else { return }
            self.lock.lock()
            let changed = self.snapshots[engine.rawValue] != models
            self.snapshots[engine.rawValue] = models
            self.lock.unlock()
            if changed { DispatchQueue.main.async { self.version += 1 } }
        }
    }

    private static func query(_ engine: Engine) throws -> [ChatModel] {
        let process = Process(), output = Pipe(), input = Pipe()
        process.executableURL = try LocalCLI.path(engine)
        process.environment = LocalCLI.environment()
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:folder) }
        process.currentDirectoryURL = folder
        process.arguments = engine == .codex ? ["debug","models"] :
            ["-p","--input-format","stream-json","--output-format","stream-json","--verbose","--no-session-persistence",
             "--tools","","--disable-slash-commands","--strict-mcp-config","--setting-sources","","--settings",#"{"disableAllHooks":true}"#]
        process.standardOutput = output; process.standardError = FileHandle.nullDevice; process.standardInput = input
        let writer = input.fileHandleForWriting
        guard fcntl(writer.fileDescriptor,F_SETNOSIGPIPE,1) != -1 else { return [] }
        try process.run()
        let deadline = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline:.now()+15,execute:deadline)
        defer { deadline.cancel(); if process.isRunning { process.terminate() } }
        if engine == .claude {
            try writer.write(contentsOf:Data((#"{"type":"control_request","request_id":"acc-models","request":{"subtype":"initialize"}}"# + "\n").utf8))
        }
        try writer.close()
        let bytes = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return [] }
        if engine == .codex { return ChatModels.decodeCatalog(bytes) }
        for line in bytes.split(separator:10) {
            guard let frame = try? JSONSerialization.jsonObject(with:Data(line)) as? [String:Any],
                  frame["type"] as? String == "control_response", let reply = frame["response"] as? [String:Any],
                  reply["request_id"] as? String == "acc-models", reply["subtype"] as? String == "success",
                  let body = reply["response"] as? [String:Any], let rows = body["models"] as? [[String:Any]] else { continue }
            return rows.compactMap { row -> ChatModel? in
                guard let alias = row["value"] as? String, alias != "default",
                      let name = row["displayName"] as? String else { return nil }
                let id = row["resolvedModel"] as? String ?? alias
                guard id.range(of:#"^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$"#,options:.regularExpression) != nil else { return nil }
                return ChatModel(id:id,name:name,
                                 efforts:(row["supportedEffortLevels"] as? [String] ?? []).compactMap(ReasoningEffort.init(rawValue:)),
                                 speeds:row["supportsFastMode"] as? Bool == true ? [.fast] : [])
            }
        }
        return []
    }
}

enum ChatModels {
    private struct Catalog: Decodable {
        struct Item: Decodable {
            struct Level: Decodable { let effort: String }
            struct Tier: Decodable { let id: String }
            let slug: String
            let display_name: String
            let visibility: String
            let priority: Int
            let supported_reasoning_levels: [Level]?
            let service_tiers: [Tier]?
        }
        let models: [Item]
    }
    static func decodeCatalog(_ bytes: Data) -> [ChatModel] {
        guard let catalog = try? JSONDecoder().decode(Catalog.self,from:bytes) else { return [] }
        return catalog.models.filter { $0.visibility == "list" }.sorted { $0.priority < $1.priority }
            .map { item in
                ChatModel(id:item.slug,name:item.display_name,
                          efforts:item.supported_reasoning_levels?.compactMap { ReasoningEffort(rawValue:$0.effort) },
                          speeds:item.service_tiers?.compactMap { SpeedTier(codexServiceTier:$0.id) })
            }
    }
    private static let codex: [ChatModel] = {
        let fm = FileManager.default
        let path = ProcessInfo.processInfo.environment["CODEX_HOME"].map(URL.init(fileURLWithPath:))
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        if let data = try? Data(contentsOf:path.appendingPathComponent("models_cache.json")) {
            let models = decodeCatalog(data)
            if !models.isEmpty { return models }
        }
        guard let binary = try? LocalCLI.path(.codex) else { return [] }
        let process = Process(), output = Pipe()
        process.executableURL = binary
        process.arguments = ["debug","models","--bundled"]
        process.standardOutput = output; process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        let bytes = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? decodeCatalog(bytes) : []
    }()
    static func choices(_ engine: Engine) -> [ChatModel] {
        if let models = CLIModelCatalog.shared.snapshot(engine) {
            return engine == .claude ? [ChatModel(id:"sonnet",name:"Sonnet · автоматически")] + models.filter { $0.id != "sonnet" } : models
        }
        if engine == .codex { return codex }
        return ["sonnet","opus","fable","haiku"].map { ChatModel(id:$0,name:"Claude " + $0.capitalized) }
    }
    static func title(_ id: String?, for engine: Engine) -> String {
        guard let id else { return L("По умолчанию CLI") }
        return choices(engine).first { $0.id == id }?.name ?? id
    }
    static func efforts(for engine: Engine, model: String?) -> [ReasoningEffort] {
        if engine == .claude { return choices(engine).first { $0.id == model }?.efforts ?? [.low,.medium,.high,.xhigh,.max] }
        return choices(engine).first { $0.id == model }?.efforts ?? [.low,.medium,.high,.xhigh]
    }
    /// Fast mode Claude Code доступен только на Opus: CLI проверяет `opus-5` и `opus-4-8`.
    private static func claudeSupportsFastMode(_ model: String?) -> Bool {
        guard let name = model?.lowercased() else { return false }
        return name == "opus" || name.contains("opus-5") || name.contains("opus-4-8")
    }
    static func speeds(for engine: Engine, model: String?) -> [SpeedTier] {
        if engine == .claude { return choices(engine).first { $0.id == model }?.speeds ?? (claudeSupportsFastMode(model) ? [.fast] : []) }
        return choices(engine).first { $0.id == model }?.speeds ?? []
    }
}
struct AgentModelDefaults: Codable, Equatable {
    var model: String?
    var effort: ReasoningEffort?
    var speed: SpeedTier?
}
extension Area {
    subscript(defaultsFor engine: Engine) -> AgentModelDefaults {
        get { modelDefaults?[engine.rawValue] ?? AgentModelDefaults() }
        set {
            var values = modelDefaults ?? [:]
            values[engine.rawValue] = newValue
            modelDefaults = values
        }
    }
    mutating func setDefaultModel(_ model:String?, for engine:Engine) {
        var settings = self[defaultsFor:engine]
        settings.model = model
        let resolved = model ?? ChatModels.choices(engine).first?.id
        if let chosen = settings.effort, !ChatModels.efforts(for:engine,model:resolved).contains(chosen) { settings.effort = nil }
        if let chosen = settings.speed, !ChatModels.speeds(for:engine,model:resolved).contains(chosen) { settings.speed = nil }
        self[defaultsFor:engine] = settings
    }
}
enum EffortChoice: Hashable {
    case inherit, automatic, level(ReasoningEffort)
}
/// Выбор скорости в карточке: как у агента, обычная или конкретный тариф ускорения.
enum SpeedChoice: Hashable {
    case inherit, standard, tier(SpeedTier)
}
extension Card {
    func modelOverride(for engine:Engine) -> String? { engine == .codex ? codexModel : claudeModel }
    func model(for engine: Engine, area:Area? = nil) -> String? {
        modelOverride(for:engine) ?? area?[defaultsFor:engine].model ?? ChatModels.choices(engine).first?.id
    }
    mutating func setModel(_ model: String?, for engine: Engine, area:Area? = nil) {
        if engine == .codex { codexModel = model } else { claudeModel = model }
        if case .level(let level) = effortChoice(for:engine), !ChatModels.efforts(for:engine,model:self.model(for:engine,area:area)).contains(level) {
            setEffort(nil,for:engine)
        }
        if case .tier(let tier) = speedChoice(for:engine), !ChatModels.speeds(for:engine,model:self.model(for:engine,area:area)).contains(tier) {
            setSpeed(nil,for:engine)
        }
    }
    func effortChoice(for engine:Engine) -> EffortChoice {
        if automaticEffortFor?.contains(engine) == true { return .automatic }
        return (engine == .codex ? codexEffort : claudeEffort).map(EffortChoice.level) ?? .inherit
    }
    func effort(for engine: Engine, area:Area? = nil) -> ReasoningEffort? {
        let value: ReasoningEffort?
        switch effortChoice(for:engine) {
        case .automatic: return nil
        case .inherit: value = area?[defaultsFor:engine].effort
        case .level(let chosen): value = chosen
        }
        guard let value, ChatModels.efforts(for:engine,model:model(for:engine,area:area)).contains(value) else { return nil }
        return value
    }
    mutating func setEffort(_ effort: ReasoningEffort?, for engine: Engine) {
        automaticEffortFor?.remove(engine)
        if engine == .codex { codexEffort = effort } else { claudeEffort = effort }
    }
    mutating func chooseEffort(_ choice:EffortChoice, for engine:Engine) {
        if case .level(let level) = choice { setEffort(level,for:engine); return }
        setEffort(nil,for:engine)
        if choice == .automatic { automaticEffortFor = (automaticEffortFor ?? []).union([engine]) }
    }
    func speedOverride(for engine:Engine) -> SpeedTier? { engine == .codex ? codexSpeed : claudeSpeed }
    func speedChoice(for engine:Engine) -> SpeedChoice {
        if standardSpeedFor?.contains(engine) == true { return .standard }
        return speedOverride(for:engine).map(SpeedChoice.tier) ?? .inherit
    }
    func speed(for engine: Engine, area:Area? = nil) -> SpeedTier? {
        let value: SpeedTier?
        switch speedChoice(for:engine) {
        case .standard: return nil
        case .inherit: value = area?[defaultsFor:engine].speed
        case .tier(let chosen): value = chosen
        }
        guard let value, ChatModels.speeds(for:engine,model:model(for:engine,area:area)).contains(value) else { return nil }
        return value
    }
    mutating func setSpeed(_ speed: SpeedTier?, for engine: Engine) {
        standardSpeedFor?.remove(engine)
        if engine == .codex { codexSpeed = speed } else { claudeSpeed = speed }
    }
    mutating func chooseSpeed(_ choice:SpeedChoice, for engine:Engine) {
        if case .tier(let tier) = choice { setSpeed(tier,for:engine); return }
        setSpeed(nil,for:engine)
        if choice == .standard { standardSpeedFor = (standardSpeedFor ?? []).union([engine]) }
    }
}
struct ChatEffortPicker: View {
    let engine: Engine
    let model: String?
    var inherited: String? = nil
    @Binding var selection: EffortChoice
    var body: some View {
        Picker(L("Усиление"),selection:$selection) {
            if let inherited { Text(L("Как у агента · ") + inherited).tag(EffortChoice.inherit) }
            Text(L("Авто")).tag(EffortChoice.automatic)
            ForEach(ChatModels.efforts(for:engine,model:model),id:\.self) { effort in
                Text(effort == .ultra ? L("Ультра · с делегированием") : effort.title).tag(EffortChoice.level(effort))
            }
        }.fixedSize().help(L("Уровень рассуждения для %@",engine.rawValue))
            .accessibilityLabel(L("Усиление %@",engine.rawValue))
    }
}

/// Пикер скорости показывается только у моделей, которым CLI даёт тариф ускорения.
struct ChatSpeedPicker: View {
    let engine: Engine
    let model: String?
    var inherited: String? = nil
    @Binding var selection: SpeedChoice
    var body: some View {
        Picker(L("Скорость"),selection:$selection) {
            if let inherited { Text(L("Как у агента · ") + inherited).tag(SpeedChoice.inherit) }
            Text(L("Обычная")).tag(SpeedChoice.standard)
            ForEach(ChatModels.speeds(for:engine,model:model),id:\.self) { tier in
                Text(tier.title).tag(SpeedChoice.tier(tier))
            }
        }.fixedSize().help(L("Скорость ответа для %@: ускорение расходует лимит быстрее",engine.rawValue))
            .accessibilityLabel(L("Скорость %@",engine.rawValue))
    }
}

struct ChatModelPicker: View {
    @ObservedObject private var catalog = CLIModelCatalog.shared
    let engine: Engine
    let selection: String?
    var resetLabel: String = L("По умолчанию")
    var usesDefault = false
    let choose: (String?) -> Void
    @ViewState private var custom = false
    @ViewState private var name = ""
    var body: some View {
        Menu {
            Button { choose(nil) } label:{
                if usesDefault { Label(resetLabel,systemImage:"checkmark") } else { Text(resetLabel) }
            }
            Divider()
            ForEach(ChatModels.choices(engine)) { model in
                Button { choose(model.id) } label:{
                    if !usesDefault && selection == model.id { Label(model.name,systemImage:"checkmark") } else { Text(model.name) }
                }
            }
            Divider()
            Button(L("Другая модель…")){ name = selection ?? ""; custom = true }
        } label:{
            HStack(spacing:4) { Image(systemName:"cpu"); Text(ChatModels.title(selection,for:engine)).lineLimit(1) }
                .font(.system(size:12,weight:.semibold)).foregroundStyle(Color.pine)
        }.menuStyle(.borderlessButton).fixedSize().help(L("Модель для %@",engine.rawValue)).accessibilityLabel(L("Модель %@",engine.rawValue))
            .task(id:engine.rawValue) {
                while !Task.isCancelled {
                    catalog.refresh(engine)
                    try? await Task.sleep(nanoseconds:300_000_000_000)
                }
            }
            .alert(L("Модель %@",engine.rawValue),isPresented:$custom) {
                TextField(L("Идентификатор модели"),text:$name)
                Button(L("Отмена"),role:.cancel){}
                Button(L("Применить")){ choose(name.trim) }.disabled(name.trim.isEmpty || name.trim.contains(where:{ $0.isWhitespace }) || name.trim.hasPrefix("-"))
            } message:{ Text(L("Введи идентификатор модели, доступной в твоём CLI.")) }
    }
}
