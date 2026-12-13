import Foundation
import SQLite3

/// The legacy Codable field is still an array. SQLite keeps that array in its own row.
@propertyWrapper
struct TaskActivity: Codable, Equatable {
    private var entries: [Activity]
    private var reference: ActivityReference?

    init(wrappedValue: [Activity]) { entries = wrappedValue }
    init(reference: ActivityReference) { entries = []; self.reference = reference }

    var wrappedValue: [Activity] {
        get { reference?.load() ?? entries }
        set { entries = newValue; reference = nil }
    }
    var projectedValue: Self { self }
    var isDeferred: Bool { reference != nil }
    func keepSnapshot() { reference?.keepSnapshot() }

    init(from decoder: Decoder) throws {
        entries = try decoder.singleValueContainer().decode([Activity].self)
    }
    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(wrappedValue)
    }
    static func == (left: Self, right: Self) -> Bool {
        if let reference = left.reference, reference === right.reference { return true }
        return left.wrappedValue == right.wrappedValue
    }
}

final class ActivityReference {
    private let database: WorkspaceDatabase
    private let id: UUID
    private var snapshot: [Activity]?

    init(database: WorkspaceDatabase, id: UUID) { self.database = database; self.id = id }
    func load() -> [Activity] { snapshot ?? database.activity(for:id) }
    func keepSnapshot() { if snapshot == nil { snapshot = load() } }
}

struct TaskActivitySummary: Codable, Equatable {
    let tokenSession: TokenUsage
    let tokenTotal: TokenUsage
    let timeSession: Double
    let timeTotal: Double
    let unreadID: UUID?
    let unreadDate: Date?
    let lastCompletedRun: UUID?
    let interruptedAtLaunch: Bool
    let recoverableQuestion: Bool
    let measurements: [MeasuredActivity]
    let hasTokenAttribution: Bool?

    init(_ card: Card) {
        let tokens = card.tokenReadout()
        let time = card.timeReadout()
        tokenSession = tokens.session
        tokenTotal = tokens.total
        timeSession = time.session
        timeTotal = time.total
        unreadID = card.unreadResultID
        unreadDate = unreadID.flatMap { id in card.activity.last { $0.id == id }?.date }
        lastCompletedRun = card.activity.last { Engine(rawValue:$0.label) != nil && $0.role != "Вопрос" }?.runID
        interruptedAtLaunch = card.activity.last?.label == "Запуск"
        let last = card.activity.last { $0.isConversationEntry || $0.label == "Запуск" }
        recoverableQuestion = last.map { Engine(rawValue:$0.label) != nil && $0.role != "Вопрос" &&
            BlockingQuestion.read($0.text) != nil } ?? false
        measurements = MeasuredActivity.read(card.activity)
        hasTokenAttribution = true
    }
}

struct MeasuredActivity: Codable, Equatable {
    let id: UUID
    let date: Date
    let engine: Engine?
    let model: String?
    let run: UUID?
    let usage: TokenUsage
    let seconds: Double
    let tokenMeasurements: [AgentTokenMeasurement]?
    let unattributedTokens: Bool?

    init?(_ entry: Activity, sharedRuns: Set<UUID>) {
        usage = entry.tokens ?? TokenUsage()
        seconds = max(0,entry.seconds ?? 0)
        guard !usage.isEmpty || seconds > 0 else { return nil }
        id = entry.id
        date = entry.date
        engine = Engine(rawValue:entry.label)
        model = entry.reportedModel ?? entry.requestedModel
        run = entry.runID
        tokenMeasurements = entry.tokenMeasurements
        unattributedTokens = tokenMeasurements == nil && (entry.role == "Итог" || run.map(sharedRuns.contains) == true)
    }

    static func read(_ activity: [Activity]) -> [Self] {
        // Старые согласованные ответы сохраняли весь расход раундов под одним автором.
        let sharedRuns = Set(activity.compactMap { $0.role == "Итог" ? $0.runID : nil })
        return activity.compactMap { Self($0,sharedRuns:sharedRuns) }
    }

    func addTokens(to breakdown: inout TokenBreakdown) {
        if let tokenMeasurements {
            for measurement in tokenMeasurements { breakdown.add(measurement.usage,engine:measurement.engine) }
        } else {
            breakdown.add(usage,engine:unattributedTokens == true ? nil : engine)
        }
    }
}

