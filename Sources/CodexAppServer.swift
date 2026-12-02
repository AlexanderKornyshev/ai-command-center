import Darwin
import Foundation

final class JSONLineWriter {
    private let handle: FileHandle
    private let lock = NSLock()

    init(_ handle: FileHandle) throws {
        self.handle = handle
        guard fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
            throw BuroError(L("Не удалось открыть канал связи с агентом."))
        }
    }

    func send(_ message: [String: Any]) throws {
        var data = try JSONSerialization.data(withJSONObject: message)
        data.append(10)
        lock.lock()
        defer { lock.unlock() }
        try handle.write(contentsOf: data)
    }

    func close() {
        lock.lock()
        defer { lock.unlock() }
        try? handle.close()
    }
}

enum CodexApprovalResources {
    static func permissionWrites(_ value: Any?) -> RunResources {
        guard let value, !(value is NSNull) else { return RunResources() }
        guard let profile = value as? [String:Any], Set(profile.keys).isSubset(of:["network","fileSystem"]) else {
            return .folder("/")
        }
        guard let filesystem = profile["fileSystem"], !(filesystem is NSNull) else { return RunResources() }
        guard let permissions = filesystem as? [String:Any],
              Set(permissions.keys).isSubset(of:["read","write","entries","globScanMaxDepth"]) else { return .folder("/") }
        var paths: [String] = []
        if let write = permissions["write"], !(write is NSNull) {
            guard let writes = write as? [String] else { return .folder("/") }
            paths = writes
        }
        if let entries = permissions["entries"], !(entries is NSNull) {
            guard let rules = entries as? [[String:Any]] else { return .folder("/") }
            for rule in rules {
                switch rule["access"] as? String {
                case "read", "deny": continue
                case "write":
                    guard let path = rule["path"] as? [String:Any], path["type"] as? String == "path",
                          let absolute = path["path"] as? String else { return .folder("/") }
                    paths.append(absolute)
                default: return .folder("/")
                }
            }
        }
        return writes(to:paths)
    }

    static func patchWrites(_ changes: [[String:Any]], root: String?) -> RunResources {
        var paths = root.map { [$0] } ?? []
        for change in changes {
            guard let path = change["path"] as? String, let kind = change["kind"] as? [String:Any] else { return .folder("/") }
            paths.append(path)
            switch kind["type"] as? String {
            case "add", "delete": break
            case "update":
                if let destination = kind["move_path"], !(destination is NSNull) {
                    guard let destination = destination as? String else { return .folder("/") }
                    paths.append(destination)
                }
            default: return .folder("/")
            }
        }
        return paths.isEmpty ? .folder("/") : writes(to:paths)
    }

    private static func writes(to paths: [String]) -> RunResources {
        guard paths.allSatisfy({ $0.hasPrefix("/") && !$0.utf8.contains(0) && !$0.split(separator:"/").contains("..") }) else {
            return .folder("/")
        }
        return RunResources(paths:paths.map { WriteScope(folder:$0) })
    }
}

private final class CodexAppServer {
    typealias Message = [String: Any]

    private let writer: JSONLineWriter
    private let replies = DispatchQueue(label: "buro.codex.approvals")
    private let progress: (String?, String?) -> Void
    private let onApproval: (AgentApprovalEvent) -> Void
    private var threadID: String?
    private var turnID: String?
    private var pendingItems: [String: Message] = [:]
    private var buffer = Data()
    private var answer = ""
    private var finalAnswer = ""
    private(set) var model: String?
    private(set) var tokens: TokenUsage?
    /// Тариф скорости, который App Server подтвердил при открытии треда.
    private(set) var speedApplied: Bool?

    init(writer: JSONLineWriter, progress: @escaping (String?, String?) -> Void,
         onApproval: @escaping (AgentApprovalEvent) -> Void) {
        self.writer = writer
        self.progress = progress
        self.onApproval = onApproval
    }

