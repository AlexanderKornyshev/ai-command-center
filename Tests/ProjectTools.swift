import AppKit
import Foundation

@main struct ProjectToolsTests {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let environment = ProcessInfo.processInfo.environment
        let server = try MobileServer(port:0,host:"127.0.0.1") { request, respond in
            let html: String
            switch request.path {
            case "/signin":
                html = "<title>Buro fixture sign-in</title><p>Buro fixture sign-in</p><script>document.cookie='fixture_session=ok;path=/;max-age=300'</script>"
            case "/panel":
                let status = request.headers["cookie"]?.contains("fixture_session=ok") == true ? "authenticated fixture" : "login required"
                html = """
                <title>Panel</title><p id="status">\(status)</p>
                <button onclick="fetch('/check',{method:'POST'}).then(r=>r.text()).then(s=>document.querySelector('#status').textContent=s)">Check access</button>
                """
            case "/check": html = "reference check queued"
            default: html = "<title>Engine</title><p>BURO_LIVE_TOOL_OK</p>"
            }
            respond(MobileResponse(type:"text/html; charset=utf-8",body:Data(html.utf8)))
        } onState: { _ in }
        server.start()
        defer { server.cancel() }
        for _ in 0..<100 where server.port == nil || server.port == 0 { try await Task.sleep(for:.milliseconds(20)) }
        guard let port = server.port, port != 0, let fixture = URL(string:"http://127.0.0.1:\(port)/") else {
            throw BuroError("Browser fixture did not start")
        }
        var project = Project(name:"Tool fixture",folder:"/private/tmp")
        project.connections = ProjectConnections(browser:fixture,ssh:"fixture",ftp:nil)
        let context = ProjectToolContext(project)!
        var board = Board()
        board.projects = [project,Project(name:"Other",folder:"/private/tmp")]
        let restored = try JSONDecoder().decode(Board.self,from:JSONEncoder().encode(board))
        precondition(restored.projects.first?.connections == project.connections)
        precondition(restored.projects.last?.connections == nil)

        let denyJob = Job()
        let readOnly = ProjectToolSession(context:context,policy:.never,engine:.codex,job:denyJob)
        defer { readOnly.stop() }
        let readURL = try await Task.detached { try readOnly.start()! }.value
        let reads = try await rpc(readURL,"tools/list")["tools"] as? [[String:Any]]
        precondition(Set(reads?.compactMap { $0["name"] as? String } ?? []) == ["browser_open","browser_snapshot"])
        let foreign = try await rpc(readURL,"tools/list",origin:"https://other.invalid",expectedStatus:403)
        precondition(foreign["error"] != nil)

        let login = ProjectBrowser(project:project.id,url:fixture,interactive:true)
        let signedIn = try await login.open("/signin")
        precondition(signedIn.contains("Buro fixture sign-in"))
        let isolated = ProjectBrowser(project:UUID(),url:fixture)
        let separatePage = try await isolated.open("/panel")
        precondition(separatePage.contains("login required"))

        let job = Job { event in
            if case .requested(let request) = event {
                DispatchQueue.main.async { request.reply(true) }
            }
        }
        let tool = ProjectToolSession(context:context,policy:.onRequest,engine:.claude,job:job)
        defer { tool.stop() }
        let url = try await Task.detached { try tool.start()! }.value
        let page = try await rpc(url,"tools/call",params:["name":"browser_open","arguments":["url":"/panel"]])
        let content = try toolText(page)
        precondition(content.contains("authenticated fixture"))
        let snapshot = try JSONSerialization.jsonObject(with:Data(content.utf8)) as! [String:Any]
        let controls = snapshot["elements"] as! [[String:Any]]
        let control = controls.first { $0["label"] as? String == "Check access" }!
        let clicked = try await rpc(url,"tools/call",params:["name":"browser_click","arguments":["ref":control["ref"]!]])
        let outcome = try toolText(clicked)
        precondition(outcome.contains("reference check queued"))
        precondition(job.startedRemoteAction)
        let outside = try await rpc(url,"tools/call",params:["name":"browser_open","arguments":["url":"https://other.invalid/"]])
        precondition(outside["isError"] as? Bool == true)
        print("PASS project persistence, authorization, separate browser sessions, shared login and browser click")

