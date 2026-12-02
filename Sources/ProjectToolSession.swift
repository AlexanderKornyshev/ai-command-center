import Foundation
import Network

final class ProjectToolSession {
    static let serverName = "buro_project"

    private enum Tool: String, CaseIterable {
        case browser_open, browser_snapshot, browser_click, browser_fill, ssh_run, ftp_list, ftp_read, ftp_upload

        var changesState: Bool {
            switch self {
            case .browser_click, .browser_fill, .ssh_run, .ftp_upload: return true
            default: return false
            }
        }

        func isConfigured(_ settings: ProjectConnections) -> Bool {
            switch self {
            case .browser_open, .browser_snapshot, .browser_click, .browser_fill: return settings.browser != nil
            case .ssh_run: return settings.ssh != nil
            case .ftp_list, .ftp_read, .ftp_upload: return settings.ftp != nil
            }
        }

        var schema: [String:Any] {
            func definition(_ description: String, _ properties: [String:String] = [:], _ required: [String] = []) -> [String:Any] {
                ["name":rawValue,"description":description,
                 "inputSchema":["type":"object","properties":properties.mapValues { ["type":"string","description":$0] },
                                "required":required,"additionalProperties":false],
                 "annotations":["readOnlyHint":!changesState,"destructiveHint":changesState,"openWorldHint":true]]
            }
            switch self {
            case .browser_open: return definition("Open a page on the configured project website and inspect it.",["url":"An absolute URL on the project origin or a relative URL. Omit to open the project start page."])
            case .browser_snapshot: return definition("Read the current page and refresh the references of its visible controls.")
            case .browser_click: return definition("Click a visible button, link or control in the project browser and inspect the resulting page.",["ref":"Reference from the latest browser snapshot."],["ref"])
            case .browser_fill: return definition("Fill a visible input or choose a select option in the project browser.",["ref":"Reference from the latest browser snapshot.","text":"Text to enter or name of a select option."],["ref","text"])
            case .ssh_run: return definition("Run a non-interactive remote command on the configured project SSH host and return its exit status and output.",["command":"Command to run on the remote host."],["command"])
            case .ftp_list: return definition("List names under the configured FTP or FTPS root.",["path":"Relative directory. Omit for the configured root."])
            case .ftp_read: return definition("Read a file of up to 256 KiB from the configured FTP or FTPS root.",["path":"Relative file path.","encoding":"utf8 (default) or base64."],["path"])
            case .ftp_upload: return definition("Upload or replace a file of up to 256 KiB under the configured FTP or FTPS root.",["path":"Relative file path.","content":"File contents.","encoding":"utf8 (default) or base64."],["path","content"])
            }
        }
    }

    private let context: ProjectToolContext
    private let policy: AgentApprovalPolicy
    private let engine: Engine
    private weak var job: Job?
    private let token = UUID().uuidString + UUID().uuidString
    private let tools: [Tool]
    private var server: MobileServer?
    private let lock = NSLock()
    private var stopped = false

    @MainActor private var browser: ProjectBrowser?
    @MainActor private var busy: Task<Void,Never>?
    @MainActor private var approval: (ApprovalRequestID, (Bool) -> Void)?

    init(context: ProjectToolContext, policy: AgentApprovalPolicy, engine: Engine, job: Job) {
        self.context = context
        self.policy = policy
        self.engine = engine
        self.job = job
        tools = Tool.allCases.filter { $0.isConfigured(context.connections) && (policy != .never || !$0.changesState) }
    }

