import Foundation
import Darwin

struct WritePlan: Decodable {
    enum Kind: String, Decodable { case files, folder, operation, read, question }
    struct Change: Decodable {
        enum Operation: String, Decodable { case edit, create, delete, move }
        let operation: Operation
        let path: String
        let destination: String?
    }
    let kind: Kind
    let changes: [Change]
    let dependencies: [UUID]
    let checkResources: [String]
    let checkFiles: [String]
    let checks: String
    let reason: String

    static let schema = """
    {
      "type":"object","additionalProperties":false,
      "required":["kind","changes","dependencies","checkResources","checkFiles","checks","reason"],
      "properties":{
        "kind":{"type":"string","enum":["files","folder","operation","read","question"]},
        "changes":{"type":"array","items":{"type":"object","additionalProperties":false,
          "required":["operation","path","destination"],
          "properties":{"operation":{"type":"string","enum":["edit","create","delete","move"]},
            "path":{"type":"string"},"destination":{"type":["string","null"]}}}},
        "dependencies":{"type":"array","items":{"type":"string"}},
        "checkResources":{"type":"array","items":{"type":"string"}},
        "checkFiles":{"type":"array","items":{"type":"string"}},
        "checks":{"type":"string"},"reason":{"type":"string"}
      }
    }
    """

    func files(in folder: String) throws -> StageFiles {
        guard !checks.trim.isEmpty || (checkFiles.isEmpty && checkResources.isEmpty) else {
            throw BuroError(L("Для общих ресурсов не описана проверка."))
        }
        var paths: [String] = []
        for change in changes {
            paths.append(change.path)
            if change.operation == .move {
                guard let destination = change.destination else { throw BuroError(L("Не указано назначение переноса.")) }
                paths.append(destination)
            } else if change.destination != nil {
                throw BuroError(L("Назначение можно указывать только для переноса."))
            }
        }
        guard !paths.isEmpty else { throw BuroError(L("Исполнитель не указал файлы записи.")) }
        return try StageFiles(paths:paths,folder:folder)
    }

    func verification(in folder: String) throws -> StageFiles {
        return try StageFiles(paths:checkFiles,folder:folder)
    }
}

struct WriteStageResult: Decodable {
    enum State: String, Decodable { case done, replan, failed, blocked }
    let state: State
    let answer: String

    static let schema = """
    {"type":"object","additionalProperties":false,"required":["state","answer"],
     "properties":{"state":{"type":"string","enum":["done","replan","failed","blocked"]},"answer":{"type":"string"}}}
    """
}

// Canonical files only. Paths may be missing but must have an existing, resolved parent.
struct StageFiles: Equatable {
    let paths: [String]
    init() { paths = [] }

    init(paths: [String], folder: String) throws {
        let root = WriteScope(folder:folder)
        let resolved = try paths.map { path in
            guard !path.trim.isEmpty, !path.contains(where: \.isNewline), !path.utf8.contains(0),
                  !path.split(separator:"/").contains("..") else { throw BuroError(L("Некорректный путь «%@».",path)) }
            let url = path.hasPrefix("/") ? URL(fileURLWithPath:path) :
                URL(fileURLWithPath:root.root,isDirectory:true).appendingPathComponent(path)
            let real = WriteScope(folder:url.path).root
            let prefix = root.root.hasSuffix("/") ? root.root : root.root + "/"
            let name = URL(fileURLWithPath:real).lastPathComponent
            guard name.range(of:#"\.tmp\.[0-9]+\.[0-9a-f]{12}$"#,options:.regularExpression) == nil else {
                throw BuroError(L("Путь «%@» совпадает с именем временного файла редактора.",path))
            }
            guard real.hasPrefix(prefix), real != root.root,
                  !real.dropFirst(root.root.count).split(separator:"/").contains(where:{
                      [".git",".agents",".codex",".aws"].contains($0.lowercased())
                  }) else { throw BuroError(L("Путь «%@» требует очереди рабочей папки.",path)) }
            var info = stat()
            if lstat(real,&info) == 0 {
                guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else {
                    throw BuroError(L("Путь «%@» не является обычным файлом с единственной ссылкой.",path))
                }
            } else {
                guard errno == ENOENT, stat(URL(fileURLWithPath:real).deletingLastPathComponent().path,&info) == 0,
                      info.st_mode & S_IFMT == S_IFDIR else {
                    throw BuroError(L("Для «%@» нужен существующий родительский каталог.",path))
                }
            }
            return real
        }
        self.paths = Set(resolved).sorted()
    }
}