    func run(output: FileHandle, folder: URL, prompt: String, job: Job, access: AgentRunAccess, temporary: String,
             projectToolURL: URL?) throws -> String? {
        let scoped = job.stageFiles.map { WriteIsolation.codexFilesystem($0,temporary:temporary) }
        let policy = scoped == nil ? access.approvals : .never
        try writer.send(["id": 1, "method": "initialize", "params": [
            "clientInfo": ["name": "buro", "version": "1.0"],
            "capabilities": ["experimentalApi": true, "requestAttestation": false, "requiredHumanApproval": true]
        ]])
        while !job.isCancelled {
            let data = output.availableData
            if data.isEmpty { return nil }
            buffer.append(data)
            while let newline = buffer.firstIndex(of: 10) {
                let line = Data(buffer.prefix(upTo: newline))
                buffer.removeSubrange(...newline)
                guard let message = try? JSONSerialization.jsonObject(with: line) as? Message else { continue }
                if let method = message["method"] as? String {
                    if let result = try receive(method, message: message, job: job) { return result }
                } else if let id = message["id"] as? Int {
                    if let error = message["error"] as? Message {
                        let detail = error["message"] as? String ?? L("App Server отклонил запрос Codex.")
                        if let quota = AgentQuotaExceeded.codexError(error,fallback:detail) as? AgentQuotaExceeded { throw quota }
                        if id == 3 && scoped != nil { throw WriteIsolation.Unavailable(detail:detail) }
                        throw BuroError(detail)
                    }
                    let result = message["result"] as? Message ?? [:]
                    switch id {
                    case 1:
                        try writer.send(["method": "initialized"])
                        try writer.send(["id": 2, "method": "config/read", "params": ["cwd": folder.path]])
                    case 2:
                        let config = result["config"] as? Message
                        let servers = config?["mcp_servers"] as? Message ?? [:]
                        var mcp = servers.mapValues { _ in ["enabled": false] as Message }
                        if let projectToolURL {
                            mcp[ProjectToolSession.serverName] = [
                                "enabled":true, "url":projectToolURL.absoluteString, "tool_timeout_sec":145,
                                "default_tools_approval_mode":access.approvals == .automatic ? "writes" : "approve"
                            ]
                        }
                        var overrides: Message = [
                            "mcp_servers": mcp,
                            "sandbox_workspace_write": ["network_access": false, "writable_roots": [] as [String]]
                        ]
                        var params: Message = [
                            "cwd": folder.path, "runtimeWorkspaceRoots": [folder.path], "ephemeral": true,
                            "approvalPolicy": policy.codexPolicy, "approvalsReviewer": policy.codexReviewer,
                            "serviceName": "buro", "sandbox": access.sandbox.rawValue
                        ]
                        if let scoped {
                            params.removeValue(forKey:"sandbox")
                            overrides["default_permissions"] = WriteIsolation.codexProfile
                            overrides["permissions"] = [WriteIsolation.codexProfile:["filesystem":scoped]]
                        } else if access.sandbox != .full {
                            params["developerInstructions"] = """
                            Для работы вне текущих прав сначала используй request_permissions. Запрашивай только нужные абсолютные пути и сеть, если она нужна, затем выполняй команду в песочнице с полученными правами.
                            Для временных файлов этой задачи и кешей используй каталог \(temporary). При необходимости запрашивай запись только в него. Например, для локальной обработки вложения со скачиванием библиотек или модели запроси сеть и запись в этот временный каталог.
                            Запрашивай выполнение вне песочницы только для действий, которые требуют его даже с точными правами.
                            """
                        }
                        params["config"] = overrides
                        params["model"] = job.requestedModel
                        params["serviceTier"] = job.requestedSpeed?.codexServiceTier
                        try writer.send(["id": 3, "method": "thread/start", "params": params])
                    case 3:
                        guard let thread = result["thread"] as? Message, let id = thread["id"] as? String else {
                            throw BuroError(L("App Server не открыл сеанс Codex."))
                        }
                        try verifyAccess(result, access:access, scoped:scoped, policy:policy)
                        threadID = id
                        model = result["model"] as? String
                        // Тариф остаётся неизвестным, если App Server его не назвал: ложного предупреждения не будет.
                        if let requested = job.requestedSpeed?.codexServiceTier, let actual = result["serviceTier"] as? String {
                            speedApplied = actual == requested
                        }
                        progress(L("Сеанс Codex открыт"),model)
                        var input: [Message] = [["type": "text", "text": prompt, "text_elements": [] as [Message]]]
                        input.append(contentsOf: job.images.map { ["type": "localImage", "path": $0.path] })
                        var params: Message = ["threadId": id, "input": input]
                        params["effort"] = job.requestedEffort?.rawValue
                        if let schema = job.responseSchema {
                            params["outputSchema"] = try JSONSerialization.jsonObject(with: Data(schema.utf8))
                        }
                        try writer.send(["id": 4, "method": "turn/start", "params": params])
                    case 4:
                        if let turn = result["turn"] as? Message { turnID = turn["id"] as? String }
                    default: break
                    }
                }
            }
        }
        throw CancellationError()
    }

