// Modified for the experimental fork: separate board storage.
import Foundation
import Combine

enum Engine: String, Codable, CaseIterable, Identifiable {
    case codex = "Codex", claude = "Claude Code"
    var id: Self { self }
    var other: Self { self == .codex ? .claude : .codex }
}
enum Stage: String, Codable, CaseIterable, Identifiable {
    case inbox = "К разбору"
    case queued = "Ожидают очереди"
    case active = "В работе"
    case awaitingAnswer = "Ждёт ответа"
    case review = "На проверке"
    case done = "Готово"

    var id: Self { self }
    /// Подпись для интерфейса: rawValue остаётся ключом хранения и попадает в данные.
    var title: String { L(rawValue) }
    static let columns: [Self] = [.inbox, .queued, .active, .review, .done]
    static let manual: [Self] = [.inbox, .queued, .review, .done]
    var manuallyAssignable: Bool { Self.manual.contains(self) }
}
enum ProjectStatus {
    case running, unreadResult
}
enum RoleKind: String, Codable, CaseIterable {
    case support, development, marketing, custom
    var symbol: String {
        switch self { case .support: return "headphones"; case .development: return "chevron.left.forwardslash.chevron.right"; case .marketing: return "megaphone"; case .custom: return "square.grid.2x2" }
    }
}
struct Area: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var agent: String
    var kind: RoleKind
    var rules = ""
    var tileRGB: Int?
    var defaultEngine: Engine?
    var modelDefaults: [String:AgentModelDefaults]?
    var portrait: String?
    var prompts: [String:String]?
    var reviewWorker: Engine?
    var team: TeamMode?
    var rounds: Int?
    var approvalPolicies: [String:AgentApprovalPolicy]?
    var projectFileEdits: Bool?
    var catalogueID: UUID?
    var identity: AgentIdentity { AgentIdentity(area:name, name:agent) }
    var photo: String { portrait ?? (kind == .custom ? "support" : kind.rawValue) }
    var canEditProjectFiles: Bool { kind == .development || projectFileEdits == true }
}
struct AgentIdentity: Hashable {
    let area: String
    let name: String
}
struct Project: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var folder: String
    var areaOrder: [UUID]?
    /// Личный фон доски этого проекта.
    var backdrop: ProjectBackdrop?
    var archiveAfterDays: Int?
    var connections: ProjectConnections?
    var fullAccessForNewTasks: Bool?
    var areas = [
        Area(name: L("Техподдержка"), agent: "Марк", kind: .support),
        Area(name: L("Разработка"), agent: L("Разработчик"), kind: .development),
        Area(name: L("Маркетинг"), agent: L("Маркетолог"), kind: .marketing)
    ]
}
/// Расход токенов одного ответа агента. `total` приходит от CLI, поэтому хранится отдельно:
/// у Codex кешированный ввод уже входит в `input`, у Claude Code чтение и запись кеша считаются отдельно.
struct TokenUsage: Codable, Equatable {
    var input = 0
    var cachedInput = 0
    var output = 0
    var total = 0

    init(input: Int = 0, cachedInput: Int = 0, output: Int = 0, total: Int? = nil) {
        self.input = max(0,input)
        self.cachedInput = max(0,cachedInput)
        self.output = max(0,output)
        self.total = max(0,total ?? self.input + self.output)
    }
    var isEmpty: Bool { total == 0 }
    static func + (left: Self, right: Self) -> Self {
        Self(input:left.input + right.input,cachedInput:left.cachedInput + right.cachedInput,
             output:left.output + right.output,total:left.total + right.total)
    }
    static func sum(_ items: [Self]) -> Self { items.reduce(Self()) { $0 + $1 } }
}

struct AgentTokenMeasurement: Codable, Equatable {
    let engine: Engine
    let model: String?
    let usage: TokenUsage
}

struct TokenBreakdown {
    private var byEngine: [Engine:TokenUsage] = [:]
    private(set) var unattributed = TokenUsage()

    subscript(engine: Engine) -> TokenUsage { byEngine[engine] ?? TokenUsage() }
    var total: TokenUsage { TokenUsage.sum(Array(byEngine.values)) + unattributed }

    mutating func add(_ usage: TokenUsage, engine: Engine?) {
        guard let engine else { unattributed = unattributed + usage; return }
        byEngine[engine] = self[engine] + usage
    }
}