    private var active: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !stopped && job?.isCancelled == false
    }

    func start() throws -> URL? {
        guard !tools.isEmpty else { return nil }
        let ready = DispatchSemaphore(value:0)
        let service = try MobileServer(port:0,host:"127.0.0.1",responseTimeout:150) { [weak self] request, respond in
            guard let self else { respond(.fault(404,"Unknown tool session")); return }
            self.handle(request,respond:respond)
        } onState: { state in
            switch state {
            case .ready, .failed, .cancelled: ready.signal()
            default: break
            }
        }
        server = service
        service.start()
        guard ready.wait(timeout:.now()+6) == .success, let port = service.port, port != 0,
              let url = URL(string:"http://127.0.0.1:\(port)/mcp/\(token)"), active else {
            throw BuroError(L("Не удалось открыть локальный канал инструментов проекта."))
        }
        return url
    }

    func stop() {
        lock.lock()
        stopped = true
        lock.unlock()
        server?.cancel()
        DispatchQueue.main.async { [self] in
            busy?.cancel()
            if let (id, reply) = approval {
                reply(false)
                job?.onApproval(.resolved(id))
            }
        }
    }

    var claudeAllowedTools: [String] {
        tools.filter { policy != .automatic || !$0.changesState }
            .map { "mcp__\(Self.serverName)__\($0.rawValue)" }
    }

    private func handle(_ request: MobileRequest, respond: @escaping (MobileResponse) -> Void) {
        guard request.headers["origin"] == nil else { respond(.fault(403,"Invalid Origin")); return }
        guard active, request.headers["host"] == server?.port.map({ "127.0.0.1:\($0)" }),
              request.query.isEmpty, MobilePairing.matches(request.path,"/mcp/" + token) else {
            respond(.fault(404,"Unknown tool session"))
            return
        }
        guard request.method == "POST" else { respond(.fault(405,"Use POST")); return }
        guard request.headers["content-type"]?.lowercased().hasPrefix("application/json") == true,
              let method = request.json["method"] as? String else { respond(.fault(400,"Invalid MCP request")); return }
        let message = request.json
        guard let id = message["id"] else { respond(MobileResponse(status:202)); return }
        let params = message["params"] as? [String:Any] ?? [:]
        func result(_ value: [String:Any]) { respond(.json(["jsonrpc":"2.0","id":id,"result":value])) }
        switch method {
        case "initialize":
            let requested = params["protocolVersion"] as? String ?? ""
            let versions = ["2025-03-26","2025-06-18","2025-11-25","2026-07-28"]
            result(["protocolVersion":versions.contains(requested) ? requested : "2025-11-25",
                    "capabilities":["tools":[:]],"serverInfo":["name":Self.serverName,"version":"1.0.0"]])
        case "ping":
            result([:])
        case "tools/list":
            result(["tools":tools.map(\.schema)])
        case "tools/call":
            guard let name = params["name"] as? String, let tool = Tool(rawValue:name), tools.contains(tool) else {
                result(Self.text("Tool unavailable for this project and approval policy.",error:true))
                return
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, active else { result(Self.text("Session ended.",error:true)); return }
                guard busy == nil else { result(Self.text("Wait for the other project tool call to finish.",error:true)); return }
                let arguments = params["arguments"] as? [String:Any] ?? [:]
                busy = Task {
                    defer { self.busy = nil }
                    do { result(Self.text(try await self.call(tool,arguments:arguments))) }
                    catch { result(Self.text(error.localizedDescription,error:true)) }
                }
            }
        default:
            respond(.json(["jsonrpc":"2.0","id":id,"error":["code":-32601,"message":"Unsupported MCP method"]]))
        }
    }

    private static func text(_ text: String, error: Bool = false) -> [String:Any] {
        ["content":[["type":"text","text":text]],"isError":error]
    }

    @MainActor private func requireApproval(_ title: String, details: String) async throws {
        if policy == .onRequest {
            let id = ApprovalRequestID.string("project-tool-" + UUID().uuidString)
            let accepted = await withCheckedContinuation { continuation in
                let reply: (Bool) -> Void = { [weak self] allowed in
                    guard let self, self.approval?.0 == id else { return }
                    self.approval = nil
                    continuation.resume(returning:allowed)
                }
                approval = (id,reply)
                job?.onApproval(.requested(AgentApproval(id:id,engine:engine,title:title,reason:context.name,
                                                         details:details,writeResources:RunResources(),reply:reply)))
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for:.seconds(90))
                    guard let self, approval?.0 == id else { return }
                    reply(false)
                    job?.onApproval(.resolved(id))
                }
            }
            guard accepted else { throw BuroError("The action was not approved.") }
        }
        try Task.checkCancellation()
        guard active, let job else { throw CancellationError() }
        job.markRemoteAction()
    }

    @MainActor private func call(_ tool: Tool, arguments: [String:Any]) async throws -> String {
        guard active else { throw CancellationError() }
        func parameter(_ name: String) -> String { arguments[name] as? String ?? "" }
        func required(_ name: String) throws -> String {
            guard let value = arguments[name] as? String else { throw BuroError("Missing parameter: " + name) }
            return value
        }

        switch tool {
        case .browser_open, .browser_snapshot, .browser_click, .browser_fill:
            guard let url = context.connections.browser else { throw BuroError("The project browser is not configured.") }
            let view = browser ?? ProjectBrowser(project:context.id,url:url)
            browser = view
            switch tool {
            case .browser_open: return try await view.open(parameter("url"))
            case .browser_snapshot: return try await view.snapshot()
            default:
                let ref = try required("ref")
                let target = try view.target(ref)
                let text = tool == .browser_fill ? try required("text") : nil
                let details = text.map { target + "\n" + String($0.prefix(500)) } ?? target
                try await requireApproval(L("Действие в браузере"),details:details)
                return try await view.interact(ref,text:text)
            }
        case .ssh_run:
            guard let host = context.connections.ssh else { throw BuroError("SSH is not configured for this project.") }
            let command = try required("command")
            try await requireApproval(L("Команда SSH"),details:host + "\n" + command)
            return try await ProjectRemoteTools.ssh(host:host,command:command)
        case .ftp_list, .ftp_read, .ftp_upload:
            guard let config = context.connections.ftp else { throw BuroError("FTP is not configured for this project.") }
            let path = tool == .ftp_list ? parameter("path") : try required("path")
            guard let url = config.url(path:path,directory:tool == .ftp_list) else { throw BuroError("Invalid FTP path.") }
            let base64 = parameter("encoding") == "base64"
            let password = try config.password(project:context.id)
            if tool == .ftp_upload {
                let content = try required("content")
                guard let data = base64 ? Data(base64Encoded:content) : Data(content.utf8),
                      data.count <= ProjectRemoteTools.transferLimit else { throw BuroError("Provide valid file data up to 256 KiB.") }
                try await requireApproval(L("Загрузка файла по FTP"),details:url.absoluteString + " · " + L("%d байт",data.count))
                return try await ProjectRemoteTools.ftp(config,password:password,operation:"upload",path:path,upload:data)
            }
            return try await ProjectRemoteTools.ftp(config,password:password,operation:tool == .ftp_list ? "list" : "read",
                                                    path:path,base64:base64)
        }
    }
}