    private func verifyAccess(_ result: Message, access: AgentRunAccess, scoped: [String:String]?, policy: AgentApprovalPolicy) throws {
        let reviewer = result["approvalsReviewer"] as? String
        guard result["approvalPolicy"] as? String == policy.codexPolicy,
              reviewer == policy.codexReviewer || (policy == .automatic && reviewer == "guardian_subagent"),
              let sandbox = result["sandbox"] as? Message else {
            let detail = L("Codex не применил выбранный режим подтверждений. Проверь ограничения настроек Codex.")
            if scoped != nil { throw WriteIsolation.Unavailable(detail:detail) }
            throw BuroError(detail)
        }
        if let scoped {
            let selected = result["activePermissionProfile"] as? Message
            guard selected?["id"] as? String == WriteIsolation.codexProfile,
                  sandbox["type"] as? String == "workspaceWrite",
                  sandbox["networkAccess"] as? Bool == false,
                  // TMPDIR was set to the same private directory explicitly included in these roots.
                  sandbox["excludeSlashTmp"] as? Bool == true,
                  let roots = sandbox["writableRoots"] as? [String],
                  Set(roots) == Set(scoped.keys.filter { scoped[$0] == "write" }) else {
                throw WriteIsolation.Unavailable(detail:L("Codex не подтвердил точные границы записи до начала работы."))
            }
            return
        }
        let valid: Bool
        switch access.sandbox {
        case .readOnly:
            valid = sandbox["type"] as? String == "readOnly" && sandbox["networkAccess"] as? Bool == false
        case .workspace, .planned:
            valid = sandbox["type"] as? String == "workspaceWrite" && sandbox["networkAccess"] as? Bool == false
                && (sandbox["writableRoots"] as? [String])?.isEmpty == true
        case .full:
            valid = sandbox["type"] as? String == "dangerFullAccess"
        }
        guard valid else {
            throw BuroError(L("Codex не применил выбранный уровень доступа. Проверь ограничения настроек Codex."))
        }
    }

