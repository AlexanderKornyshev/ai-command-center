import Darwin
import Foundation

enum ProjectRemoteTools {
    static let transferLimit = 256 * 1024

    static func ssh(host: String, command: String, configuration: URL? = nil) async throws -> String {
        guard ProjectConnections.validSSH(host), !command.trim.isEmpty, command.utf8.count <= 16000,
              !command.utf8.contains(0) else { throw BuroError("Provide a valid SSH command.") }
        let config = configuration.map { ["-F",$0.path] } ?? []
        let result = try await execute("/usr/bin/ssh", arguments:config + [
            "-T", "-oBatchMode=yes", "-oStrictHostKeyChecking=yes", "-oConnectTimeout=8",
            "-oClearAllForwardings=yes", "-oForwardAgent=no", "-oForwardX11=no",
            "-oPermitLocalCommand=no", "-oControlMaster=no", "-oControlPath=none", "--", host, command
        ],limit:48000,seconds:40)
        let output = String(decoding:result.data,as:UTF8.self)
        let suffix = result.truncated ? "\n" + "Output truncated." : ""
        let report = "SSH: \(result.status)\n\(output)" + suffix
        if result.status != 0 { throw BuroError(report) }
        return report
    }

    static func ftp(_ config: FTPConnection, password: String, operation: String,
                    path: String, upload: Data? = nil, base64: Bool = false) async throws -> String {
        guard let url = config.url(path:path,directory:operation == "list"),
              password.rangeOfCharacter(from:.controlCharacters) == nil,
              password.utf8.count <= 2048 else { throw BuroError("Invalid FTP path or settings.") }
        var arguments = ["--disable","--config","-","--globoff","--noproxy","*","--proto","=ftp,ftps",
                         "--connect-timeout","8","--max-time","25","--max-filesize",String(transferLimit),
                         "--silent","--show-error"]
        if config.requireTLS { arguments.append("--ssl-reqd") }
        var temporary: URL?
        defer { if let temporary { try? FileManager.default.removeItem(at:temporary) } }
        if operation == "list" { arguments.append("--list-only") }
        if operation == "upload" {
            guard let upload, upload.count <= transferLimit else { throw BuroError("The maximum file size is 256 KiB.") }
            let directory = ScratchDirectory.root.appendingPathComponent("Buro-ftp-" + UUID().uuidString,isDirectory:true)
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
            temporary = directory
            let source = directory.appendingPathComponent("upload")
            try upload.write(to:source)
            arguments += ["--upload-file",source.path]
        }
        let credential = (config.user + ":" + password).replacingOccurrences(of:"\\",with:"\\\\")
            .replacingOccurrences(of:"\"",with:"\\\"")
        let result = try await execute("/usr/bin/curl",arguments:arguments + ["--url",url.absoluteString],
                                       input:Data("user = \"\(credential)\"\n".utf8),limit:transferLimit,seconds:30)
        let output = String(decoding:result.data,as:UTF8.self)
        guard result.status == 0 else { throw BuroError("FTP: \(result.status)\n" + output) }
        guard !result.truncated else { throw BuroError("FTP response exceeds 256 KiB.") }
        if operation == "upload" { return "File uploaded." }
        if base64 { return result.data.base64EncodedString() }
        guard let text = String(data:result.data,encoding:.utf8) else {
            throw BuroError("The file contains binary data. Use encoding=base64.")
        }
        return text
    }

    private struct Result {
        let status: Int32
        let data: Data
        let truncated: Bool
    }

    private static func execute(_ path: String, arguments: [String], input: Data? = nil,
                                limit: Int, seconds: Int) async throws -> Result {
        let command = RemoteToolProcess()
        return try await withTaskCancellationHandler {
            try await Task.detached(priority:.userInitiated) {
                try command.run(path,arguments:arguments,input:input,limit:limit,seconds:seconds)
            }.value
        } onCancel: { command.cancel() }
    }

    private final class RemoteToolProcess: @unchecked Sendable {
        private let lock = NSLock()
        private var process: Process?
        private var cancelled = false
        private var timedOut = false

        func cancel(timeout: Bool = false) {
            lock.lock()
            cancelled = true
            timedOut = timeout
            let active = process
            lock.unlock()
            guard let active, active.isRunning else { return }
            active.terminate()
            DispatchQueue.global().asyncAfter(deadline:.now()+1) {
                if active.isRunning { kill(active.processIdentifier,SIGKILL) }
            }
        }

        func run(_ path: String, arguments: [String], input: Data?, limit: Int, seconds: Int) throws -> Result {
            let process = Process(), output = Pipe()
            let stdin = input.map { _ in Pipe() }
            let writer = try stdin.map { try JSONLineWriter($0.fileHandleForWriting) }
            process.executableURL = URL(fileURLWithPath:path)
            process.arguments = arguments
            process.standardInput = stdin as Any? ?? FileHandle.nullDevice
            process.standardOutput = output
            process.standardError = output
            try start(process)
            defer {
                lock.lock()
                self.process = nil
                lock.unlock()
            }
            let timer = DispatchWorkItem { [weak self] in self?.cancel(timeout:true) }
            DispatchQueue.global().asyncAfter(deadline:.now()+Double(seconds),execute:timer)
            defer { timer.cancel() }
            if let input, let stdin {
                defer { writer?.close() }
                do { try stdin.fileHandleForWriting.write(contentsOf:input) }
                catch { cancel(); throw error }
            }
            var data = Data()
            var truncated = false
            while let next = try output.fileHandleForReading.read(upToCount:8192), !next.isEmpty {
                let left = limit - data.count
                data.append(next.prefix(left))
                if next.count > left { truncated = true }
            }
            process.waitUntilExit()
            try checkCancellation()
            return Result(status:process.terminationStatus,data:data,truncated:truncated)
        }

        private func checkCancellation() throws {
            lock.lock()
            defer { lock.unlock() }
            if timedOut { throw BuroError("The remote request timed out.") }
            if cancelled { throw CancellationError() }
        }

        private func start(_ process: Process) throws {
            lock.lock()
            defer { lock.unlock() }
            if cancelled { throw CancellationError() }
            try process.run()
            self.process = process
        }
    }
}

// The same pinned SSH connection as project tools. Task text goes only via stdin.
extension ProjectRemoteTools {
    enum UbuntuTransport {
        static func request(_ data: Data, development: Bool = false) async throws -> Data {
            // JSON escapes can require six bytes per byte of original text.
            guard data.count <= (development ? 65536 : 6 * 16000 + 8192) else { throw BuroError("Слишком большой запрос.") }
            let result = try await ProjectRemoteTools.execute("/usr/bin/ssh", arguments:[
                "-T","-oBatchMode=yes","-oStrictHostKeyChecking=yes","-oConnectTimeout=8",
                "-oClearAllForwardings=yes","-oForwardAgent=no","-oForwardX11=no",
                "-oPermitLocalCommand=no","-oControlMaster=no","-oControlPath=none","--","ubuntu-cable",
                "exec /usr/bin/python3 -I -B \"$HOME/.local/opt/acc-ru/Ubuntu/opencode_jobs.py\" --card"
            ],input:data,limit:development ? 10*1024*1024 : 262144,seconds:development ? 75 : 55)
            guard result.status == 0, !result.truncated, !result.data.isEmpty else {
                throw BuroError("Нет подтверждения Ubuntu. Проверьте соединение ubuntu-cable и обновите состояние.")
            }
            return result.data
        }
    }
}
typealias UbuntuTransport = ProjectRemoteTools.UbuntuTransport
