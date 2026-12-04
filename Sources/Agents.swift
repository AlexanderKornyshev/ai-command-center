// Modified for the experimental fork: opt-in native text review and CLI evidence.
import Foundation
import Combine
import Darwin

enum LocalCLI {
    static func path(_ engine: Engine) throws -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let name = engine == .codex ? "codex" : "claude"
        let known = engine == .codex ? ["/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex", "/Applications/Codex.app/Contents/Resources/codex"] : []
        let folders = [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"] + (ProcessInfo.processInfo.environment["PATH"] ?? "").components(separatedBy: ":")
        guard let path = (known + folders.filter { !$0.isEmpty }.map { $0 + "/" + name }).first(where: FileManager.default.isExecutableFile) else { throw BuroError(L("Установи %@ CLI, затем повтори запуск.",engine.rawValue)) }
        return URL(fileURLWithPath: path)
    }
    static func environment() -> [String:String] {
        var env = ProcessInfo.processInfo.environment
        for key in Array(env.keys) where key.hasPrefix("ANTHROPIC_") || key.hasPrefix("OPENAI_") || key.hasPrefix("CLAUDE_CODE_USE_") || key == "CLAUDE_CODE_OAUTH_TOKEN" || key == "CLAUDECODE" { env.removeValue(forKey:key) }
        env["PATH"] = [FileManager.default.homeDirectoryForCurrentUser.path + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", env["PATH"] ?? ""].joined(separator: ":")
        return env
    }
    static func authenticated(_ engine: Engine, binary: URL, cwd: URL) throws {
        let p = Process(), pipe = Pipe()
        p.executableURL = binary
        p.arguments = engine == .codex ? ["login","status"] : ["auth","status","--json"]
        p.currentDirectoryURL = cwd; p.environment = environment()
        p.standardOutput = pipe; p.standardError = pipe; p.standardInput = FileHandle.nullDevice
        try p.run()
        let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        if engine == .codex, p.terminationStatus == 0, String(decoding:bytes,as:UTF8.self).lowercased().contains("chatgpt") { return }
        if engine == .claude, p.terminationStatus == 0, let d = try? JSONSerialization.jsonObject(with:bytes) as? [String:Any],
           d["loggedIn"] as? Bool == true, d["authMethod"] as? String == "claude.ai" { return }
        throw BuroError(engine == .codex ? L("Требуется вход через ChatGPT. Открой Terminal и выполни codex login.") : L("Требуется вход по подписке Claude. Открой Terminal и выполни claude auth login."))
    }
    static func args(_ engine: Engine, writing: Bool, model: String? = nil, effort: ReasoningEffort? = nil,
                     speed: SpeedTier? = nil, images:[URL] = [],
                     access:AgentRunAccess? = nil, projectToolURL:URL? = nil, projectAllowedTools:[String] = []) -> [String] {
        let selection = model.map { ["--model",$0] } ?? []
        let access = access ?? AgentRunAccess(writing:writing)
        if engine == .codex {
            let reasoning = effort.map { ["-c","model_reasoning_effort=\"\($0.rawValue)\""] } ?? []
            // Запуск идёт с `--ignore-user-config`, поэтому тариф скорости передаётся явным ключом.
            let tier = speed.map { ["-c","service_tier=\"\($0.codexServiceTier)\""] } ?? []
            let media = images.flatMap { ["--image",$0.path] }
            let projectMCP = projectToolURL.map { ["-c","mcp_servers.\(ProjectToolSession.serverName).url=\"\($0.absoluteString)\""] } ?? []
            return ["-a","never","exec"] + selection + reasoning + tier + media + projectMCP + ["--ignore-user-config","--ephemeral","--skip-git-repo-check","--sandbox",access.sandbox.rawValue,"--json","-"]
        }
        let reasoning = effort.map { ["--effort",$0.rawValue] } ?? []
        let projectMCP = projectToolURL.map { [ProjectToolSession.serverName:["type":"http","url":$0.absoluteString]] } ?? [:]
        let mcpConfig = approvalDetails(["mcpServers":projectMCP])
        let common = ["-p","--verbose","--output-format","stream-json","--include-partial-messages","--no-session-persistence",
                      "--strict-mcp-config","--mcp-config",mcpConfig,"--setting-sources",""]
        var settings: [String:Any] = [:]
        // Fast mode: без явного opt-in через слой `--settings` headless-запуск остаётся на обычной скорости.
        if speed != nil { settings["fastMode"] = true }
        func configuration(_ settings: [String:Any]) -> [String] {
            selection + reasoning + (settings.isEmpty ? [] : ["--settings",approvalDetails(settings)])
        }
        let tools = "Read,Glob,Grep,Edit,Write,Bash,WebFetch,WebSearch"
        let read = (["Read","Glob","Grep"] + projectAllowedTools).joined(separator:",")
        if access.sandbox == .full {
            return common + ["--permission-mode","bypassPermissions","--tools",tools] + configuration(settings)
        }
        if access.approvals == .automatic {
            let available = writing ? tools : "Read,Glob,Grep,Bash,WebFetch,WebSearch"
            return common + ["--input-format","stream-json","--permission-prompt-tool","stdio",
                             "--permission-mode","auto","--tools",available,"--allowedTools",read] + configuration(settings)
        }
        if access.approvals == .onRequest {
            settings["permissions"] = ["ask": writing ? ["Bash","WebFetch","WebSearch"]
                                                      : ["Edit","Write","Bash","WebFetch","WebSearch"]]
            return common + ["--input-format","stream-json","--permission-prompt-tool","stdio",
                             "--permission-mode",writing ? "acceptEdits" : "default",
                             "--tools",tools,"--allowedTools",read] + configuration(settings)
        }
        let allow = writing ? "Read,Glob,Grep,Edit,Write" : "Read,Glob,Grep"
        return common + ["--permission-mode",writing ? "acceptEdits" : "dontAsk",
                         "--tools",allow,"--allowedTools",([allow] + projectAllowedTools).joined(separator:",")] + configuration(settings)
    }
}
extension TokenUsage {
    private static func count(_ values: [String:Any], _ keys: String...) -> Int {
        for key in keys { if let number = values[key] as? NSNumber { return number.intValue } }
        return 0
    }
    /// Codex: кешированный ввод уже входит в `input_tokens`, итог CLI присылает сам.
    /// Ключи совпадают у `codex exec --json` и App Server, различается только регистр.
    init?(codex value: Any?) {
        guard let values = value as? [String:Any] else { return nil }
        let input = Self.count(values,"input_tokens","inputTokens")
        let cached = Self.count(values,"cached_input_tokens","cachedInputTokens")
        let total = Self.count(values,"total_tokens","totalTokens")
        self.init(input:input,cachedInput:min(cached,input),output:Self.count(values,"output_tokens","outputTokens"),
                  total:total > 0 ? total : nil)
        if isEmpty { return nil }
    }
    /// Claude Code: чтение и запись кеша считаются отдельно от `input_tokens`.
    init?(claude value: Any?) {
        guard let values = value as? [String:Any] else { return nil }
        let cached = Self.count(values,"cache_read_input_tokens","cacheReadInputTokens")
        let written = Self.count(values,"cache_creation_input_tokens","cacheCreationInputTokens")
        let input = Self.count(values,"input_tokens","inputTokens") + cached + written
        self.init(input:input,cachedInput:cached,output:Self.count(values,"output_tokens","outputTokens"))
        if isEmpty { return nil }
    }
}
struct AgentOutput {
    var answer = "", failure = ""
    var model: String?
    var permissionMode: String?
    /// Claude Code печатает состояние ускорения в событии `system/init`.
    var fastMode: Bool?
    var tokens: TokenUsage?
    var tokensByModel: [String:TokenUsage] = [:]
    var sessionID: String?
    var terminalSuccess = false
    var review: NativeReview?
    var quota: AgentQuotaExceeded?
    var commands = AgentCommandProgress()
    mutating func consume(_ bytes: Data, engine: Engine) -> String? {
        guard let d = try? JSONSerialization.jsonObject(with:bytes) as? [String:Any], let type = d["type"] as? String else {
            review?.invalid = true
            return nil
        }
        let subtype = d["subtype"] as? String ?? ""
        if type == "thread.started" { sessionID = d["thread_id"] as? String }
        if type == "system" && subtype == "init" { sessionID = d["session_id"] as? String }
        if type == "turn.completed" || (type == "result" && subtype == "success" && d["is_error"] as? Bool == false) {
            terminalSuccess = true
        }
        if let update = review?.observe(d) {
            return UserDefaults.standard.string(forKey:"appLanguage") == "ru"
                ? update.replacingOccurrences(of:" · completed",with:" · завершено") : update
        }
        if let actual = d["model"] as? String { model = actual }
        if engine == .claude {
            if type == "system", d["subtype"] as? String == "init" {
                permissionMode = d["permissionMode"] as? String
                if let state = d["fast_mode_state"] as? String { fastMode = state == "on" }
            }
            if type == "rate_limit_event", let info = d["rate_limit_info"] as? [String:Any] {
                if info["status"] as? String == "rejected" {
                    quota = AgentQuotaExceeded(detail:L("Исчерпан лимит Claude Code."),
                                               resetsAt:(info["resetsAt"] as? Double).map(Date.init(timeIntervalSince1970:)))
                } else if info["status"] as? String == "allowed" { quota = nil }
            }
            if type == "result" {
                // Итоговое событие Claude Code собирает расход за весь сеанс.
                // `modelUsage` учитывает все модели хода, поэтому он точнее общего `usage`.
                tokensByModel = (d["modelUsage"] as? [String:Any])?.compactMapValues { TokenUsage(claude:$0) } ?? [:]
                if !tokensByModel.isEmpty { tokens = TokenUsage.sum(Array(tokensByModel.values)) }
                else if let usage = TokenUsage(claude:d["usage"]) { tokens = usage }
                let text = d["result"] as? String ?? ""
                if d["is_error"] as? Bool == true || text.contains(" · resets ") {
                    quota = AgentQuotaExceeded.detect(text,engine:.claude,resetsAt:quota?.resetsAt) ?? quota
                }
                if d["is_error"] as? Bool == true { failure = text.isEmpty ? L("Claude Code завершил работу с ошибкой.") : text }
                else if let object = d["structured_output"] as? [String:Any],
                        let json = try? JSONSerialization.data(withJSONObject:object) { answer = String(decoding:json,as:UTF8.self) }
                else { answer = text }
            }
            if type == "stream_event", let event = d["event"] as? [String:Any],
               d["parent_tool_use_id"] == nil || d["parent_tool_use_id"] is NSNull {
                if event["type"] as? String == "message_start" {
                    if let actual = (event["message"] as? [String:Any])?["model"] as? String { model = actual }
                    return AgentActivityStage.analysis
                }
                if let block = event["content_block"] as? [String:Any], let name = block["name"] as? String {
                    return AgentActivityStage.claude(tool:name)
                }
                let part = (event["content_block"] as? [String:Any])?["type"] as? String
                let delta = (event["delta"] as? [String:Any])?["type"] as? String
                if part == "thinking" || delta == "thinking_delta" { return AgentActivityStage.analysis }
                if part == "text" || delta == "text_delta" { return AgentActivityStage.answer }
            }
            if type == "assistant", let message = d["message"] as? [String:Any], let parts = message["content"] as? [[String:Any]] {
                if (d["parent_tool_use_id"] == nil || d["parent_tool_use_id"] is NSNull),
                   let actual = message["model"] as? String, actual != "<synthetic>" { model = actual }
                for part in parts where part["type"] as? String == "tool_use" && part["name"] as? String == "Bash" {
                    commands.begin(id:part["id"] as? String,command:(part["input"] as? [String:Any])?["command"] as? String)
                }
                if let tool = parts.last(where: { $0["type"] as? String == "tool_use" }), let name = tool["name"] as? String {
                    return AgentActivityStage.claude(tool:name,input:tool["input"] as? [String:Any])
                }
                if parts.contains(where:{ $0["type"] as? String == "text" }) { return AgentActivityStage.answer }
                if parts.contains(where:{ $0["type"] as? String == "thinking" }) { return AgentActivityStage.analysis }
            }
            if type == "user", let message = d["message"] as? [String:Any], let parts = message["content"] as? [[String:Any]] {
                for part in parts where part["type"] as? String == "tool_result" {
                    commands.finish(id:part["tool_use_id"] as? String,succeeded:(part["is_error"] as? Bool) != true)
                }
                if parts.contains(where:{ $0["type"] as? String == "tool_result" }) { return AgentActivityStage.analysis }
            }
            return type == "system" && d["subtype"] as? String == "init" ? L("Сеанс Claude Code открыт") : nil
        }
        let item = d["item"] as? [String:Any]
        if let actual = item?["model"] as? String { model = actual }
        if type == "item.completed", item?["type"] as? String == "agent_message", let text = item?["text"] as? String { answer = text }
        // `codex exec --json` присылает расход при завершении хода.
        if type == "turn.completed", let usage = TokenUsage(codex:d["usage"]) { tokens = usage }
        if type == "turn.failed" {
            let error = d["error"] as? [String:Any]
            failure = error?["message"] as? String ?? L("Codex завершил работу с ошибкой.")
            quota = AgentQuotaExceeded.codexError(error,fallback:failure) as? AgentQuotaExceeded ?? quota
        }
        if type == "error", let message = d["message"] as? String {
            quota = AgentQuotaExceeded.detect(message,engine:.codex,metadata:d["code"]) ?? quota
        }
        if item?["type"] as? String == "command_execution" {
            let id = item?["id"] as? String
            let command = item?["command"] as? String
            if type == "item.started" { commands.begin(id:id,command:command) }
            if type == "item.completed" { commands.finish(id:id,command:command,succeeded:(item?["exit_code"] as? Int).map { $0 == 0 }) }
        }
        if type == "item.started" || type == "item.completed" || type == "item.updated", let kind = item?["type"] as? String {
            if type == "item.completed", kind == "reasoning", let summary = item?["text"] as? String, !summary.trim.isEmpty {
                // В JSONL поле reasoning.text содержит публикуемую Codex сводку.
                return AgentActivityStage.brief(summary)
            }
            if type == "item.completed", kind == "command_execution" { return AgentActivityStage.analysis }
            return AgentActivityStage.codex(item:kind,actions:item?["command_actions"] as? [[String:Any]])
        }
        if type == "turn.started" { return AgentActivityStage.analysis }
        return type == "thread.started" ? L("Сеанс Codex открыт") : nil
    }
}
final class Job {
    var reviewCommand = ""
    let attachments: URL?
    let responseSchema: String?
    let additionalDirectories: [URL]
    let images: [URL]
    let requestedModel: String?
    let requestedEffort: ReasoningEffort?
    let requestedSpeed: SpeedTier?
    let access: AgentRunAccess?
    let stageFiles: StageFiles?
    let processDirectory: URL?
    let executionScratch: URL?
    let projectTools: ProjectToolContext?
    let onApproval: (AgentApprovalEvent) -> Void
    private(set) var reportedModel: String?
    /// Пусто, пока CLI не сообщил о тарифе: `false` означает, что ускорение не включилось.
    private(set) var appliedSpeed: Bool?
    /// Расход токенов этого запуска: CLI сообщает его в завершающем событии.
    private(set) var reportedTokens: TokenUsage?
    private(set) var reportedTokensByModel: [String:TokenUsage] = [:]
    /// Замер запуска. Вызывается из `run`, в тестах заменяет отчёт CLI.
    func reportUsage(_ usage: TokenUsage?) { reportedTokens = usage }
    init(attachments: URL? = nil, additionalDirectories: [URL] = [], images:[URL] = [], model: String? = nil,
         effort: ReasoningEffort? = nil, speed: SpeedTier? = nil, responseSchema:String? = nil, access:AgentRunAccess? = nil,
         stageFiles: StageFiles? = nil, processDirectory: URL? = nil, executionScratch: URL? = nil,
         projectTools: ProjectToolContext? = nil,
         onApproval: @escaping (AgentApprovalEvent) -> Void = { event in
             if case .requested(let request) = event { request.reply(false) }
         }) {
        self.responseSchema = responseSchema
        self.attachments = attachments
        self.additionalDirectories = additionalDirectories
        self.images = images
        requestedModel = model
        requestedEffort = effort
        requestedSpeed = speed
        self.access = access
        self.stageFiles = stageFiles
        self.processDirectory = processDirectory
        self.executionScratch = executionScratch
        self.projectTools = projectTools
        self.onApproval = onApproval
    }
    var commands = AgentCommandProgress()
    func recordUsage(model: String?, tokens: TokenUsage?) {
        reportedModel = model
        reportedTokens = tokens
    }
    private let lock = NSLock()
    private var liveModel: String?
    private var liveTokens: TokenUsage?
    var currentModel: String? {
        lock.lock(); defer { lock.unlock() }
        return liveModel ?? requestedModel
    }
    var currentTokens: TokenUsage? {
        lock.lock(); defer { lock.unlock() }
        return liveTokens
    }
    func reportCurrentTokens(_ usage: TokenUsage) {
        lock.lock(); defer { lock.unlock() }
        liveTokens = usage
    }
    private var process: Process?
    private var lease: RunProcess?
    private var cancelled = false
    private var remoteAction = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
    var startedRemoteAction: Bool { lock.lock(); defer { lock.unlock() }; return remoteAction }
    func markRemoteAction() { lock.lock(); remoteAction = true; lock.unlock() }
    func start(_ p: Process, temporary: URL) throws {
        lock.lock(); defer { lock.unlock() }
        if cancelled { throw CancellationError() }
        let lease = try processDirectory.map { try RunProcess(directory:$0,temporary:temporary) }
        lease?.wrap(p)
        try p.run()
        process = p
        self.lease = lease
        try lease?.authorize(p)
    }
    func cancel() {
        lock.lock(); cancelled = true; let p = process; let grouped = lease != nil; lock.unlock()
        if let p, p.isRunning {
            if grouped { kill(-p.processIdentifier,SIGINT) }
            else { p.interrupt() }
            DispatchQueue.global().asyncAfter(deadline:.now()+2) {
                if p.isRunning {
                    if grouped { kill(-p.processIdentifier,SIGKILL) }
                    kill(p.processIdentifier,SIGKILL)
                }
            }
        }
    }
    private func finishProcess() {
        lock.lock(); let p = process; let lease = lease; lock.unlock()
        guard let p else { return }
        let pid = p.processIdentifier
        if lease != nil && RunProcess.groupExists(pid) { kill(-pid,SIGKILL) }
        if p.isRunning { kill(pid,SIGKILL) }
        p.waitUntilExit()
        if let lease {
            while RunProcess.groupExists(pid) { Thread.sleep(forTimeInterval:0.025) }
            lease.removeIfStopped(pid:pid)
        }
        lock.lock(); process = nil; self.lease = nil; lock.unlock()
    }
    func run(engine: Engine, cwd: String, prompt: String, writing: Bool, progress: @escaping (String)->Void) throws -> String {
        var lastUpdate: (detail: String, model: String?, date: Date)?
        func report(_ detail: String?, model: String?) {
            if let model {
                lock.lock()
                liveModel = model
                lock.unlock()
            }
            let detail = detail ?? lastUpdate?.detail ?? AgentActivityStage.analysis
            let model = currentModel
            let date = Date()
            if let previous = lastUpdate, previous.model == model, previous.detail == detail,
               date.timeIntervalSince(previous.date) < 2 { return }
            lastUpdate = (detail,model,date)
            progress(detail)
        }
        let folder = URL(fileURLWithPath: cwd)
        let exe = try LocalCLI.path(engine)
        try LocalCLI.authenticated(engine,binary:exe,cwd:folder)
        let fm = FileManager.default
        let access = access ?? AgentRunAccess(writing:writing)
        let interactiveClaude = engine == .claude && access.approvals != .never && access.sandbox != .full
        let readOnlyClaudeShell = interactiveClaude && access.sandbox == .readOnly
        let scratch = engine == .claude && (stageFiles != nil || readOnlyClaudeShell)
            ? URL(fileURLWithPath:"/private/tmp",isDirectory:true) : ScratchDirectory.root
        let tmp = scratch.appendingPathComponent("Buro-"+UUID().uuidString)
        try fm.createDirectory(at:tmp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:tmp) }
        defer { finishProcess() }
        let inputURL = tmp.appendingPathComponent("input"), errorURL = tmp.appendingPathComponent("errors")
        try Data().write(to:errorURL)
        let errors = try FileHandle(forWritingTo:errorURL)
        defer { try? errors.close() }
        let toolSession = projectTools.map { ProjectToolSession(context:$0,policy:access.approvals,engine:engine,job:self) }
        defer { toolSession?.stop() }
        let projectToolURL = try toolSession?.start()
        if engine == .codex, access.approvals != .never {
            let session = try runCodexAppServer(executable:exe,folder:folder,prompt:prompt,
                                                errors:errors,errorURL:errorURL,temporary:tmp,access:access,
                                                projectToolURL:projectToolURL,progress:report)
            reportedModel = session.model
            reportedTokens = session.tokens
            appliedSpeed = session.speedApplied
            return session.answer
        }
        let automaticClaude = interactiveClaude && access.approvals == .automatic
        let inputPipe = interactiveClaude ? Pipe() : nil
        let approvalChannel = try inputPipe.map {
            try ClaudeApprovalChannel(input:$0.fileHandleForWriting,job:self,
                                      isolatedShell:readOnlyClaudeShell || stageFiles != nil)
        }
        try Data(prompt.utf8).write(to:inputURL)
        let input = try FileHandle(forReadingFrom:inputURL)
        defer { try? input.close(); approvalChannel?.close() }
        let p = Process(), pipe = Pipe()
        p.executableURL = exe; p.currentDirectoryURL = folder
        var arguments = LocalCLI.args(engine,writing:writing,model:requestedModel,effort:requestedEffort,speed:requestedSpeed,
                                     images:images,access:access,
                                     projectToolURL:projectToolURL,projectAllowedTools:toolSession?.claudeAllowedTools ?? [])
        var environment = LocalCLI.environment()
        if let executionScratch { environment["TMPDIR"] = executionScratch.path + "/" }
        if readOnlyClaudeShell {
            environment.merge(try WriteIsolation.claudeReadOnlyShell(at:tmp)) { _, scoped in scoped }
        }
        if let stageFiles {
            let temporary = WriteScope(folder:(executionScratch ?? tmp).path).root
            environment["TMPDIR"] = temporary + "/"
            if engine == .codex, let option = arguments.firstIndex(of:"--sandbox") {
                arguments.removeSubrange(option...option+1)
                arguments.insert(contentsOf:WriteIsolation.codexArguments(WriteIsolation.codexFilesystem(stageFiles,temporary:temporary)),at:0)
                arguments.insert(contentsOf:["--disable","hooks","--disable","apps","--disable","plugins"],at:0)
            } else if engine == .claude {
                p.executableURL = URL(fileURLWithPath:"/bin/sh")
                arguments.insert(contentsOf:WriteIsolation.claudeArguments(stageFiles,temporary:temporary,executable:exe.path,
                                                                            scratchOnlyCheck:executionScratch != nil),at:0)
                environment["CLAUDE_CODE_TMPDIR"] = temporary
                environment["CLAUDE_CODE_SKIP_PROMPT_HISTORY"] = "1"
                environment["DISABLE_AUTOUPDATER"] = "1"
            }
        }
        let russian = UserDefaults.standard.string(forKey:"appLanguage") == "ru"
        let roles: Set<String>
        do {
            roles = engine == .claude && ProcessInfo.processInfo.environment["ACC_NATIVE_REVIEW"] == "1"
                ? try NativeReview.requested(reviewCommand) : []
        } catch {
            if russian { throw BuroError("Укажите список ролей один раз в формате [roles:имя,имя].") }
            throw error
        }
        if !roles.isEmpty {
            guard !writing && access.sandbox == .readOnly && access.approvals == .never,
                  projectTools == nil && stageFiles == nil && responseSchema == nil else {
                throw BuroError(russian ? "Для запуска ролей выберите «Только чтение» и «Запретить запросы». Отключите инструменты проекта и схему ответа." : "Native review requires read-only, never approve, and no project tools or schema")
            }
            guard let profiles = Bundle.main.url(forResource:russian ? "ReviewAgentsRU" : "ReviewAgents",withExtension:"json"),
                  let tools = arguments.firstIndex(of:"--tools"),
                  let allowed = arguments.firstIndex(of:"--allowedTools") else {
                throw BuroError(russian ? "Настройки ролей недоступны." : "Native review configuration missing")
            }
            arguments[tools+1] = "Agent"
            arguments[allowed+1] = "Agent"
            let catalog = try JSONSerialization.jsonObject(with:Data(contentsOf:profiles)) as? [String:Any] ?? [:]
            guard roles.isSubset(of:Set(catalog.keys)) else { throw BuroError(russian ? "Неизвестная роль." : "Unknown review role") }
            arguments += ["--agents", approvalDetails(catalog.filter { roles.contains($0.key) }),
                          "--append-system-prompt",
                          (russian ? "Отвечай по-русски. " : "") + "Invoke each of these Agent roles exactly once in the foreground: " +
                          roles.sorted().joined(separator:", ") +
                          ". Pass the relevant text, wait for all results, then answer. Do not use background tasks."]
        }
        if let responseSchema {
            if engine == .codex {
                let file = tmp.appendingPathComponent("schema.json")
                try Data(responseSchema.utf8).write(to:file)
                // Keep the stdin prompt marker as the final argument.
                arguments.insert(contentsOf:["--output-schema",file.path],at:arguments.count-1)
            } else {
                arguments.append(contentsOf:["--json-schema",responseSchema])
            }
        }
        if engine == .claude && !interactiveClaude && stageFiles == nil {
            for url in [attachments].compactMap({ $0 }) + additionalDirectories { arguments.append(contentsOf:["--add-dir",url.path]) }
        }
        p.arguments = arguments
        p.environment = environment; p.standardInput = inputPipe as Any? ?? input; p.standardOutput = pipe; p.standardError = errors
        try start(p,temporary:tmp)
        if let approvalChannel {
            do { try approvalChannel.send(prompt) }
            catch { cancel(); throw error }
        }
        var buffer = Data(), parsed = AgentOutput()
        if !roles.isEmpty { parsed.review = NativeReview() }
        defer {
            commands = parsed.commands
            recordUsage(model:parsed.model,tokens:parsed.tokens)
            reportedTokensByModel = parsed.tokensByModel
            if requestedSpeed != nil, engine == .claude { appliedSpeed = parsed.fastMode }
        }
        #if ACC_LIVE
        defer {
            print("SESSION",engine,parsed.sessionID ?? "-",parsed.terminalSuccess,Date().timeIntervalSince1970)
        }
        #endif
        readOutput: while true {
            let next = pipe.fileHandleForReading.availableData
            if next.isEmpty { break }
            buffer.append(next)
            while let idx = buffer.firstIndex(of:10) {
                let line = Data(buffer[..<idx])
                buffer.removeSubrange(...idx)
                #if ACC_LIVE
                if let event = try? JSONSerialization.jsonObject(with:line) as? [String:Any],
                   let kind = event["subtype"] as? String ?? event["type"] as? String,
                   ["task_started","task_notification","thread.started","init"].contains(kind) {
                    print("EVENT",engine,kind,event["session_id"] ?? event["thread_id"] ?? "-",
                          event["task_id"] ?? "-",event["subagent_type"] ?? event["status"] ?? "-",Date().timeIntervalSince1970)
                }
                #endif
                let isResult = approvalChannel?.consume(line) ?? false
                let previousModel = parsed.model
                let update = parsed.consume(line,engine:engine)
                if update != nil || parsed.model != previousModel { report(update,model:parsed.model) }
                if automaticClaude, let mode = parsed.permissionMode, mode != "auto" {
                    cancel()
                    throw BuroError(L("Claude Code не включил «Подтверждать за меня». Проверь доступность Auto для выбранной модели и аккаунта."))
                }
                if isResult {
                    approvalChannel?.close()
                    break readOutput
                }
            }
        }
        if !buffer.isEmpty { _ = parsed.consume(buffer,engine:engine) }
        p.waitUntilExit()
        if isCancelled { throw CancellationError() }
        if automaticClaude, p.terminationStatus == 0, parsed.failure.isEmpty, parsed.permissionMode != "auto" {
            throw BuroError(L("Claude Code не подтвердил запуск в автоматическом режиме."))
        }
        let stderr = (try? String(contentsOf:errorURL,encoding:.utf8)) ?? ""
        if let quota = parsed.quota { throw quota }
        guard p.terminationStatus == 0, parsed.failure.isEmpty, !parsed.answer.isEmpty else {
            let why = parsed.failure.isEmpty ? String(stderr.suffix(1200)) : parsed.failure
            if engine == .claude && (why.localizedCaseInsensitiveContains("oauth") || why.localizedCaseInsensitiveContains("authenticate")) {
                throw BuroError(L("Claude Code запросил повторный вход. Нажми «Войти в Claude Code» в меню доски или карточке и повтори поручение."))
            }
            if let quota = AgentQuotaExceeded.detect(why,engine:engine) { throw quota }
            throw BuroError(why.isEmpty ? L("%@ завершился без результата (код %d).",engine.rawValue,p.terminationStatus) : why)
        }
        if let review = parsed.review {
            let receipt: String
            do {
                let raw = try review.receipt(roles)
                receipt = russian ? raw.replacingOccurrences(of:" · completed",with:" · завершено") : raw
            } catch {
                if russian { throw BuroError("Не удалось подтвердить выполнение всех ролей. Проверьте список и события CLI.") }
                throw error
            }
            #if ACC_LIVE
            for (id,summary) in review.results {
                print("CHILD",id,Data(summary.utf8).base64EncodedString())
            }
            #endif
            return parsed.answer + "\n\n" + receipt
        }
        return parsed.answer
    }
}