struct Activity: Identifiable, Codable, Equatable {
    var id = UUID()
    var date = Date()
    var label: String
    var text: String
    var attachedFiles: [String]?
    var peerCardID: UUID?
    var sentPrompt: String?
    var ubuntuReceipt: UbuntuJob?
    var runID: UUID?
    var role: String?
    var requestedModel: String?
    var reportedModel: String?
    var requestedEffort: ReasoningEffort?
    var requestedSpeed: SpeedTier?
    /// Пусто — CLI не сообщил о тарифе. `false` — ускорение запрошено, но CLI его не включил.
    var speedApplied: Bool?
    /// Расход токенов этого ответа: CLI сообщает его при завершении запуска.
    var tokens: TokenUsage?
    var tokenMeasurements: [AgentTokenMeasurement]?
    /// Отработанное время, которое привело к этой записи: отрезок запуска без пауз очереди и ожидания ответа.
    var seconds: Double?
    var authorName: String?
    var authorPortrait: String?
    var heading: String {
        [role,label,reportedModel ?? requestedModel,requestedEffort?.title,requestedSpeed?.title,
         speedApplied == false ? L("Скорость не включена") : nil].compactMap { $0 }.joined(separator:" · ")
    }
}
struct QueuedCardMessage: Codable, Identifiable, Equatable {
    let id: UUID
    let text: String
    let documents: [CardDocument]
}
struct Card: Identifiable, Codable, Equatable {
    var id = UUID()
    var project: UUID
    var area: UUID
    var title: String
    var sharedUbuntuAnswer: String?
    var ubuntuJob: UbuntuJob?
    var ubuntuPlan: UbuntuPlan?
    var ubuntuSource: UbuntuScope?
    var ubuntuParent: String?
    var ubuntuProject: String?
    var chatRoute: CardChatRoute?
    var documentGoal: Bool?
    var pendingWebsiteQuestions: [String:String]?
    var websiteAnswerDrafts: [String:String]?
    var hasCustomTitle: Bool?
    var detail = ""
    var reference = ""
    var source = ""
    var stage = Stage.inbox
    var starredAt: Date?
    var engine = Engine.codex
    var codexModel: String?
    var claudeModel: String?
    var automaticEffortFor: Set<Engine>?
    var codexEffort: ReasoningEffort?
    var claudeEffort: ReasoningEffort?
    var codexSpeed: SpeedTier?
    var claudeSpeed: SpeedTier?
    /// Движки, которым карточка явно задала обычную скорость вместо тарифа агента.
    var standardSpeedFor: Set<Engine>?
    var reviewWorker: Engine?
    var team: TeamMode?
    var rounds: Int?
    var fileEdits: Bool?
    var approvalPolicies: [String:AgentApprovalPolicy]?
    var fileAccessOverrides: [String:AgentFileAccess]?
    var defaultFileAccess: AgentFileAccess?
    var draft = ""
    @TaskActivity var activity: [Activity] = []
    var activitySummary: TaskActivitySummary?
    mutating func deferActivity(in database: WorkspaceDatabase) {
        _activity = TaskActivity(reference:ActivityReference(database:database,id:id))
    }
    var documents: [CardDocument]?
    var draftDocuments: [CardDocument]?
    var handoffRoot: UUID?
    var sourceVersion: Int?
    var feedContext: String?
    var feedGroup: String?
    var feedOpen: Bool?
    var ticketInfo: TicketInfo?
    var ticketPosts: [TicketPost]?
    var inReplyQueue: Bool?
    var restoredToBoard: Bool?
    var archivedAt: Date?
    var archivedAgent: String?
    var onWorkingBoard: Bool { archivedAt == nil && (restoredToBoard == true || !isSupportTicket || inSupportQueue) }
    var inSupportQueue: Bool { inReplyQueue ?? (feedOpen == true && ticketTurn == .support) }
    var feedTurn: FeedTurn?
    var isSupportTicket: Bool { source.hasPrefix("ticket:") }
    mutating func assign(to agent: Area) {
        area = agent.id
        engine = agent.defaultEngine ?? engine
    }
    var ticketTurn: FeedTurn? {
        if let feedTurn { return feedTurn }
        // Version 0.4.0 stored the server's next action in the generated ticket header.
        guard feedOpen == true, feedContext != nil, detail.hasPrefix("Сервер: ") else { return nil }
        let header = detail.prefix(upTo:detail.range(of:"\n\n")?.lowerBound ?? detail.endIndex)
        for line in header.split(separator:"\n") {
            switch line {
            case "Следующее действие: support", "Следующее действие: admin": return .support
            case "Следующее действие: user": return .client
            default: continue
            }
        }
        return nil
    }
    var analyzedContext: String?
    var unreadResultID: UUID?
    var running: Bool?
    var lastRunSucceeded: Bool?
    var workedSeconds: Double?
    var interruptedCommand: String?
    var queuedMessages: [QueuedCardMessage]?
    var remoteMessages: [UUID:Bool]?
    var pendingHandoff: PreparedHandoff?

    mutating func recordRemoteMessage(_ id: UUID, queued: Bool) {
        if remoteMessages == nil { remoteMessages = [:] }
        remoteMessages?[id] = queued
    }

    var workedTime: TimeInterval { workedSeconds ?? 0 }

    /// Токены по всей задаче: сумма замеров всех ответов в истории.
    var tokenTotal: TokenUsage { TokenUsage.sum(activity.compactMap(\.tokens)) }
    /// Токены одного сеанса: все ответы этого запуска, включая параллельных исполнителей и раунды.
    func tokens(in run: UUID) -> TokenUsage {
        TokenUsage.sum(activity.filter { $0.runID == run }.compactMap(\.tokens))
    }
    /// Запуск, по которому есть последний замер: пока агент работает, это текущий сеанс.
    var lastMeasuredRun: UUID? { activity.last { $0.tokens != nil && $0.runID != nil }?.runID }
    /// Расход за текущий или последний сеанс и всего по задаче.
    func tokenReadout(run: UUID? = nil) -> (session: TokenUsage, total: TokenUsage) {
        let session = (run ?? lastMeasuredRun).map { tokens(in:$0) } ?? TokenUsage()
        return (session,tokenTotal)
    }
    /// Время, разнесённое по записям истории: общее `workedSeconds` остаётся итогом по задаче,
    /// а эти отрезки нужны статистике, чтобы было видно, когда именно шла работа.
    var measuredTime: TimeInterval { activity.compactMap(\.seconds).reduce(0,+) }
    /// Время одного сеанса: все отрезки этого запуска.
    func workedTime(in run: UUID) -> TimeInterval {
        activity.filter { $0.runID == run }.compactMap(\.seconds).reduce(0,+)
    }