        if let source = environment["BURO_TOOL_FTP"] {
            let config = FTPConnection(address:source,user:"fixture",requireTLS:false)!
            precondition(config.url(path:"../secret",directory:false) == nil)
            precondition(config.url(path:"/secret",directory:false) == nil)
            let listing = try await ProjectRemoteTools.ftp(config,password:"fixture-test",operation:"list",path:"")
            precondition(listing.contains("marker.txt"))
            let file = try await ProjectRemoteTools.ftp(config,password:"fixture-test",operation:"read",path:"marker.txt")
            precondition(file == "BURO_FTP_OK")
            let bytes = Data([0,2,127,255])
            _ = try await ProjectRemoteTools.ftp(config,password:"fixture-test",operation:"upload",path:"new.bin",upload:bytes)
            let uploaded = try await ProjectRemoteTools.ftp(config,password:"fixture-test",operation:"read",path:"new.bin",base64:true)
            precondition(uploaded == bytes.base64EncodedString())
            print("PASS FTP list, read, and binary upload")
        }

        if let source = environment["BURO_TOOL_SSH_CONFIG"] {
            let config = URL(fileURLWithPath:source)
            let output = try await ProjectRemoteTools.ssh(host:"fixture",command:"printf BURO_SSH_OK",configuration:config)
            precondition(output.contains("BURO_SSH_OK"))
            print("PASS SSH command with verified host key")
        }

        for engine in Engine.allCases where CommandLine.arguments.contains(engine.rawValue) {
            let policy: AgentApprovalPolicy = CommandLine.arguments.contains("--automatic") ? .automatic : .onRequest
            let click = CommandLine.arguments.contains("--click")
            let prompt = click
                ? "Use the configured project browser tool to open /panel on the local test fixture. I authorize clicking the Check access button once. Click it with the browser tool, check what the page says after the click, and quote the exact result."
                : "Use the configured project browser tool to open /engine. Read the unique uppercase verification marker from the page and return the marker."
            let job = Job(access:AgentRunAccess(writing:false,approvals:policy),projectTools:context) { event in
                if case .requested(let request) = event { DispatchQueue.main.async { request.reply(true) } }
            }
            let answer = try await Task.detached {
                try job.run(engine:engine,cwd:"/private/tmp",prompt:prompt,writing:false) { _ in }
            }.value
            let expected = click ? "reference check queued" : "BURO_LIVE_TOOL_OK"
            guard answer.contains(expected), click == job.startedRemoteAction else { throw BuroError(engine.rawValue + " · " + answer) }
            print("PASS live \(engine.rawValue) CLI uses the project browser in read-only mode")
        }
    }

    private static func toolText(_ result: [String:Any]) throws -> String {
        guard let content = result["content"] as? [[String:Any]], let text = content.first?["text"] as? String else {
            throw BuroError("Missing tool result")
        }
        if result["isError"] as? Bool == true { throw BuroError(text) }
        return text
    }

    private static func rpc(_ url: URL, _ method: String, params: [String:Any] = [:],
                            origin: String? = nil, expectedStatus: Int = 200) async throws -> [String:Any] {
        var request = URLRequest(url:url)
        request.httpMethod = "POST"
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        if let origin { request.setValue(origin,forHTTPHeaderField:"Origin") }
        request.httpBody = try JSONSerialization.data(withJSONObject:["jsonrpc":"2.0","id":1,"method":method,"params":params])
        let (data,response) = try await URLSession.shared.data(for:request)
        guard (response as? HTTPURLResponse)?.statusCode == expectedStatus,
              let json = try JSONSerialization.jsonObject(with:data) as? [String:Any] else {
            throw BuroError("Unexpected MCP response " + String(decoding:data,as:UTF8.self))
        }
        return (json["result"] as? [String:Any]) ?? json
    }
}