struct RunResources {
    var paths: [WriteScope] = []
    var shared: [String] = []

    static func folder(_ folder: String) -> Self { Self(paths:[WriteScope(folder:folder)]) }
    static func files(_ files: StageFiles, shared: [String] = []) -> Self {
        var resources = Self(paths:files.paths.map { WriteScope(folder:$0) })
        for entry in shared {
            let name = entry.trim
            if name.hasPrefix("/") { resources.paths.append(WriteScope(folder:name)) }
            else if !name.isEmpty { resources.shared.append(name.precomposedStringWithCanonicalMapping.lowercased()) }
        }
        return resources
    }

    func conflict(with other: Self, relativeTo folder: String) -> String? {
        if paths.contains(where: { $0.root == "/" }) || other.paths.contains(where: { $0.root == "/" }) {
            // Значение сравнивают с «полный доступ» в Runs.swift: перевод подставляется при показе.
        return "полный доступ"
        }
        let root = WriteScope(folder:folder)
        for path in paths {
            if let match = other.paths.first(where: { path.conflicts(with:$0) }) {
                let specific = path.contains(match.root) ? match.root : path.root
                if specific != root.root && root.contains(specific) {
                    let prefix = root.root.hasSuffix("/") ? root.root : root.root + "/"
                    return String(specific.dropFirst(prefix.count))
                }
                return specific
            }
        }
        return shared.first(where:other.shared.contains)
    }
}

enum WriteIsolation {
    struct Unavailable: LocalizedError {
        let detail: String
        var errorDescription: String? { detail }
    }
    static let codexProfile = "buro-stage"

    static func codexFilesystem(_ files: StageFiles, temporary: String) -> [String:String] {
        var entries = [":root":"read", temporary:"write"]
        for path in files.paths { entries[path] = "write" }
        return entries
    }

    // JSON strings use the same escapes as TOML basic strings for these paths.
    static func quote(_ path: String) -> String {
        let data = try! JSONEncoder.withoutEscapingSlashes.encode(path)
        return String(decoding:data,as:UTF8.self)
    }

    static func claudeProfile(_ files: StageFiles, temporary: String, scratchOnlyCheck: Bool = false) -> String {
        let fileRules = files.paths.map { "(literal \(quote($0)))" }.joined(separator:" ")
        // Claude's atomic editor creates a sibling containing its own PID, then replaces the target.
        let suffix = "[.]" + String(repeating:"[0-9a-f]",count:12) + "$"
        let atomicFiles = files.paths.map {
            "(regex (string-append \"^\" (regex-quote \(quote($0 + ".tmp."))) (param \"BURO_EDITOR_PID\") \(quote(suffix))))"
        }.joined(separator:" ")
        let existing = files.paths.flatMap { path -> [String] in
            let target = URL(fileURLWithPath:path)
            let folder = target.deletingLastPathComponent()
            let prefix = target.lastPathComponent + ".tmp."
            return ((try? FileManager.default.contentsOfDirectory(atPath:folder.path)) ?? [])
                .filter { $0.hasPrefix(prefix) }.map { "(literal \(quote(folder.appendingPathComponent($0).path)))" }
        }.joined(separator:" ")
        let outputs = fileRules.isEmpty ? "" :
            "(allow file-write* \(fileRules) \(atomicFiles))"
        let protected = existing.isEmpty ? "" : "(deny file-write* \(existing))"
        // Scratch-only verification can create symlink fixtures without a writable project path.
        let symlinks = scratchOnlyCheck && files.paths.isEmpty ? "" : "(deny file-write-create (vnode-type SYMLINK))"
        return """
        (version 1)
        (allow default)
        (deny file-write*)
        (allow file-write* (subpath \(quote(temporary))))
        (allow file-write-data (literal "/dev/null"))
        \(outputs)
        \(protected)
        \(symlinks)
        (deny appleevent-send)
        """
    }