    mutating func restoreQueuedMessages(command: String?) {
        let waiting = queuedMessages ?? []
        let text = [command ?? ""] + waiting.map(\.text) + [draft]
        draft = text.filter { !$0.trim.isEmpty }.joined(separator:"\n\n")
        let pending = waiting.flatMap(\.documents)
        if !pending.isEmpty {
            draftDocuments = pending + (draftDocuments ?? [])
            let ids = Set(pending.map(\.id))
            documents?.removeAll { ids.contains($0.id) }
        }
        queuedMessages = nil
    }

    fileprivate mutating func recoverAfterRestart(reason: String = L("Приложение закрылось во время запуска. Проверь состояние задачи перед повтором.")) -> Bool {
        if ubuntuJob != nil { return false }
        let interrupted = running == true || interruptedCommand != nil || queuedMessages?.isEmpty == false ||
            (activitySummary?.interruptedAtLaunch ?? (activity.last?.label == "Запуск"))
        let canRecoverQuestion = stage == .active || stage == .queued || stage == .review
        if canRecoverQuestion, activitySummary?.recoverableQuestion != false,
           let last = activity.lastIndex(where:{ $0.isConversationEntry || $0.label == "Запуск" }),
           Engine(rawValue:activity[last].label) != nil, activity[last].role != "Вопрос",
           let question = BlockingQuestion.read(activity[last].text) {
            activity[last].text = question
            activity[last].role = "Вопрос"
            unreadResultID = activity[last].id
            restoreQueuedMessages(command:nil)
            interruptedCommand = nil
            running = false
            stage = .awaitingAnswer
        } else if interrupted {
            restoreQueuedMessages(command:interruptedCommand)
            interruptedCommand = nil
            activity.append(Activity(label:"Прервано",text:reason))
            running = false
            lastRunSucceeded = false
            if stage != .awaitingAnswer { stage = .review }
        } else if stage == .active {
            stage = .queued
        } else { return false }
        return true
    }
    var updated = Date()
}
struct Board: Codable {
    private struct Assignment: Codable {
        let id: UUID
        let agent: UUID
    }
    private struct StoredProject: Codable {
        let id: UUID
        let name: String
        let folder: String
        let areaOrder: [UUID]?
        let backdrop: ProjectBackdrop?
        let archiveAfterDays: Int?
        let connections: ProjectConnections?
        let fullAccessForNewTasks: Bool?
        let assignments: [Assignment]
    }
    private enum CodingKeys: String, CodingKey { case version, projects, cards, agentCatalogue }

    var projects: [Project] = []
    var cards: [Card] = []
    var agentCatalogue: [Area] = []

    func area(for card: Card) -> Area? {
        projects.first { $0.id == card.project }?.areas.first { $0.id == card.area }
    }

    @discardableResult
    mutating func appendNewCard(_ card: Card) -> Card {
        var card = card
        let project = projects.first { $0.id == card.project }
        card.engine = project?.areas.first { $0.id == card.area }?.defaultEngine ?? card.engine
        if project?.fullAccessForNewTasks == true { card.defaultFileAccess = .full }
        cards.append(card)
        return card
    }

    func projectStatus(for projectID: UUID, isExecuting: (Card) -> Bool = { $0.running == true }) -> ProjectStatus? {
        var status: ProjectStatus?
        for card in cards where card.project == projectID {
            if isExecuting(card) { return .running }
            if card.unreadResultID != nil && card.onWorkingBoard { status = .unreadResult }
        }
        return status
    }

    init() {}