    private func receive(_ method: String, message: Message, job: Job) throws -> String? {
        let params = message["params"] as? Message ?? [:]
        if let id = ApprovalRequestID(message["id"]) {
            if let thread = threadID, params["threadId"] as? String == thread,
               let turn = turnID, params["turnId"] as? String == turn,
               try handleApproval(method, id: id, params: params, job: job) {
                return nil
            }
            try writer.send(["id": id.value, "error": ["code": -32601, "message": "Unsupported server request"]])
            return nil
        }
        guard let thread = threadID, params["threadId"] as? String == thread else { return nil }
        let turn = params["turn"] as? Message
        switch method {
        case "turn/started":
            turnID = turn?["id"] as? String
            progress(AgentActivityStage.analysis,model)
        case "item/started", "item/completed":
            guard params["turnId"] as? String == turnID, let item = params["item"] as? Message,
                  let id = item["id"] as? String else { return nil }
            let type = item["type"] as? String
            if type == "commandExecution" {
                if method == "item/started" { job.commands.begin(id:id,command:item["command"] as? String) }
                else {
                    job.commands.finish(id:id,command:item["command"] as? String,succeeded:(item["exitCode"] as? Int).map { $0 == 0 })
                }
            }
            if method == "item/started" {
                if type == "commandExecution" || type == "fileChange" { pendingItems[id] = item }
                if let type, let status = AgentActivityStage.codex(item:type,actions:item["commandActions"] as? [Message]) {
                    progress(status,model)
                }
            } else {
                pendingItems[id] = nil
                if type == "agentMessage", let text = item["text"] as? String, !text.trim.isEmpty {
                    answer = text
                    if item["phase"] as? String == "final_answer" { finalAnswer = text }
                    if item["phase"] as? String == "commentary" { progress(AgentActivityStage.brief(text),model) }
                } else if type == "reasoning", let summary = (item["summary"] as? [String])?.last, !summary.trim.isEmpty {
                    progress(AgentActivityStage.brief(summary),model)
                } else if type == "commandExecution" || type == "fileChange" {
                    progress(AgentActivityStage.analysis,model)
                }
            }
        case "item/reasoning/summaryTextDelta", "item/agentMessage/delta", "item/commandExecution/outputDelta":
            guard params["turnId"] as? String == turnID else { return nil }
            if method == "item/reasoning/summaryTextDelta" { progress(AgentActivityStage.analysis,model) }
            if method == "item/agentMessage/delta" { progress(AgentActivityStage.answer,model) }
            if method == "item/commandExecution/outputDelta",
               let id = params["itemId"] as? String, let item = pendingItems[id] {
                progress(AgentActivityStage.codex(item:"commandExecution",actions:item["commandActions"] as? [Message]),model)
            }
        case "thread/tokenUsage/updated":
            // Сеанс одноразовый, поэтому итог по ветке и есть расход запуска.
            guard params["turnId"] as? String == turnID else { return nil }
            let usage = params["tokenUsage"] as? Message
            if let total = TokenUsage(codex:usage?["total"] ?? usage) {
                tokens = total
                job.reportCurrentTokens(total)
                progress(nil,model)
            }
        case "serverRequest/resolved":
            if let id = ApprovalRequestID(params["requestId"]) { onApproval(.resolved(id)) }
        case "model/rerouted":
            if params["turnId"] as? String == turnID {
                model = params["toModel"] as? String ?? model
                progress(nil,model)
            }
        case "turn/completed":
            guard let id = turn?["id"] as? String, id == turnID else { return nil }
            if tokens == nil {
                let usage = turn?["tokenUsage"] as? Message
                tokens = TokenUsage(codex:usage?["total"] ?? usage ?? turn?["usage"])
            }
            guard turn?["status"] as? String == "completed" else {
                let error = turn?["error"] as? Message
                throw AgentQuotaExceeded.codexError(error,fallback:L("Сеанс Codex прерван до получения ответа."))
            }
            let result = finalAnswer.isEmpty ? answer : finalAnswer
            guard !result.isEmpty else { throw BuroError(L("Агент вернул пустой ответ.")) }
            return result
        default: break
        }
        return nil
    }