extension Card {
    var measurements: [MeasuredActivity] {
        if $activity.isDeferred, let activitySummary,
           activitySummary.hasTokenAttribution == true || activitySummary.tokenTotal.isEmpty {
            return activitySummary.measurements
        }
        return MeasuredActivity.read(activity)
    }
    func displayedTokenBreakdown(run: UUID?) -> (session: TokenBreakdown, total: TokenBreakdown) {
        let entries = measurements
        let current = run ?? entries.last { !$0.usage.isEmpty && $0.run != nil }?.run
        var session = TokenBreakdown(), total = TokenBreakdown()
        for entry in entries where !entry.usage.isEmpty {
            entry.addTokens(to:&total)
            if let current, entry.run == current { entry.addTokens(to:&session) }
        }
        return (session,total)
    }
    func displayedTime(run: UUID?) -> (session: TimeInterval, total: TimeInterval) {
        if run == nil, let activitySummary { return (activitySummary.timeSession,workedSeconds ?? activitySummary.timeTotal) }
        return timeReadout(run:run)
    }
    func displayedTokens(run: UUID?) -> (session: TokenUsage, total: TokenUsage) {
        if run == nil, let activitySummary { return (activitySummary.tokenSession,activitySummary.tokenTotal) }
        return tokenReadout(run:run)
    }
    func date(of result: UUID) -> Date? {
        if let activitySummary, activitySummary.unreadID == result { return activitySummary.unreadDate }
        return activity.last { $0.id == result }?.date
    }
}

struct ArchivedTaskRow: Identifiable {
    let id: UUID
    let project: UUID
    let title: String
    let reference: String
    let date: Date
}

struct TaskSourceKey: Hashable {
    let project: UUID
    let source: String
    let reference: String

    init(_ card: Card) { project = card.project; source = card.source; reference = card.reference }
}

final class WorkspaceDatabase {
    private enum Value {
        case text(String), blob(Data), number(Double), integer(Int), null
    }
    private final class CachedActivity {
        let entries: [Activity]
        init(_ entries: [Activity]) { self.entries = entries }
    }

    static let filename = "workspace.sqlite3"
    private static let transient = unsafeBitCast(-1,to:sqlite3_destructor_type.self)
    private var connection: OpaquePointer?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let history = NSCache<NSUUID,CachedActivity>()
    private(set) var activityError: Error?

    init(directory: URL) throws {
        let file = directory.appendingPathComponent(Self.filename)
        let code = sqlite3_open_v2(file.path,&connection,SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX,nil)
        guard code == SQLITE_OK else {
            let failure = error()
            sqlite3_close(connection)
            connection = nil
            throw failure
        }
        do {
            sqlite3_busy_timeout(connection,3000)
            try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
            try execute("PRAGMA journal_mode = WAL")
            try execute("PRAGMA foreign_keys = ON")
            let version = try rows("PRAGMA user_version") { Int(sqlite3_column_int($0,0)) }.first
            switch version {
            case 0:
                try transaction {
                    try execute("CREATE TABLE configuration (id INTEGER PRIMARY KEY CHECK(id = 1), payload BLOB NOT NULL)")
                    try execute("""
                        CREATE TABLE tasks (
                            id TEXT PRIMARY KEY, position INTEGER NOT NULL, project TEXT NOT NULL, source TEXT NOT NULL,
                            reference TEXT NOT NULL, title TEXT NOT NULL, archived_at REAL, running INTEGER NOT NULL,
                            has_activity INTEGER NOT NULL, completed_run TEXT, payload BLOB NOT NULL
                        )
                        """)
                    try execute("CREATE INDEX working_tasks ON tasks(position) WHERE archived_at IS NULL")
                    try execute("CREATE INDEX archive_by_project ON tasks(project, archived_at DESC, id) WHERE archived_at IS NOT NULL")
                    try execute("CREATE INDEX archive_by_date ON tasks(archived_at DESC, id) WHERE archived_at IS NOT NULL")
                    try execute("CREATE INDEX archive_by_source ON tasks(project, source, reference) WHERE archived_at IS NOT NULL")
                    try execute("CREATE INDEX completed_runs ON tasks(completed_run) WHERE completed_run IS NOT NULL")
                    try execute("""
                        CREATE TABLE task_activity (
                            id TEXT PRIMARY KEY REFERENCES tasks(id) ON DELETE CASCADE, payload BLOB NOT NULL
                        )
                        """)
                    try execute("CREATE VIRTUAL TABLE archive_search USING fts5(id UNINDEXED, content, tokenize='unicode61 remove_diacritics 2')")
                    try execute("PRAGMA user_version = 1")
                }
            case 1: break
            default: throw BuroError(L("Версия файла рабочего пространства не поддерживается."))
            }
            // A removal only changes membership in the desk. Keep task payloads and history.
            try execute("CREATE TABLE IF NOT EXISTS desk_removed (kind TEXT, id TEXT, shared INTEGER NOT NULL, PRIMARY KEY(kind,id))")
            try execute("CREATE TABLE IF NOT EXISTS desk_restored (source TEXT PRIMARY KEY, copy TEXT NOT NULL)")
        } catch {
            sqlite3_close(connection)
            connection = nil
            throw error
        }
        history.countLimit = 64
        history.totalCostLimit = 12 * 1024 * 1024
    }
    deinit { sqlite3_close(connection) }