    init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy:CodingKeys.self)
        let version = try data.decode(Int.self,forKey:.version)
        cards = try data.decode([Card].self,forKey:.cards)
        switch version {
        case 1:
            projects = try data.decode([Project].self,forKey:.projects)
            refreshAgents()
        case 2:
            agentCatalogue = try data.decode([Area].self,forKey:.agentCatalogue)
            let stored = try data.decode([StoredProject].self,forKey:.projects)
            projects = try stored.map { project in
                let areas = try project.assignments.map { assignment in
                    guard let agent = agentCatalogue.first(where:{ $0.id == assignment.agent }) else {
                        throw BuroError(L("В каталоге отсутствует агент проекта «") + project.name + "».")
                    }
                    return Self.assigned(agent,id:assignment.id)
                }
                return Project(id:project.id,name:project.name,folder:project.folder,areaOrder:project.areaOrder,
                               backdrop:project.backdrop,archiveAfterDays:project.archiveAfterDays,connections:project.connections,
                               fullAccessForNewTasks:project.fullAccessForNewTasks,areas:areas)
            }
        default:
            throw BuroError(L("Версия файла рабочего пространства не поддерживается."))
        }
    }

    func encode(to encoder: Encoder) throws {
        var board = self
        board.refreshAgents()
        var data = encoder.container(keyedBy:CodingKeys.self)
        let stored = board.projects.map { project in
            StoredProject(id:project.id,name:project.name,folder:project.folder,areaOrder:project.areaOrder,
                          backdrop:project.backdrop,archiveAfterDays:project.archiveAfterDays,connections:project.connections,
                          fullAccessForNewTasks:project.fullAccessForNewTasks,
                          assignments:project.areas.map { Assignment(id:$0.id,agent:$0.catalogueID ?? $0.id) })
        }
        try data.encode(2,forKey:.version)
        try data.encode(stored,forKey:.projects)
        try data.encode(cards,forKey:.cards)
        try data.encode(board.agentCatalogue,forKey:.agentCatalogue)
    }

    static func assigned(_ agent: Area, id: UUID = UUID()) -> Area {
        var area = agent
        area.id = id
        area.catalogueID = agent.id
        return area
    }

    mutating func refreshAgents() {
        var byID: [UUID:Area] = [:]
        var byIdentity: [AgentIdentity:Area] = [:]
        for agent in agentCatalogue {
            byID[agent.id] = agent
            byIdentity[agent.identity] = agent
        }
        for i in projects.indices {
            for j in projects[i].areas.indices {
                let area = projects[i].areas[j]
                let agent: Area
                if let existing = area.catalogueID.flatMap({ byID[$0] }) ?? byIdentity[area.identity] {
                    agent = existing
                } else {
                    var entry = area
                    entry.catalogueID = nil
                    agentCatalogue.append(entry)
                    byID[entry.id] = entry
                    byIdentity[entry.identity] = entry
                    agent = entry
                }
                projects[i].areas[j] = Self.assigned(agent,id:area.id)
            }
        }
    }
}
struct BuroError: LocalizedError {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
final class Workspace: ObservableObject {
    static let archiveBatchSize = 32
    let objectWillChange = ObservableObjectPublisher()
    private(set) var board = Board()
    var error: String? {
        willSet { if error != newValue { objectWillChange.send() } }
    }
    let file: URL
    let profile: UserProfile
    private var database: WorkspaceDatabase?
    private var cardIndices: [UUID:Int] = [:]
    private var deskCache: (revision: Int, runs: DeskRunState, anchors: [UUID:Date], index: DeskTaskIndex)?
    private(set) var taskRevision = 0
    private(set) var archiveRevision = 0
    private(set) var sharedRemovals = Set<String>()
    private var blocked = false
    var draftImports: [UUID:Int] = [:]
    private var dirtyDrafts: Set<UUID> = []
    private var draftSave: Task<Void,Never>?

    init(directory: URL? = nil, seed: Bool = true) {
        let folder = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("AI Command Center Lab")
        file = folder.appendingPathComponent("workspace.json")
        profile = UserProfile(directory:folder)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let database = try WorkspaceDatabase(directory:folder)
            self.database = database
            sharedRemovals = try database.sharedRemovals()
            if let stored = try database.loadBoard() {
                board = stored
                rebuildCardIndices()
                let recovered = Self.recover(stored,legacy:false)
                if recovered.cards != stored.cards { change { $0 = recovered } }
            } else {
                var initial = Board()
                if FileManager.default.fileExists(atPath:file.path) {
                    let legacy = try JSONDecoder().decode(Board.self,from:Data(contentsOf:file))
                    initial = Self.recover(legacy,legacy:true)
                }
                initial.refreshAgents()
                guard Set(initial.cards.map(\.id)).count == initial.cards.count else {
                    throw BuroError(L("В рабочем пространстве повторяются идентификаторы задач."))
                }
                let cards = try database.transaction {
                    try database.saveConfiguration(initial)
                    return try initial.cards.enumerated().map { index,card in
                        try database.save(card,position:index,replacing:nil)
                    }
                }
                initial.cards = cards
                board = initial
                rebuildCardIndices()
            }
        } catch {
            blocked = true
            self.error = L("Не удалось открыть %@. %@",folder.path,error.localizedDescription)
        }
    }

    private static func recover(_ saved: Board, legacy: Bool) -> Board {
        var recovered = saved
        for i in saved.cards.indices {
            var card = saved.cards[i]
            let changed = card.recoverAfterRestart()
            if changed { recovered.cards[i] = card }
        }
        return recovered
    }