    private func handleApproval(_ method: String, id: ApprovalRequestID, params: Message, job: Job) throws -> Bool {
        let item = (params["itemId"] as? String).flatMap { pendingItems[$0] } ?? [:]
        let cwd = params["cwd"] as? String ?? item["cwd"] as? String
        var details = [cwd.map { L("Папка  ") + $0 }].compactMap { $0 }
        var title: String
        var canApprove = true
        var grant: Message?
        var untilTurnEnd = false
        var writeResources: RunResources = .folder("/")
        switch method {
        case "item/commandExecution/requestApproval":
            if let network = params["networkApprovalContext"] as? Message, let host = network["host"] as? String {
                title = L("Доступ к сети")
                details.append([network["protocol"] as? String, host].compactMap { $0 }.joined(separator: " · "))
                writeResources = CodexApprovalResources.permissionWrites(params["additionalPermissions"])
            } else {
                let stdin = params["kind"] as? String == "writeStdin"
                title = stdin ? L("Ввод в терминал") : L("Выполнение команды")
                let command = params["command"] as? String ?? (stdin ? nil : item["command"] as? String)
                canApprove = command?.isEmpty == false
                if let command { details.append(command) }
            }
            if let extra = params["additionalPermissions"] as? Message { details.append(approvalDetails(extra)) }
            if let decisions = params["availableDecisions"] as? [Any] {
                canApprove = canApprove && decisions.contains { $0 as? String == "accept" }
            }
        case "item/fileChange/requestApproval":
            title = L("Изменение файлов")
            let changes = item["changes"] as? [Message] ?? []
            details.append(contentsOf: changes.compactMap { change in
                guard let path = change["path"] as? String else { return nil }
                let kind = change["kind"] as? Message
                let destination = (kind?["move_path"] as? String).map { " → " + $0 } ?? ""
                return path + destination + "\n" + (change["diff"] as? String ?? "")
            })
            let root = params["grantRoot"] as? String
            if let root { details.append(L("Запрошенная папка для записи  ") + root) }
            canApprove = root != nil || !changes.isEmpty
            untilTurnEnd = root != nil
            writeResources = CodexApprovalResources.patchWrites(changes,root:root)
        case "item/permissions/requestApproval":
            title = L("Дополнительные права")
            grant = params["permissions"] as? Message
            canApprove = grant?.isEmpty == false
            untilTurnEnd = true
            if let grant {
                details.append(approvalDetails(grant))
                writeResources = CodexApprovalResources.permissionWrites(grant)
            }
        default:
            return false
        }

        let reply: (Bool) -> Void = { [writer, replies, weak job] allow in
            replies.async {
                guard job?.isCancelled == false else { return }
                let result: Message
                if method == "item/permissions/requestApproval" {
                    result = ["permissions": allow ? grant ?? [:] : [:], "scope": "turn"]
                } else {
                    result = ["decision": allow ? "accept" : "decline"]
                }
                do { try writer.send(["id": id.value, "result": result]) }
                catch { job?.cancel() }
            }
        }
        guard canApprove else {
            reply(false)
            return true
        }
        onApproval(.requested(AgentApproval(id: id, engine: .codex, title: title, reason: params["reason"] as? String,
                                            details: details.joined(separator: "\n\n"), untilTurnEnd: untilTurnEnd,
                                            writeResources: writeResources, reply: reply)))
        return true
    }
}

/// Итог запуска через App Server: ответ, фактическая модель и расход токенов.
struct CodexSession {
    let answer: String
    let model: String?
    let tokens: TokenUsage?
    let speedApplied: Bool?
}

extension Job {
    func runCodexAppServer(executable: URL, folder: URL, prompt: String, errors: FileHandle, errorURL: URL,
                           temporary: URL, access: AgentRunAccess, projectToolURL: URL?,
                           progress: @escaping (String?, String?) -> Void) throws -> CodexSession {
        let input = Pipe(), output = Pipe(), process = Process()
        let writer = try JSONLineWriter(input.fileHandleForWriting)
        process.executableURL = executable
        process.arguments = ["app-server", "--listen", "stdio://", "--enable", "request_permissions_tool",
                             "--disable", "hooks", "--disable", "apps", "--disable", "plugins"]
        process.currentDirectoryURL = folder
        let canonicalTemporary = WriteScope(folder:(executionScratch ?? temporary).path).root
        var environment = LocalCLI.environment()
        environment["TMPDIR"] = canonicalTemporary + "/"
        process.environment = environment
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        let server = CodexAppServer(writer: writer, progress: progress, onApproval: onApproval)
        try start(process,temporary:temporary)
        defer { writer.close() }
        defer { recordUsage(model:server.model,tokens:server.tokens) }
        if let result = try server.run(output: output.fileHandleForReading, folder:folder, prompt:prompt, job:self, access:access,
                                       temporary:canonicalTemporary,projectToolURL:projectToolURL) {
            return CodexSession(answer:result,model:server.model,tokens:server.tokens,speedApplied:server.speedApplied)
        }
        if isCancelled { throw CancellationError() }
        let message = (try? String(contentsOf: errorURL, encoding: .utf8)) ?? ""
        if let quota = AgentQuotaExceeded.detect(message,engine:.codex) { throw quota }
        throw BuroError(message.trim.isEmpty ? L("App Server завершился до получения ответа.") : String(message.suffix(1200)))
    }
}
