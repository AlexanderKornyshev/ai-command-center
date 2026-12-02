import CryptoKit
import Foundation
import SQLite3

final class CoordinatorHistory {
    enum State {
        case running
        case ended(turn: String, status: String, date: Date)
        case unavailable(String)
        case unknown(String)
    }

    private let database: OpaquePointer?
    private let statement: OpaquePointer?
    private let available: Bool
    private var latest: [String:State] = [:]

    init(file: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/thread_history_1.sqlite")) {
        var database: OpaquePointer?
        var statement: OpaquePointer?
        let opened = sqlite3_open_v2(file.path,&database,SQLITE_OPEN_READONLY,nil)
        if opened == SQLITE_OK {
            sqlite3_busy_timeout(database,30)
            let query = """
                SELECT turn_id, status, started_at, completed_at FROM thread_turns
                WHERE thread_id = ?1 AND (?2 IS NULL OR turn_id = ?2)
                ORDER BY rollout_ordinal DESC LIMIT 1
                """
            available = sqlite3_prepare_v2(database,query,-1,&statement,nil) == SQLITE_OK
        } else { available = false }
        self.database = database
        self.statement = statement
    }

    deinit {
        sqlite3_finalize(statement)
        sqlite3_close(database)
    }

    func state(thread: String, turn: String? = nil) -> State {
        guard UUID(uuidString:thread) != nil else { return .unknown(L("В реестре нет корректной ссылки на чат Codex")) }
        let key = thread + "/" + (turn ?? "")
        if let state = latest[key] { return state }
        let state = read(thread:thread,turn:turn)
        latest[key] = state
        return state
    }

    private func read(thread: String, turn: String?) -> State {
        let unavailable = State.unavailable(L("История запусков Codex временно недоступна"))
        guard available, let statement else { return unavailable }
        defer { sqlite3_reset(statement); sqlite3_clear_bindings(statement) }
        let transient = unsafeBitCast(-1,to:sqlite3_destructor_type.self)
        guard sqlite3_bind_text(statement,1,thread,-1,transient) == SQLITE_OK else { return unavailable }
        if let turn, sqlite3_bind_text(statement,2,turn,-1,transient) != SQLITE_OK { return unavailable }
        let result = sqlite3_step(statement)
        if result == SQLITE_DONE { return .unavailable(L("В истории Codex нет записи об этом запуске")) }
        guard result == SQLITE_ROW, let id = sqlite3_column_text(statement,0), let value = sqlite3_column_text(statement,1) else { return unavailable }
        let status = String(cString:value)
        if ["in_progress","running","started","pending"].contains(status) { return .running }
        guard ["completed","interrupted","failed","cancelled","canceled","aborted"].contains(status),
              sqlite3_column_type(statement,3) != SQLITE_NULL else { return .unknown(L("Codex не подтвердил завершение запуска")) }
        let end = sqlite3_column_int64(statement,3)
        guard end > 0, end >= sqlite3_column_int64(statement,2) else { return .unknown(L("История Codex не содержит корректного времени завершения")) }
        return .ended(turn:String(cString:id),status:status,date:Date(timeIntervalSince1970:Double(end)))
    }
}

struct CoordinatorRelease: Codable, Identifiable {
    private static let fileAccess = NSLock()
    private static var reopened: Set<String> = []
    let id: String
    let record: URL
    let task: String
    let title: String
    let date: Date
    let reason: String
    private(set) var reopenedAt: Date?

    init(record: URL, task: String, title: String, fingerprint: Data, reason: String) {
        id = SHA256.hash(data:Data(record.path.utf8) + Data([0]) + fingerprint).map { String(format:"%02x",$0) }.joined()
        self.record = record
        self.task = task
        self.title = title
        self.reason = reason
        date = Date()
    }

    private static func folder(in directory: URL) -> URL {
        directory.appendingPathComponent("coordinator-releases",isDirectory:true)
    }

    private func saved(in directory: URL) -> Self? {
        let file = Self.folder(in:directory).appendingPathComponent(id + ".json")
        guard let data = try? Data(contentsOf:file), let saved = try? JSONDecoder().decode(Self.self,from:data),
              saved.id == id && saved.record == record else { return nil }
        return saved
    }

    func exists(in directory: URL) -> Bool {
        Self.fileAccess.withLock {
            guard !Self.reopened.contains(id), let saved = saved(in:directory) else { return false }
            return saved.reopenedAt == nil
        }
    }

    func markReopened(in directory: URL) {
        Self.fileAccess.withLock {
            guard var saved = saved(in:directory), saved.reopenedAt == nil else { return }
            Self.reopened.insert(id)
            saved.reopenedAt = Date()
            try? saved.write(in:directory)
        }
    }

    func save(in directory: URL) throws {
        try Self.fileAccess.withLock {
            if !Self.reopened.contains(id), let saved = saved(in:directory), saved.reopenedAt == nil { return }
            let folder = Self.folder(in:directory)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try write(in:directory)
            Self.reopened.remove(id)
        }
    }

    private func write(in directory: URL) throws {
        let file = Self.folder(in:directory).appendingPathComponent(id + ".json")
        try JSONEncoder().encode(self).writeAtomically(to:file)
    }

    static func recent(in directory: URL) -> [Self] {
        let files = (try? FileManager.default.contentsOfDirectory(at:folder(in:directory),includingPropertiesForKeys:nil)) ?? []
        return files.compactMap { file in
            guard file.pathExtension == "json", let data = try? Data(contentsOf:file) else { return nil }
            return try? JSONDecoder().decode(Self.self,from:data)
        }.sorted { $0.date > $1.date }
    }
}