    @discardableResult func change(_ apply: (inout Board) throws -> Void) rethrows -> Bool {
        guard !blocked, let database else { error = L("Хранилище недоступно. %@",file.path); return false }
        var next = board
        try apply(&next)
        next.refreshAgents()
        do {
            let configurationChanged = next.projects != board.projects || next.agentCatalogue != board.agentCatalogue
            let cardsChanged = next.cards != board.cards
            let ids = cardsChanged ? Set(next.cards.map(\.id)) : []
            guard !cardsChanged || ids.count == next.cards.count else {
                throw BuroError(L("В рабочем пространстве повторяются идентификаторы задач."))
            }
            try database.transaction {
                if configurationChanged { try database.saveConfiguration(next) }
                if cardsChanged {
                    for card in board.cards where !ids.contains(card.id) { try database.delete(card) }
                    for i in next.cards.indices {
                        let card = next.cards[i]
                        let oldIndex = cardIndices[card.id]
                        let previous = oldIndex.map { board.cards[$0] }
                        if card != previous || dirtyDrafts.contains(card.id) {
                            next.cards[i] = try database.save(card,position:i,replacing:previous)
                        } else if i != oldIndex { try database.movePosition(card.id,to:i) }
                    }
                } else { try persistDrafts(in:database) }
            }
            clearDirtyDrafts()
            objectWillChange.send()
            board = next
            if cardsChanged { rebuildCardIndices() }
            if cardsChanged || configurationChanged { taskRevision &+= 1 }
            return true
        } catch { self.error = L("Не удалось сохранить изменения. %@",error.localizedDescription); return false }
    }

    private func rebuildCardIndices() {
        cardIndices = Dictionary(uniqueKeysWithValues:board.cards.enumerated().map { ($0.element.id,$0.offset) })
    }
    func workingCard(_ id: UUID) -> Card? { cardIndices[id].map { board.cards[$0] } }

    func deskTasks(for agents: Agents, anchors: [UUID:Date] = [:]) -> DeskTaskIndex {
        let runs = agents.deskRunState
        if let cache = deskCache, cache.revision == taskRevision, cache.runs == runs, cache.anchors == anchors {
            return cache.index
        }
        let index = DeskTaskIndex(board:board,runs:runs,anchors:anchors)
        deskCache = (taskRevision,runs,anchors,index)
        return index
    }

    private func persistDrafts(in database: WorkspaceDatabase, skipping: Set<UUID> = []) throws {
        for id in dirtyDrafts where !skipping.contains(id) {
            if let i = cardIndices[id] { _ = try database.save(board.cards[i],position:i,replacing:board.cards[i]) }
        }
    }
    private func clearDirtyDrafts() {
        draftSave?.cancel()
        draftSave = nil
        dirtyDrafts.removeAll()
    }

    @MainActor func setDraft(_ value: String, for id: UUID) {
        guard !blocked, let index = cardIndices[id],
              board.cards[index].draft != value else { return }
        board.cards[index].draft = value
        dirtyDrafts.insert(id)
        draftSave?.cancel()
        draftSave = Task { [weak self] in
            do { try await Task.sleep(for:.milliseconds(400)) }
            catch { return }
            self?.flushDrafts()
        }
    }
    @MainActor func flushDrafts() {
        guard !dirtyDrafts.isEmpty, let database else { return }
        draftSave?.cancel()
        draftSave = nil
        do {
            try database.transaction { try persistDrafts(in:database) }
            clearDirtyDrafts()
        }
        catch { self.error = L("Не удалось сохранить черновик. ") + error.localizedDescription }
    }
    @discardableResult func edit(_ id: UUID, _ apply: (inout Card) -> Void) -> Bool {
        updateCard(id) { card in
            apply(&card)
            card.updated = Date()
        }
    }
    @discardableResult private func updateCard(_ id: UUID, _ apply: (inout Card) -> Void) -> Bool {
        guard !blocked, let database, let index = cardIndices[id] else { return false }
        let previous = board.cards[index]
        var updated = previous
        apply(&updated)
        do {
            let saved = try database.transaction {
                try persistDrafts(in:database,skipping:[id])
                return try database.save(updated,position:index,replacing:previous)
            }
            clearDirtyDrafts()
            objectWillChange.send()
            board.cards[index] = saved
            taskRevision &+= 1
            return true
        } catch { self.error = L("Не удалось сохранить изменения. %@",error.localizedDescription); return false }
    }

    func recoverInterruptedRuns(where isOrphaned: (UUID) -> Bool) {
        var recovered: [Int:Card] = [:]
        for (index,var card) in board.cards.enumerated() where card.running == true || card.interruptedCommand != nil {
            if isOrphaned(card.id), card.recoverAfterRestart(reason:L("Координатор обнаружил завершившийся запуск без сохранённого итога. Поручение восстановлено в черновике.")) {
                recovered[index] = card
            }
        }
        if !recovered.isEmpty { change { board in for (index,card) in recovered { board.cards[index] = card } } }
    }
    func renameCard(_ id: UUID, title: String) -> Bool {
        let title = title.trim
        guard !title.isEmpty, let card = workingCard(id) else { return false }
        guard card.title != title else { return true }
        return edit(id) {
            $0.title = title
            $0.hasCustomTitle = true
        }
    }
    func toggleStar(_ id: UUID) {
        updateCard(id) { $0.starredAt = $0.starredAt == nil ? Date() : nil }
    }
    func markResultViewed(_ resultID: UUID, on cardID: UUID) {
        guard workingCard(cardID)?.unreadResultID == resultID else { return }
        updateCard(cardID) { $0.unreadResultID = nil }
    }

