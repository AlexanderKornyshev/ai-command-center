import Foundation

/// Разобранный файл обмена: настройки агента и все замены, которые получатель видит до сохранения.
struct AgentImport: Identifiable {
    let id = UUID()
    /// Настройки из файла по правилам обмена: «Подтверждать за меня» понижено до «По запросу».
    var agent: Area
    /// Версия приложения автора, если она была в файле.
    var app: String?
    /// Пропуски и замены, выполненные при чтении файла.
    var notes: [String] = []
    /// Движки, у которых в файле стоит «Подтверждать за меня».
    var automaticApprovals: [Engine] = []
    /// Движки, чья модель сохранена без проверки: каталог моделей недоступен.
    var uncheckedModels: [Engine] = []

    /// Итоговые настройки: автоподтверждение возвращается только по явному выбору получателя.
    func resolved(acceptingAutomaticApprovals: Bool) -> Area {
        guard acceptingAutomaticApprovals else { return agent }
        var area = agent
        for engine in automaticApprovals { area.setApprovalPolicy(.automatic,for:engine) }
        return area
    }
}

/// Формат «.aiagent»: один файл — настройки одного агента. Объявлен отдельно от workspace.json
/// и имеет собственную версию, поэтому схема доски при обмене не меняется.
enum AgentTransfer {
    static let format = "buro-agent"
    static let version = 1
    static let fileExtension = "aiagent"
    static let typeIdentifier = "app.aicommandcenter.desktop.agent-file"
    static let sizeLimit = 1 << 20
    /// Указания агента переносит поле rules, поэтому ключа rules в prompts нет.
    static let promptKeys = PromptPart.allCases.filter { $0 != .rules }.map(\.rawValue)
    private static let agentFields = ["name","agent","kind","rules","prompts","portrait","tileRGB",
                                      "defaultEngine","modelDefaults","team","reviewWorker","rounds","approvalPolicies"]

    // MARK: Экспорт

    static func payload(_ agent: Area, app: String? = AppVersion.current?.version) -> [String:Any] {
        var fields: [String:Any] = ["name":agent.name,"agent":agent.agent,"kind":agent.kind.rawValue]
        if !agent.rules.isEmpty { fields["rules"] = agent.rules }
        let prompts = (agent.prompts ?? [:]).filter { promptKeys.contains($0.key) }
        if !prompts.isEmpty { fields["prompts"] = prompts }
        if let portrait = agent.portrait { fields["portrait"] = portrait }
        if let rgb = agent.tileRGB { fields["tileRGB"] = rgb }
        if let engine = agent.defaultEngine { fields["defaultEngine"] = engine.rawValue }
        var defaults: [String:Any] = [:]
        for engine in Engine.allCases {
            let settings = agent.modelDefaults?[engine.rawValue]
            var entry: [String:Any] = [:]
            if let model = settings?.model { entry["model"] = model }
            if let effort = settings?.effort { entry["effort"] = effort.rawValue }
            if let speed = settings?.speed { entry["speed"] = speed.rawValue }
            if !entry.isEmpty { defaults[engine.rawValue] = entry }
        }
        if !defaults.isEmpty { fields["modelDefaults"] = defaults }
        if let team = agent.team { fields["team"] = team.rawValue }
        if let worker = agent.reviewWorker { fields["reviewWorker"] = worker.rawValue }
        if let rounds = agent.rounds { fields["rounds"] = rounds }
        var policies: [String:Any] = [:]
        for engine in Engine.allCases {
            if let policy = agent.approvalPolicies?[engine.rawValue] { policies[engine.rawValue] = policy.rawValue }
        }
        if !policies.isEmpty { fields["approvalPolicies"] = policies }
        var root: [String:Any] = ["format":format,"version":version,"agent":fields]
        if let app, !app.isEmpty { root["app"] = app }
        return root
    }

