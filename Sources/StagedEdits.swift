import Darwin
import Foundation

/// Только заявленные файлы. Рабочий каталог агента остаётся каноническим.
final class StagedEdits {
    struct Version: Equatable {
        let data: Data
        let mode: Int
    }
    struct Change {
        let path: String
        let proposal: Version?
    }
    struct Conflict: Error {
        let path: String
        let current: Version
        let draft: Version
    }

    let directory: URL
    private let root: String
    private var bases: [String:Version] = [:]
    private var paths: Set<String> = []
    private var mergeLabels: [String] {
        ["current","base","proposal"].map { "Buro \($0) \(directory.lastPathComponent)" }
    }

    init(root: String) throws {
        self.root = WriteScope(folder:root).root
        let temporary = WriteScope(folder:ScratchDirectory.root.path).root
        directory = URL(fileURLWithPath:temporary,isDirectory:true).appendingPathComponent("Buro-edits-" + UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    }

    func scope(including files: StageFiles) throws -> StageFiles {
        for path in files.paths where !paths.contains(path) {
            let draft = draftPath(path)
            try FileManager.default.createDirectory(at:URL(fileURLWithPath:draft).deletingLastPathComponent(),
                                                    withIntermediateDirectories:true)
            let base = try read(path)
            try write(base,to:draft)
            bases[path] = base
            paths.insert(path)
        }
        return try StageFiles(paths:paths.sorted().map(draftPath),folder:directory.path)
    }

    func changes() throws -> [Change] {
        try paths.sorted().compactMap { path in
            let proposal = try read(draftPath(path))
            if let proposal, hasMergeMarkers(proposal.data) {
                throw BuroError(L("Остался конфликт в «%@».",relative(path)))
            }
            return proposal == bases[path] ? nil : Change(path:path,proposal:proposal)
        }
    }

    /// Подготовка всех результатов предшествует любой записи. При ошибке записи
    /// возвращаем уже записанные файлы к состоянию, которое было перед применением.
    func apply(_ changes: [Change]) throws {
        let updates = try changes.compactMap { change -> (String,Version?,Version?)? in
            let current = try read(change.path)
            let merged = try merge(change,with:current)
            return current == merged ? nil : (change.path,current,merged)
        }
        var applied: [(String,Version?,Version?)] = []
        do {
            for (path,before,after) in updates {
                guard try read(path) == before else { throw BuroError(L("Файл изменился при применении «%@».",relative(path))) }
                try write(after,to:path)
                applied.append((path,before,after))
            }
        } catch {
            var unrestored: [String] = []
            for (path,before,after) in applied.reversed() {
                do {
                    guard try read(path) == after else { throw BuroError(L("Файл уже изменился.")) }
                    try write(before,to:path)
                } catch { unrestored.append(relative(path)) }
            }
            if !unrestored.isEmpty { throw BuroError(error.localizedDescription + L(" Проверь файлы после неполного отката: ") + unrestored.joined(separator:", ")) }
            throw error
        }
    }

    func resolve(_ conflict: Conflict) throws {
        try write(conflict.draft,to:draftPath(conflict.path))
        bases[conflict.path] = conflict.current
    }

    private func hasMergeMarkers(_ data: Data) -> Bool {
        guard data.range(of:Data(directory.lastPathComponent.utf8)) != nil,
              let text = String(data:data,encoding:.utf8) else { return false }
        let markers = Set(zip(["<<<<<<<","|||||||",">>>>>>>"],mergeLabels).map { "\($0) \($1)" })
        return text.split(whereSeparator:\.isNewline).contains { markers.contains(String($0)) }
    }

    func discard() { try? FileManager.default.removeItem(at:directory) }

    func relative(_ path: String) -> String { String(path.dropFirst(root.count + 1)) }
    private func draftPath(_ path: String) -> String { directory.appendingPathComponent(relative(path)).path }

    private func read(_ path: String) throws -> Version? {
        var info = stat()
        if lstat(path,&info) != 0 {
            if errno == ENOENT, WriteScope(folder:path).root == path { return nil }
            throw BuroError(L("Не удалось прочитать «%@».",path))
        }
        guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1, WriteScope(folder:path).root == path else {
            throw BuroError(L("Ожидался обычный файл «%@».",path))
        }
        return Version(data:try Data(contentsOf:URL(fileURLWithPath:path)),mode:Int(info.st_mode & 0o777))
    }

    private func write(_ version: Version?, to path: String) throws {
        let url = URL(fileURLWithPath:path)
        let parent = url.deletingLastPathComponent()
        guard WriteScope(folder:parent.path).root == parent.path else { throw BuroError(L("Путь к «%@» изменился.",path)) }
        guard let version else {
            if try read(path) != nil { try FileManager.default.removeItem(at:url) }
            return
        }
        try version.data.writeReplacingFile(at:url,mode:version.mode)
    }

    private func merge(_ change: Change, with current: Version?) throws -> Version? {
        let base = bases[change.path]
        if current == base || change.proposal == current { return change.proposal }
        guard let base, let current, let proposal = change.proposal,
              [base,current,proposal].allSatisfy({ !$0.data.contains(0) && String(data:$0.data,encoding:.utf8) != nil }),
              current.mode == base.mode || proposal.mode == base.mode || proposal.mode == current.mode else {
            throw BuroError(L("Конфликт создания, удаления или формата в «%@».",relative(change.path)))
        }
        let mode = proposal.mode == base.mode ? current.mode : proposal.mode
        let files = ["current","base","proposal","merged"].map {
            directory.appendingPathComponent(UUID().uuidString + "-" + $0)
        }
        defer { for file in files { try? FileManager.default.removeItem(at:file) } }
        for (version,file) in zip([current,base,proposal],files) { try version.data.write(to:file) }
        try Data().write(to:files[3])
        let output = try FileHandle(forWritingTo:files[3])
        defer { try? output.close() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath:"/usr/bin/git")
        process.arguments = ["merge-file","-p"] + mergeLabels.flatMap { ["-L",$0] } + files.prefix(3).map(\.path)
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let exited = DispatchSemaphore(value:0)
        process.terminationHandler = { _ in exited.signal() }
        try process.run()
        exited.wait()
        let version = Version(data:try Data(contentsOf:files[3]),mode:mode)
        if process.terminationStatus == 0 { return version }
        if (1...127).contains(process.terminationStatus), hasMergeMarkers(version.data) {
            throw Conflict(path:change.path,current:current,draft:version)
        }
        throw BuroError(L("Git не смог объединить «%@».",relative(change.path)))
    }
}