    @discardableResult func setProjectSettings(archiveAfterDays: Int?, fullAccessForNewTasks: Bool, for project: UUID) -> Bool {
        guard archiveAfterDays.map({ (1...36500).contains($0) }) ?? true,
              let index = board.projects.firstIndex(where:{ $0.id == project }) else { return false }
        return change {
            $0.projects[index].archiveAfterDays = archiveAfterDays
            $0.projects[index].fullAccessForNewTasks = fullAccessForNewTasks ? true : nil
        }
    }

    @discardableResult func setConnections(_ settings: ProjectConnections, for project: UUID) -> Bool {
        guard let index = board.projects.firstIndex(where:{ $0.id == project }) else { return false }
        return change { $0.projects[index].connections = settings.isEmpty ? nil : settings }
    }

    func archivedRows(project: UUID?, query: String, limit: Int, offset: Int) throws -> [ArchivedTaskRow] {
        guard !blocked, let database else { throw BuroError(L("Архив недоступен.")) }
        return try database.archivedRows(project:project,query:query,limit:limit,offset:offset)
    }
    func archivedCard(_ id: UUID) -> Card? {
        do { return try database?.archivedCard(id) }
        catch { return nil }
    }
    func archivedCardForDisplay(_ id: UUID) throws -> Card? {
        guard let database, var card = try database.archivedCard(id) else { return nil }
        // The archive opens one conversation at a time and can surface a read error before rendering.
        card.activity = card.activity
        if let error = database.activityError { throw error }
        return card
    }
    func completedRunIDs() -> Set<UUID> { (try? database?.completedRuns()) ?? [] }
    func statisticsBoard() -> Board {
        var all = board
        if let archived = try? database?.archivedCards() { all.cards += archived }
        return all
    }
    func canArchive(_ card: Card) -> Bool {
        card.ubuntuJob == nil && card.running != true && card.stage != .active && card.interruptedCommand == nil &&
        card.queuedMessages?.isEmpty != false && draftImports[card.id] == nil
    }

    func isShared(_ project: Project) -> Bool {
        let root = file.deletingLastPathComponent().appendingPathComponent("Exchange/Projects")
        return project.folder == root.appendingPathComponent(SharedDesk.hex(project.id)).path
    }

    /// Keep original files and task data. A project and its archive leave the UI atomically.
    func detach(_ id: UUID, project: Bool, sharedOnly: Bool = false) throws {
        guard !blocked, let database else { throw BuroError("Хранилище недоступно.") }
        let card = project ? nil : workingCard(id) ?? archivedCard(id)
        guard let owner = board.projects.first(where:{ $0.id == (project ? id : card?.project) }) else { return }
        let shared = isShared(owner)
        if sharedOnly && !shared { return }
        let affected = board.cards.filter { project ? $0.project == id : $0.id == id }
        guard affected.allSatisfy(canArchive) else {
            throw BuroError("Дождитесь завершения активных задач и загрузки файлов.")
        }
        var next = board
        if project { next.projects.removeAll { $0.id == id } }
        next.cards.removeAll { project ? $0.project == id : $0.id == id }
        let removed = try database.transaction {
            try persistDrafts(in:database)
            try database.markRemoved(id,project:project,shared:shared)
            if project { try database.saveConfiguration(next) }
            return try database.sharedRemovals()
        }
        clearDirtyDrafts()
        objectWillChange.send()
        board = next
        sharedRemovals = removed
        rebuildCardIndices()
        taskRevision &+= 1
        archiveRevision &+= 1
    }

    func trashItems() throws -> [Card] {
        guard !blocked, let database else { throw BuroError(L("Хранилище недоступно.")) }
        return try database.removedCards()
    }

    /// Keep the shared tombstone. Only the copy joins the board and no live state is restored.
    func restoreCopy(_ id: UUID, into destination: UUID) throws -> Card {
        guard let database, let old = try trashItems().first(where:{ $0.id == id }),
              let project = board.projects.first(where:{ $0.id == destination }),
              let area = project.areas.first(where:{ $0.id == old.area }) ?? project.areas.first else {
            throw BuroError(L("Выберите проект с агентом для восстановления."))
        }
        var copy = Card(project:project.id,area:area.id,title:old.title)
        copy.detail = old.detail
        copy.activity = old.activity
        copy.draft = old.draft
        copy.chatRoute = old.chatRoute
        copy.websiteAnswerDrafts = old.websiteAnswerDrafts
        copy.sharedUbuntuAnswer = old.sharedUbuntuAnswer
        copy.fileEdits = false
        copy.documents = ((old.documents ?? []) + (old.draftDocuments ?? [])).map { document in
            var item = document
            item.ownerCard = item.ownerCard ?? old.id
            return item
        }
        let saved = try database.transaction {
            try persistDrafts(in:database)
            try database.recordRestored(old.id,copy:copy.id)
            return try database.save(copy,position:board.cards.count,replacing:nil)
        }
        clearDirtyDrafts()
        objectWillChange.send()
        cardIndices[saved.id] = board.cards.count
        board.cards.append(saved)
        taskRevision &+= 1
        return saved
    }

    @discardableResult func archiveCard(_ id: UUID, now: Date = Date()) -> Bool {
        guard let card = workingCard(id), canArchive(card) else { return false }
        return archive([card],now:now)
    }