    func transaction<T>(_ changes: () throws -> T) throws -> T {
        if let activityError { throw activityError }
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try changes()
            if let activityError { throw activityError }
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    private static let visible = """
        tasks.id NOT IN (SELECT id FROM desk_removed WHERE kind='c') AND
        tasks.project NOT IN (SELECT id FROM desk_removed WHERE kind='p')
        """

    func markRemoved(_ id: UUID, project: Bool, shared: Bool) throws {
        try execute("INSERT OR IGNORE INTO desk_removed(kind,id,shared) VALUES(?,?,?)",
                    [.text(project ? "p" : "c"),.text(id.uuidString),.integer(shared ? 1 : 0)])
    }

    func removedCards() throws -> [Card] {
        try rows("""
            SELECT payload, has_activity FROM tasks
            WHERE NOT (\(Self.visible)) AND id NOT IN (SELECT source FROM desk_restored)
            ORDER BY rowid DESC
            """,[],decodeCard)
    }

    func recordRestored(_ original: UUID, copy: UUID) throws {
        try execute("INSERT INTO desk_restored(source,copy) VALUES(?,?)",
                    [.text(original.uuidString),.text(copy.uuidString)])
    }

    func sharedRemovals() throws -> Set<String> {
        try Set(rows("SELECT kind, id FROM desk_removed WHERE shared=1") {
            Self.text($0,0) + Self.text($0,1).lowercased().replacingOccurrences(of:"-",with:"")
        })
    }

    func loadBoard() throws -> Board? {
        guard var board = try rows("SELECT payload FROM configuration WHERE id = 1",[],decodeBoard).first else { return nil }
        board.cards = try rows("SELECT payload, has_activity FROM tasks WHERE archived_at IS NULL AND \(Self.visible) ORDER BY position, id",[],decodeCard)
        return board
    }

    func saveConfiguration(_ board: Board) throws {
        var configuration = board
        configuration.cards = []
        try execute("INSERT OR REPLACE INTO configuration(id, payload) VALUES(1, ?)",[.blob(try encoder.encode(configuration))])
    }

    /// The caller commits the returned card only after the transaction succeeds.
    func save(_ card: Card, position: Int, replacing previous: Card?) throws -> Card {
        var updated = card
        let wroteActivity = !card.$activity.isDeferred
        if wroteActivity {
            previous?.$activity.keepSnapshot()
            updated.activitySummary = card.activity.isEmpty ? nil : TaskActivitySummary(card)
        } else if card.activitySummary?.unreadID != card.unreadResultID && card.unreadResultID != nil {
            updated.activitySummary = TaskActivitySummary(card)
        }
        let hasActivity = updated.activitySummary != nil
        var payload = updated
        payload.activity = []
        try execute("""
            INSERT INTO tasks(id, position, project, source, reference, title, archived_at, running, has_activity, completed_run, payload)
            VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET position=excluded.position, project=excluded.project,
                source=excluded.source, reference=excluded.reference, title=excluded.title, archived_at=excluded.archived_at,
                running=excluded.running, has_activity=excluded.has_activity, completed_run=excluded.completed_run, payload=excluded.payload
            """, [
                .text(card.id.uuidString),.integer(position),.text(card.project.uuidString),.text(card.source),
                .text(card.reference),.text(card.title),card.archivedAt.map { .number($0.timeIntervalSinceReferenceDate) } ?? .null,
                .integer(card.running == true ? 1 : 0),.integer(hasActivity ? 1 : 0),
                (card.lastRunSucceeded == true && card.running != true ? updated.activitySummary?.lastCompletedRun : nil)
                    .map { .text($0.uuidString) } ?? .null,.blob(try encoder.encode(payload))
            ])
        if wroteActivity && hasActivity {
            try execute("INSERT OR REPLACE INTO task_activity(id, payload) VALUES(?, ?)",
                        [.text(card.id.uuidString),.blob(try encoder.encode(card.activity))])
            updated.deferActivity(in:self)
        } else if wroteActivity && previous?.activitySummary != nil {
            try execute("DELETE FROM task_activity WHERE id = ?",[.text(card.id.uuidString)])
        }
        if wroteActivity { history.removeObject(forKey:card.id as NSUUID) }
        return updated
    }

    func movePosition(_ id: UUID, to position: Int) throws {
        try execute("UPDATE tasks SET position = ? WHERE id = ?",[.integer(position),.text(id.uuidString)])
    }
    func compactPositions() throws {
        try execute("""
            WITH positions AS MATERIALIZED (
                SELECT id, row_number() OVER (ORDER BY position, id) - 1 AS new_position
                FROM tasks WHERE archived_at IS NULL
            )
            UPDATE tasks SET position = positions.new_position
            FROM positions WHERE tasks.id = positions.id AND tasks.position <> positions.new_position
            """)
    }
    func delete(_ card: Card) throws {
        card.$activity.keepSnapshot()
        try execute("DELETE FROM tasks WHERE id = ?",[.text(card.id.uuidString)])
        history.removeObject(forKey:card.id as NSUUID)
    }

    func archive(_ card: Card, position: Int, previous: Card) throws {
        let text = ([card.title,card.reference,card.detail,card.draft,card.archivedAgent ?? ""] +
                    card.visibleActivity.filter(\.isConversationEntry).map(\.text) +
                    (card.isSupportTicket ? TicketContent(card).posts.map(\.body) : []))
            .joined(separator:"\n")
        _ = try save(card,position:position,replacing:previous)
        try execute("INSERT INTO archive_search(rowid, id, content) SELECT rowid, id, ? FROM tasks WHERE id = ?",
                    [.text(text),.text(card.id.uuidString)])
    }
    func removeFromArchive(_ id: UUID) throws {
        try execute("DELETE FROM archive_search WHERE rowid = (SELECT rowid FROM tasks WHERE id = ?)",[.text(id.uuidString)])
    }

    func archivedCard(_ id: UUID) throws -> Card? {
        try rows("SELECT payload, has_activity FROM tasks WHERE id = ? AND archived_at IS NOT NULL AND \(Self.visible)",
                 [.text(id.uuidString)],decodeCard).first
    }
    func containsArchived(_ key: TaskSourceKey) throws -> Bool {
        try !rows("SELECT 1 FROM tasks WHERE project = ? AND source = ? AND reference = ? AND archived_at IS NOT NULL LIMIT 1",
                  [.text(key.project.uuidString),.text(key.source),.text(key.reference)]) { _ in true }.isEmpty
    }
    func archivedRows(project: UUID?, query: String, limit: Int, offset: Int) throws -> [ArchivedTaskRow] {
        let words = query.prefix(250).split { !$0.isLetter && !$0.isNumber }
        if !query.trim.isEmpty && words.isEmpty { return [] }
        let expression = words.prefix(12).map { "\"\($0)\"*" }.joined(separator:" AND ")
        var sql = "SELECT tasks.id, tasks.project, tasks.title, tasks.reference, tasks.archived_at FROM tasks"
        var parameters: [Value] = []
        if !expression.isEmpty {
            sql += " JOIN archive_search ON archive_search.rowid = tasks.rowid"
        }
        sql += " WHERE tasks.archived_at IS NOT NULL AND \(Self.visible)"
        if !expression.isEmpty {
            sql += " AND archive_search MATCH ?"
            parameters.append(.text(expression))
        }
        if let project {
            sql += " AND tasks.project = ?"
            parameters.append(.text(project.uuidString))
        }
        sql += " ORDER BY tasks.archived_at DESC, tasks.id LIMIT ? OFFSET ?"
        parameters += [.integer(limit),.integer(offset)]
        return try rows(sql,parameters) { row in
            guard let id = UUID(uuidString:Self.text(row,0)), let project = UUID(uuidString:Self.text(row,1)) else { throw error() }
            return ArchivedTaskRow(id:id,project:project,title:Self.text(row,2),reference:Self.text(row,3),
                                   date:Date(timeIntervalSinceReferenceDate:sqlite3_column_double(row,4)))
        }
    }
    func archivedCards() throws -> [Card] {
        try rows("SELECT payload, has_activity FROM tasks WHERE archived_at IS NOT NULL AND \(Self.visible) ORDER BY archived_at DESC",[],decodeCard)
    }
    func completedRuns() throws -> Set<UUID> {
        let ids = try rows("SELECT DISTINCT completed_run FROM tasks WHERE completed_run IS NOT NULL") {
            UUID(uuidString:Self.text($0,0))
        }
        return Set(ids.compactMap { $0 })
    }

    func activity(for id: UUID) -> [Activity] {
        if let cached = history.object(forKey:id as NSUUID) { return cached.entries }
        do {
            guard let payload = try rows("SELECT payload FROM task_activity WHERE id = ?",[.text(id.uuidString)],{ Self.blob($0,0) }).first else {
                throw BuroError(L("Не удалось прочитать переписку задачи."))
            }
            let items = try decoder.decode([Activity].self,from:payload)
            history.setObject(CachedActivity(items),forKey:id as NSUUID,cost:payload.count)
            return items
        } catch {
            activityError = error
            return []
        }
    }

    private func decodeBoard(_ row: OpaquePointer) throws -> Board {
        try decoder.decode(Board.self,from:Self.blob(row,0))
    }
    private func decodeCard(_ row: OpaquePointer) throws -> Card {
        var card = try decoder.decode(Card.self,from:Self.blob(row,0))
        if sqlite3_column_int(row,1) != 0 { card.deferActivity(in:self) }
        return card
    }
    private static func text(_ row: OpaquePointer, _ column: Int32) -> String {
        guard let pointer = sqlite3_column_text(row,column) else { return "" }
        return String(decoding:UnsafeBufferPointer(start:pointer,count:Int(sqlite3_column_bytes(row,column))),as:UTF8.self)
    }
    private static func blob(_ row: OpaquePointer, _ column: Int32) -> Data {
        guard let pointer = sqlite3_column_blob(row,column) else { return Data() }
        return Data(bytes:pointer,count:Int(sqlite3_column_bytes(row,column)))
    }
    private func error() -> BuroError {
        BuroError(sqlite3_errmsg(connection).map { String(cString:$0) } ?? "SQLite")
    }

    private func execute(_ sql: String, _ values: [Value] = []) throws {
        try statement(sql,values) { query in
            var code = sqlite3_step(query)
            while code == SQLITE_ROW { code = sqlite3_step(query) }
            guard code == SQLITE_DONE else { throw error() }
        }
    }
    private func rows<T>(_ sql: String, _ values: [Value] = [], _ read: (OpaquePointer) throws -> T) throws -> [T] {
        try statement(sql,values) { query in
            var result: [T] = []
            while true {
                switch sqlite3_step(query) {
                case SQLITE_ROW: result.append(try read(query))
                case SQLITE_DONE: return result
                default: throw error()
                }
            }
        }
    }
    private func statement<T>(_ sql: String, _ values: [Value], _ use: (OpaquePointer) throws -> T) throws -> T {
        var prepared: OpaquePointer?
        guard sqlite3_prepare_v2(connection,sql,-1,&prepared,nil) == SQLITE_OK, let prepared else { throw error() }
        defer { sqlite3_finalize(prepared) }
        for (index,value) in values.enumerated() {
            let parameter = Int32(index + 1)
            let code: Int32
            switch value {
            case .text(let text):
                code = text.withCString { sqlite3_bind_text(prepared,parameter,$0,Int32(text.utf8.count),Self.transient) }
            case .blob(let data):
                code = data.withUnsafeBytes { sqlite3_bind_blob64(prepared,parameter,$0.baseAddress,UInt64($0.count),Self.transient) }
            case .number(let number): code = sqlite3_bind_double(prepared,parameter,number)
            case .integer(let number): code = sqlite3_bind_int64(prepared,parameter,Int64(number))
            case .null: code = sqlite3_bind_null(prepared,parameter)
            }
            guard code == SQLITE_OK else { throw error() }
        }
        return try use(prepared)
    }
}