    static func data(for agent: Area, app: String? = AppVersion.current?.version) throws -> Data {
        try JSONSerialization.data(withJSONObject:payload(agent,app:app),
                                   options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes])
    }

    /// Безопасное имя файла «исполнитель — область.aiagent».
    static func filename(for agent: Area) -> String {
        let forbidden = CharacterSet(charactersIn:"/\\:*?\"<>|").union(.controlCharacters)
        let parts = [agent.agent,agent.name].map { $0.components(separatedBy:forbidden).joined(separator:" ").trim }
        let title = parts.filter { !$0.isEmpty }.joined(separator:" — ")
        return (title.isEmpty ? L("Агент") : title) + "." + fileExtension
    }

    // MARK: Импорт

    static func read(contentsOf url: URL, catalogue: (Engine) -> [ChatModel] = ChatModels.choices) throws -> AgentImport {
        if let size = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize, size > sizeLimit { throw oversize(size) }
        return try decode(Data(contentsOf:url),catalogue:catalogue)
    }

    static func decode(_ bytes: Data, catalogue: (Engine) -> [ChatModel] = ChatModels.choices) throws -> AgentImport {
        guard bytes.count <= sizeLimit else { throw oversize(bytes.count) }
        guard let parsed = try? JSONSerialization.jsonObject(with:bytes), let root = parsed as? [String:Any] else {
            throw BuroError(L("Файл не читается: ожидается объект JSON формата «%@».",format))
        }
        guard let declared = try string(root,"format",at:"format") else { throw BuroError(L("В файле нет поля format.")) }
        guard declared == format else {
            throw BuroError(L("Файл другого формата: format = «%@», нужен «%@».",declared,format))
        }
        guard let fileVersion = try integer(root,"version",at:"version") else { throw BuroError(L("В файле нет поля version.")) }
        guard fileVersion == version else {
            throw BuroError(L("Версия формата %d не поддерживается: приложение читает версию %d.",fileVersion,version))
        }
        guard let fields = try object(root,"agent",at:"agent") else { throw BuroError(L("В файле нет объекта agent.")) }
        guard let name = try string(fields,"name",at:"agent.name")?.trim, !name.isEmpty else {
            throw BuroError(L("Поле agent.name обязательно и не может быть пустым."))
        }
        guard let person = try string(fields,"agent",at:"agent.agent")?.trim, !person.isEmpty else {
            throw BuroError(L("Поле agent.agent обязательно и не может быть пустым."))
        }
        guard let kindName = try string(fields,"kind",at:"agent.kind") else { throw BuroError(L("Поле agent.kind обязательно.")) }
        guard let kind = RoleKind(rawValue:kindName) else {
            throw BuroError(L("Недопустимое значение поля agent.kind: «%@». Доступно: ",kindName) + RoleKind.allCases.map(\.rawValue).joined(separator:", ") + ".")
        }
        var area = Area(name:name,agent:person,kind:kind)
        var result = AgentImport(agent:area,app:try string(root,"app",at:"app"))

        area.rules = try string(fields,"rules",at:"agent.rules") ?? ""

        if let prompts = try object(fields,"prompts",at:"agent.prompts") {
            var values: [String:String] = [:]
            for key in prompts.keys.sorted() {
                guard let text = prompts[key] as? String else { throw BuroError(L("Поле agent.prompts.%@ должно быть строкой.",key)) }
                if key == PromptPart.rules.rawValue {
                    result.notes.append(L("Ключ prompts.rules пропущен: указания агента переносит поле rules."))
                } else if PromptPart(rawValue:key) == nil {
                    result.notes.append(L("Ключ промпта «%@» пропущен: приложение его не знает.",key))
                } else {
                    values[key] = text
                }
            }
            if !values.isEmpty { area.prompts = values }
        }

        if let portrait = try string(fields,"portrait",at:"agent.portrait") {
            if Portrait.keys.contains(portrait) { area.portrait = portrait }
            else { result.notes.append(L("Портрет «%@» неизвестен: оставлено оформление по типу роли.",portrait)) }
        }
        if let rgb = try integer(fields,"tileRGB",at:"agent.tileRGB") {
            guard (0...0xFFFFFF).contains(rgb) else {
                throw BuroError(L("Поле agent.tileRGB вне диапазона 0…16777215: %d.",rgb))
            }
            area.tileRGB = rgb
        }

        area.defaultEngine = try engine(fields,"defaultEngine")
        if let defaults = try object(fields,"modelDefaults",at:"agent.modelDefaults") {
            for key in defaults.keys.sorted() {
                guard let engine = Engine(rawValue:key) else {
                    throw BuroError(L("Недопустимый движок в agent.modelDefaults: «%@». Доступно: ",key) + Engine.allCases.map(\.rawValue).joined(separator:", ") + ".")
                }
                guard let entry = defaults[key] as? [String:Any] else {
                    throw BuroError(L("Поле agent.modelDefaults.%@ должно быть объектом.",key))
                }
                var settings = AgentModelDefaults()
                if let model = try string(entry,"model",at:"agent.modelDefaults.\(key).model") {
                    guard !model.trim.isEmpty else { throw BuroError(L("Поле agent.modelDefaults.%@.model не может быть пустым.",key)) }
                    settings.model = model
                }
                if let level = try string(entry,"effort",at:"agent.modelDefaults.\(key).effort") {
                    guard let effort = ReasoningEffort(rawValue:level) else {
                        throw BuroError(L("Недопустимое значение поля agent.modelDefaults.%@.effort: «%@».",key,level))
                    }
                    settings.effort = effort
                }
                if let tier = try string(entry,"speed",at:"agent.modelDefaults.\(key).speed") {
                    guard let speed = SpeedTier(rawValue:tier) else {
                        throw BuroError(L("Недопустимое значение поля agent.modelDefaults.%@.speed: «%@».",key,tier))
                    }
                    settings.speed = speed
                }
                area[defaultsFor:engine] = settings
            }
            for engine in Engine.allCases { result.check(engine,in:&area,catalogue:catalogue) }
        }

        if let value = try string(fields,"team",at:"agent.team") {
            guard let team = TeamMode(rawValue:value) else {
                throw BuroError(L("Недопустимое значение поля agent.team: «%@». Доступно: ",value) + TeamMode.allCases.map(\.rawValue).joined(separator:", ") + ".")
            }
            area.team = team
        }
        area.reviewWorker = try engine(fields,"reviewWorker")
        if let rounds = try integer(fields,"rounds",at:"agent.rounds") {
            guard TeamMode.limits.contains(rounds) else {
                throw BuroError(L("Поле agent.rounds вне диапазона %d…%d: %d.",TeamMode.limits.lowerBound,TeamMode.limits.upperBound,rounds))
            }
            area.rounds = rounds
        }

        if let policies = try object(fields,"approvalPolicies",at:"agent.approvalPolicies") {
            for key in policies.keys.sorted() {
                guard let engine = Engine(rawValue:key) else {
                    throw BuroError(L("Недопустимый движок в agent.approvalPolicies: «%@». Доступно: ",key) + Engine.allCases.map(\.rawValue).joined(separator:", ") + ".")
                }
                guard let value = policies[key] as? String, let policy = AgentApprovalPolicy(rawValue:value) else {
                    throw BuroError(L("Недопустимое значение поля agent.approvalPolicies.%@. Доступно: ",key) + AgentApprovalPolicy.allCases.map(\.rawValue).joined(separator:", ") + ".")
                }
                // Автоподтверждение чужого агента не переносится молча: решение остаётся за получателем.
                area.setApprovalPolicy(policy == .automatic ? .onRequest : policy,for:engine)
                if policy == .automatic { result.automaticApprovals.append(engine) }
            }
            result.automaticApprovals = Engine.allCases.filter(result.automaticApprovals.contains)
            for engine in result.automaticApprovals {
                result.notes.append(L("Подтверждения %@: в файле «%@» → «%@».",engine.rawValue,AgentApprovalPolicy.automatic.title,AgentApprovalPolicy.onRequest.title))
            }
        }

        for key in fields.keys.sorted() where !agentFields.contains(key) {
            result.notes.append(L("Поле agent.%@ пропущено: приложение его не знает.",key))
        }
        result.agent = area
        return result
    }

    // MARK: Чтение полей

    private static func oversize(_ size: Int) -> BuroError {
        BuroError(L("Файл агента больше %d КиБ (%d байт) и не читается.",sizeLimit / 1024,size))
    }

    private static func value(_ values: [String:Any], _ key: String) -> Any? {
        guard let value = values[key], !(value is NSNull) else { return nil }
        return value
    }
    private static func string(_ values: [String:Any], _ key: String, at path: String) throws -> String? {
        guard let raw = value(values,key) else { return nil }
        guard let text = raw as? String else { throw BuroError(L("Поле %@ должно быть строкой.",path)) }
        return text
    }
    private static func engine(_ fields: [String:Any], _ key: String) throws -> Engine? {
        let path = "agent." + key
        guard let value = try string(fields,key,at:path) else { return nil }
        guard let engine = Engine(rawValue:value) else {
            throw BuroError(L("Недопустимое значение поля %@: «%@». Доступно: ",path,value) + Engine.allCases.map(\.rawValue).joined(separator:", ") + ".")
        }
        return engine
    }
    private static func integer(_ values: [String:Any], _ key: String, at path: String) throws -> Int? {
        guard let raw = value(values,key) else { return nil }
        guard !(raw is String), let number = raw as? Int else { throw BuroError(L("Поле %@ должно быть целым числом.",path)) }
        return number
    }
    private static func object(_ values: [String:Any], _ key: String, at path: String) throws -> [String:Any]? {
        guard let raw = value(values,key) else { return nil }
        guard let fields = raw as? [String:Any] else { throw BuroError(L("Поле %@ должно быть объектом.",path)) }
        return fields
    }
}