    @discardableResult func archiveOverdue(now: Date = Date(), keeping: Set<UUID> = [],
                                           isScheduled: (UUID) -> Bool) -> Int {
        let deadlines = Dictionary(uniqueKeysWithValues:board.projects.compactMap { project -> (UUID,Date)? in
            guard let days = project.archiveAfterDays, (1...36500).contains(days) else { return nil }
            return (project.id,now.addingTimeInterval(-Double(days) * 86400))
        })
        guard !deadlines.isEmpty else { return 0 }
        var batch: [Card] = []
        for card in board.cards {
            guard let deadline = deadlines[card.project], card.updated <= deadline, card.stage == .done,
                  card.unreadResultID == nil, card.draft.trim.isEmpty, card.draftDocuments?.isEmpty != false,
                  !card.isSupportTicket || !card.inSupportQueue,
                  card.pendingHandoff == nil, canArchive(card), !keeping.contains(card.id), !isScheduled(card.id) else { continue }
            batch.append(card)
            if batch.count == Self.archiveBatchSize { break }
        }
        return !batch.isEmpty && archive(batch,now:now) ? batch.count : 0
    }

    private func archive(_ cards: [Card], now: Date) -> Bool {
        guard !blocked, let database else { return false }
        let ids = Set(cards.map(\.id))
        do {
            try database.transaction {
                try persistDrafts(in:database,skipping:ids)
                for card in cards {
                    guard let position = cardIndices[card.id] else { continue }
                    var archived = card
                    archived.archivedAt = now
                    archived.archivedAgent = area(for:card)?.agent
                    try database.archive(archived,position:position,previous:card)
                }
                try database.compactPositions()
            }
            clearDirtyDrafts()
            objectWillChange.send()
            board.cards.removeAll { ids.contains($0.id) }
            rebuildCardIndices()
            taskRevision &+= 1
            archiveRevision &+= 1
            return true
        } catch { self.error = L("Не удалось перенести задачу в архив. %@",error.localizedDescription); return false }
    }

    func restoreCard(_ id: UUID, to areaID: UUID? = nil, now: Date = Date()) throws -> Card {
        guard !blocked, let database, var card = try database.archivedCard(id),
              let project = board.projects.first(where:{ $0.id == card.project }) else {
            throw BuroError(L("Задача в архиве не найдена."))
        }
        guard let area = project.areas.first(where:{ $0.id == (areaID ?? card.area) }) else {
            throw BuroError(L("Выбери агента проекта для восстановления задачи."))
        }
        let previous = card
        if area.id != card.area { card.assign(to:area) }
        card.archivedAt = nil
        card.archivedAgent = nil
        card.updated = now
        if card.isSupportTicket && !card.inSupportQueue { card.restoredToBoard = true }
        let saved = try database.transaction {
            try persistDrafts(in:database)
            try database.removeFromArchive(id)
            return try database.save(card,position:board.cards.count,replacing:previous)
        }
        clearDirtyDrafts()
        objectWillChange.send()
        cardIndices[saved.id] = board.cards.count
        board.cards.append(saved)
        taskRevision &+= 1
        archiveRevision &+= 1
        return saved
    }

    private func excludingArchivedSources(_ cards: [Card]) throws -> [Card] {
        guard let database else { return cards }
        return try cards.filter { card in
            guard !card.source.isEmpty, !card.reference.isEmpty else { return true }
            return try !database.containsArchived(TaskSourceKey(card))
        }
    }
    private static func upsert(_ card: Card, existing: inout Card) {
        if let old = existing.sourceVersion, let new = card.sourceVersion, new < old { return }
        if existing.detail != card.detail && !existing.activity.isEmpty {
            existing.activity.append(Activity(label:"Источник обновлён",text:L("Исходные данные карточки изменились. Сверь прежний результат с новой постановкой.")))
            if existing.running != true && existing.stage != .awaitingAnswer { existing.stage = .review }
        }
        let title = existing.hasCustomTitle == true ? existing.title : card.title
        if existing.title != title || existing.detail != card.detail { existing.updated = Date() }
        existing.sourceVersion = card.sourceVersion
        existing.title = title
        existing.detail = card.detail
        existing.feedContext = card.feedContext
        if card.source.hasPrefix("ticket:") { existing.feedGroup = card.feedGroup }
        if let open = card.feedOpen { existing.feedOpen = open }
        if let included = card.inReplyQueue { existing.inReplyQueue = included }
        if let info = card.ticketInfo { existing.ticketInfo = info }
        if let posts = card.ticketPosts { existing.ticketPosts = posts }
        if let turn = card.feedTurn { existing.feedTurn = turn }
    }
    private static func merge(_ cards: [Card], into board: inout Board) {
        for card in cards {
            if let i = board.cards.firstIndex(where: { $0.project == card.project && $0.source == card.source && $0.reference == card.reference }) {
                upsert(card,existing:&board.cards[i])
            } else { board.appendNewCard(card) }
        }
    }
    func merge(_ cards: [Card]) {
        do {
            let incoming = try excludingArchivedSources(cards)
            if !incoming.isEmpty { change { Self.merge(incoming,into:&$0) } }
        } catch { self.error = L("Не удалось сохранить изменения. %@",error.localizedDescription) }
    }
    func area(for card: Card) -> Area? {
        board.area(for:card)
    }
    @discardableResult
    func addAgent(_ id: UUID, to projectID: UUID) -> Bool {
        guard let agent = board.agentCatalogue.first(where:{ $0.id == id }),
              let index = board.projects.firstIndex(where:{ $0.id == projectID }) else { return false }
        guard !board.projects[index].areas.contains(where:{ $0.catalogueID == id }) else { return true }
        return change { $0.projects[index].areas.append(Board.assigned(agent)) }
    }