    static func claudeArguments(_ files: StageFiles, temporary: String, executable: String, scratchOnlyCheck: Bool = false) -> [String] {
        ["-c",#"exec /usr/bin/sandbox-exec -D "BURO_EDITOR_PID=$$" "$@""#,"buro-claude",
         "-p",claudeProfile(files,temporary:temporary,scratchOnlyCheck:scratchOnlyCheck),executable]
    }

    static func claudeReadOnlyShell(at directory: URL) throws -> [String:String] {
        let scratch = directory.appendingPathComponent("shell-scratch",isDirectory:true)
        let wrapper = directory.appendingPathComponent("read-only-shell")
        try FileManager.default.createDirectory(at:scratch,withIntermediateDirectories:false)
        let temporary = WriteScope(folder:scratch.path).root
        // Keep the wrapper and profile outside the shell's writable directory.
        // Write directly to the new runtime directory so Foundation does not need a replacement directory.
        try claudeProfile(StageFiles(),temporary:temporary).write(
            to:directory.appendingPathComponent("read-only-shell.sb"),atomically:false,encoding:.utf8)
        let script = """
        #!/bin/sh
        exec /usr/bin/sandbox-exec -f "${0%/*}/read-only-shell.sb" /bin/bash -c "$1"
        """
        try script.write(to:wrapper,atomically:false,encoding:.utf8)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:wrapper.path)
        return ["CLAUDE_CODE_SHELL":"/bin/bash","CLAUDE_CODE_SHELL_PREFIX":wrapper.path,"CLAUDE_CODE_TMPDIR":temporary,
                "TMPDIR":temporary + "/","GIT_OPTIONAL_LOCKS":"0"]
    }

    static func unavailable(_ engine: Engine) -> String? {
        do {
            let folder = ScratchDirectory.root.appendingPathComponent("Buro-isolation-" + UUID().uuidString)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
            defer { try? FileManager.default.removeItem(at:folder) }
            let root = WriteScope(folder:folder.path).root
            let files = try StageFiles(paths:["output"],folder:root)
            try Data("control".utf8).write(to:folder.appendingPathComponent("control"))
            let process = Process()
            process.currentDirectoryURL = folder
            let edit = engine == .codex ? "echo ok > output" :
                #"echo ok > "output.tmp.$$.123456abcdef"; mv "output.tmp.$$.123456abcdef" output"#
            let command = ["set -eu; \(edit); if (echo bad > control) 2>/dev/null; then exit 1; fi"]
            if engine == .codex {
                process.executableURL = try LocalCLI.path(engine)
                let entries = [":root":"read", files.paths[0]:"write"]
                process.arguments = codexArguments(entries) + ["sandbox","/bin/sh","-c"] + command
            } else {
                // Deny writes to the project except for the one declared output.
                let scratch = folder.appendingPathComponent("scratch")
                try FileManager.default.createDirectory(at:scratch,withIntermediateDirectories:false)
                process.executableURL = URL(fileURLWithPath:"/bin/sh")
                process.arguments = claudeArguments(files,temporary:WriteScope(folder:scratch.path).root,executable:"/bin/sh")
                    + ["-c"] + command
            }
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.environment = LocalCLI.environment()
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw BuroError(L("проверка файловой песочницы завершилась с кодом %d",process.terminationStatus)) }
            return nil
        } catch {
            return "\(engine.rawValue) · \(error.localizedDescription)"
        }
    }

    static func codexArguments(_ filesystem: [String:String]) -> [String] {
        let entries = filesystem.sorted(by:{ $0.key < $1.key }).map { "\(quote($0.key))=\(quote($0.value))" }
        return ["-c","default_permissions=\(quote(codexProfile))",
                "-c","permissions.\(codexProfile).filesystem={\(entries.joined(separator:","))}"]
    }
}

private extension JSONEncoder {
    static var withoutEscapingSlashes: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        return encoder
    }
}