private extension AgentImport {
    /// Модель проверяется только по непустому каталогу движка: без установленного CLI список пуст.
    mutating func check(_ engine: Engine, in area: inout Area, catalogue: (Engine) -> [ChatModel]) {
        var settings = area[defaultsFor:engine]
        guard settings.model != nil || settings.effort != nil || settings.speed != nil else { return }
        let choices = catalogue(engine)
        if let model = settings.model {
            if choices.isEmpty {
                uncheckedModels.append(engine)
                notes.append(L("Модель %@ «%@» не проверена: каталог моделей недоступен.",engine.rawValue,model))
            } else if !choices.contains(where:{ $0.id == model }) {
                notes.append(L("Модель %@ «%@» недоступна: выбрано «По умолчанию CLI».",engine.rawValue,model))
                settings.model = nil
            }
        }
        if let effort = settings.effort, !uncheckedModels.contains(engine) {
            let allowed = ChatModels.efforts(for:engine,model:settings.model ?? choices.first?.id)
            if !allowed.contains(effort) {
                notes.append(L("Усиление %@ «%@» недоступно для выбранной модели: сброшено в «Авто».",engine.rawValue,effort.title))
                settings.effort = nil
            }
        }
        if let speed = settings.speed, !uncheckedModels.contains(engine) {
            let tiers = ChatModels.speeds(for:engine,model:settings.model ?? choices.first?.id)
            if !tiers.contains(speed) {
                notes.append(L("Скорость %@ «%@» недоступна для выбранной модели: сброшена в «Обычная».",engine.rawValue,speed.title))
                settings.speed = nil
            }
        }
        area[defaultsFor:engine] = settings
    }
}