    /// Импорт агента из файла обмена: отдельная запись каталога и одно назначение в выбранном проекте.
    /// Пара «область + исполнитель» проверяется по всему каталогу, иначе `refreshAgents()` подменит
    /// импортированного агента существующей записью с той же парой.
    @discardableResult
    func importAgent(_ agent: Area, into projectID: UUID) throws -> UUID {
        var area = agent
        area.id = UUID()
        area.catalogueID = nil
        area.name = agent.name.trim
        area.agent = agent.agent.trim
        guard !area.name.isEmpty, !area.agent.isEmpty else { throw BuroError(L("Укажи область и исполнителя.")) }
        guard let index = board.projects.firstIndex(where:{ $0.id == projectID }) else {
            throw BuroError(L("Проект для импорта не найден. Выбери проект на доске."))
        }
        guard !board.agentCatalogue.contains(where:{ $0.identity == area.identity }) else {
            throw BuroError(L("Агент «%@ · %@» уже есть в каталоге. Измени исполнителя или область перед импортом.",area.agent,area.name))
        }
        guard change({ $0.projects[index].areas.append(area) }) else {
            let message = error ?? L("Не удалось сохранить изменения.")
            error = nil
            throw BuroError(message)
        }
        return area.id
    }

    func saveAgent(_ area: Area, in projectID: UUID) {
        if area.catalogueID != nil {
            editAgent(area.id,in:projectID) { $0 = area }
        } else if let agent = board.agentCatalogue.first(where:{ $0.identity == area.identity }) {
            addAgent(agent.id,to:projectID)
        } else if let index = board.projects.firstIndex(where:{ $0.id == projectID }) {
            change { $0.projects[index].areas.append(area) }
        }
    }

    @discardableResult
    func editAgent(_ id: UUID, in projectID: UUID, _ apply: (inout Area) -> Void) -> Bool {
        guard let project = board.projects.first(where:{ $0.id == projectID }),
              let area = project.areas.first(where:{ $0.id == id }),
              let catalogueID = area.catalogueID else {
            error = L("Агент не найден.")
            return false
        }
        return editCatalogueAgent(catalogueID, apply)
    }

    @discardableResult
    func editCatalogueAgent(_ id: UUID, _ apply: (inout Area) -> Void) -> Bool {
        guard let index = board.agentCatalogue.firstIndex(where:{ $0.id == id }) else {
            error = L("Агент не найден.")
            return false
        }
        var agent = board.agentCatalogue[index]
        apply(&agent)
        agent.id = id
        agent.catalogueID = nil
        guard !board.agentCatalogue.contains(where:{ $0.id != agent.id && $0.identity == agent.identity }) else {
            error = L("Агент с таким именем и областью уже есть в каталоге.")
            return false
        }
        return change { $0.agentCatalogue[index] = agent }
    }

    func removeAgent(_ id: UUID, projectID: UUID, transferTo destination: UUID?) throws {
        guard let project = board.projects.first(where: { $0.id == projectID }), project.areas.contains(where: { $0.id == id }) else { throw BuroError(L("Агент не найден.")) }
        let affected = board.cards.filter { $0.project == projectID && $0.area == id }
        guard !affected.contains(where: { $0.running == true }) else { throw BuroError(L("Сначала дождись завершения активных задач агента.")) }
        let successor = project.areas.first { $0.id == destination && $0.id != id }
        guard affected.isEmpty || successor != nil else { throw BuroError(L("Выбери другого агента для передачи задач.")) }
        guard change({ data in
            guard let i = data.projects.firstIndex(where: { $0.id == projectID }) else { return }
            data.projects[i].areas.removeAll { $0.id == id }
            data.projects[i].areaOrder?.removeAll { $0 == id }
            if let successor {
                for j in data.cards.indices where data.cards[j].project == projectID && data.cards[j].area == id {
                    data.cards[j].assign(to:successor)
                    data.cards[j].updated = Date()
                    data.cards[j].activity.append(Activity(label:"Передача",text:L("Задачу принял ") + successor.agent + " · " + successor.name))
                }
            }
        }) else { throw BuroError(error ?? L("Не удалось сохранить изменения.")) }
    }
    func instructions(for card: Card, command: String, writing: Bool) throws -> (String,String) {
        guard let project = board.projects.first(where: { $0.id == card.project }),
              let area = project.areas.first(where: { $0.id == card.area }) else { throw BuroError(L("Рабочая область не найдена.")) }
        return (project.folder, area.render(card:card, project:project.name, command:command, writing:writing, documents:documentContext(card)))

    }
}
