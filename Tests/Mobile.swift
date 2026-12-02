import Foundation
import JavaScriptCore

/// Проверка доступа с телефона: данные доски, переписка, поручение, подтверждение и остановка через HTTP.
@main struct MobileCheck {
    static let token = "0123456789abcdef0123456789abcdef"
    private static let session = URLSession(configuration:.ephemeral)

    @MainActor static func main() async throws {
        setvbuf(stdout,nil,_IOLBF,0)
        let root = ScratchDirectory.root.appendingPathComponent("buro-mobile-" + UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:root) }
        try await checkRoutes(in:root.appendingPathComponent("routes"))
        try await checkQueuedProgress(in:root.appendingPathComponent("queue"))
        try await checkConnection(in:root.appendingPathComponent("connection"))
        try checkPairing(in:root.appendingPathComponent("pairing"))
        try checkClient()
    }

    @MainActor static func checkQueuedProgress(in folder: URL) async throws {
        let store = Workspace(directory:folder,seed:false)
        let project = Project(name:"Запись с телефона",folder:folder.path)
        var a = Card(project:project.id,area:project.areas[1].id,title:"Первая правка")
        var b = Card(project:project.id,area:project.areas[1].id,title:"Вторая правка")
        a.setFileAccess(.planned,for:.codex)
        b.setFileAccess(.planned,for:.codex)
        store.change { $0.projects = [project]; $0.cards = [a,b] }
        let release = DispatchSemaphore(value:0)
        let plan = """
        {"kind":"files","changes":[{"operation":"edit","path":"shared.swift","destination":null}],
         "dependencies":[],"checkResources":[],"checkFiles":[],"checks":"","reason":""}
        """
        let agents = Agents(isolation:{ _ in nil }) { job,_,_,prompt,_,progress in
            if job.responseSchema == WritePlan.schema { return plan }
            if prompt.contains("MOBILE_FIRST") {
                progress("Пишет")
                guard release.wait(timeout:.now()+8) == .success else { throw BuroError("Таймер первой правки") }
            }
            return #"{"state":"done","answer":"Готово"}"#
        }
        let api = MobileAPI(store:store,agents:agents,token:token)
        agents.launch(a,command:"MOBILE_FIRST",store:store)
        agents.launch(b,command:"MOBILE_SECOND",store:store)
        for _ in 0..<200 where agents.stage(for:store.board.cards[1]) != .queued { try await Task.sleep(for:.milliseconds(15)) }
        let id = b.id.uuidString
        let queued = try json(api.respond(to:get("/api/cards/" + id)))
        precondition(queued["access"] as? String == AgentFileAccess.planned.title)
        let board = try json(api.respond(to:get("/api/board")))
        let tile = (board["cards"] as? [[String:Any]])?.first { $0["id"] as? String == id }
        let status = try require(queued["progress"] as? String,"Нет причины ожидания")
        precondition(status.contains("Запись · shared.swift · ждёт задачу «Первая правка»"))
        precondition(queued["stage"] as? String == Stage.queued.rawValue && tile?["progress"] as? String == status)
        // Таймер задачи в очереди стоит: отметку старта телефон не получает, а показания не растут.
        precondition(queued["paused"] as? Bool == true && (queued["started"] as? String)?.isEmpty == true,
                     "Задача в очереди отдаёт телефону остановленный таймер")
        let frozen = try require(queued["run"] as? Double,"Нет показаний таймера запуска")
        try await Task.sleep(for:.milliseconds(120))
        let later = try json(api.respond(to:get("/api/cards/" + id)))
        precondition(later["paused"] as? Bool == true && later["run"] as? Double == frozen,
                     "Показания таймера в очереди замерли")
        precondition((later["worked"] as? Double ?? 0) >= frozen,"Время запуска на паузе уходит в общее время")
        let writing = (board["cards"] as? [[String:Any]])?.first { $0["id"] as? String == a.id.uuidString }
        precondition(writing?["paused"] as? Bool == false && (writing?["started"] as? String)?.isEmpty == false,
                     "У работающей задачи таймер идёт")
        precondition(api.respond(to:post("/api/cards/" + id + "/stop")).status == 200)
        release.signal()
        for _ in 0..<200 where agents.busy { try await Task.sleep(for:.milliseconds(15)) }
        precondition(!agents.busy && store.board.cards[1].draft.contains("MOBILE_SECOND"))
        print("PASS · Телефон показывает этап, файл и блокирующую карточку. Остановленная очередь сохраняет поручение.")
    }

    // MARK: Маршруты и действия карточки

    @MainActor static func checkRoutes(in folder: URL) async throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let store = Workspace(directory:folder,seed:false)
        let project = Project(name:"Телефон",folder:folder.path)
        let area = project.areas[1]
        var card = Card(project:project.id,area:area.id,title:"Проверка с телефона",detail:"Постановка задачи")
        card.activity = [Activity(label:"Поручение",text:"Первое поручение с Mac")]
        store.change { $0.projects = [project]; $0.cards = [card] }

        let decided = DispatchSemaphore(value:0)
        let release = DispatchSemaphore(value:0)
        var allowed: Bool?
        var turns = 0
        let agents = Agents { job,engine,_,prompt,_,progress in
            turns += 1
            progress("читает задачу")
            if turns == 1 {
                job.onApproval(.requested(AgentApproval(id:.number(7),engine:engine,title:"Открыть ссылку",
                                                        reason:"Нужны данные сайта",details:"https://example.com") { answer in
                    allowed = answer
                    decided.signal()
                }))
                guard decided.wait(timeout:.now()+20) == .success else { throw BuroError("Решение не пришло с телефона") }
                return "Ссылку проверил. Готово."
            }
            if prompt.contains("Долгое поручение") {
                guard release.wait(timeout:.now()+20) == .success else { throw BuroError("Остановка не сработала") }
                return "Этот ответ не должен сохраниться."
            }
            return "Уточнение выполнено."
        }
        let api = MobileAPI(store:store,agents:agents,token:token)
        let path = "/api/cards/" + card.id.uuidString

        precondition(api.respond(to:MobileRequest(method:"GET",path:"/api/board")).status == 401)
        precondition(api.respond(to:MobileRequest(method:"GET",path:"/api/board",query:["token":"нет"])).status == 401)
        precondition(api.respond(to:MobileRequest(method:"GET",path:"/api/cards/" + UUID().uuidString,
                                                  headers:["authorization":"Bearer " + token])).status == 404)

        let board = try json(api.respond(to:get("/api/board")))
        let cards = try require(board["cards"] as? [[String:Any]],"В ответе нет задач")
        precondition((board["projects"] as? [[String:Any]])?.count == 1)
        precondition((board["stages"] as? [[String:Any]])?.first?["name"] as? String == Stage.awaitingAnswer.rawValue)
        precondition(cards.count == 1 && cards[0]["title"] as? String == "Проверка с телефона")
        precondition(cards[0]["stage"] as? String == Stage.inbox.rawValue && cards[0]["agent"] as? String == area.agent)
        precondition((cards[0]["preview"] as? String)?.hasPrefix("Ты: Первое поручение") == true)

        var opened = try json(api.respond(to:get(path)))
        precondition(opened["detail"] as? String == "Постановка задачи")
        precondition(opened["mode"] as? String == TeamMode.single.title)
        precondition(opened["access"] as? String == AgentFileAccess.planned.title,"Карточка разработки по умолчанию работает с параллельной записью по файлам")
        precondition((opened["messages"] as? [[String:Any]])?.count == 1)
        precondition((opened["messages"] as? [[String:Any]])?.first?["kind"] as? String == "user")

        precondition(api.respond(to:post(path + "/message",["text":"  "])).status == 400)
        let sent = try json(api.respond(to:post(path + "/message",["text":"Поручение с телефона"])))
        precondition(sent["queued"] as? Bool == false)
        for _ in 0..<200 where agents.approvals[card.id] == nil { try await Task.sleep(for:.milliseconds(25)) }
        opened = try require((sent["card"] as? [String:Any]),"В ответе нет карточки")
        precondition(opened["running"] as? Bool == true && opened["stage"] as? String == Stage.active.rawValue)

        opened = try json(api.respond(to:get(path)))
        let requests = try require(opened["approvals"] as? [[String:Any]],"Запрос подтверждения не виден")
        precondition(requests.count == 1 && requests[0]["title"] as? String == "Открыть ссылку")
        precondition(opened["paused"] as? Bool == true && opened["started"] as? String == "")
        let requestToken = try require(requests[0]["token"] as? String,"У запроса нет кода")

        let queued = try json(api.respond(to:post(path + "/message",["text":"Уточнение во время запуска"])))
        precondition(queued["queued"] as? Bool == true)
        precondition(((queued["card"] as? [String:Any])?["queued"] as? [String])?.count == 1)

        precondition(api.respond(to:post(path + "/approval",["token":UUID().uuidString,"allow":true])).status == 409)
        precondition(api.respond(to:post(path + "/approval",["token":requestToken,"allow":true])).status == 200)
        for _ in 0..<400 where agents.busy { try await Task.sleep(for:.milliseconds(25)) }
        precondition(allowed == true && turns == 2)
        opened = try json(api.respond(to:get(path)))
        let dialogue = try require(opened["messages"] as? [[String:Any]],"Переписка не вернулась")
        precondition(dialogue.contains { $0["text"] as? String == "Ссылку проверил. Готово." })
        precondition(dialogue.contains { $0["text"] as? String == "Уточнение выполнено." })
        precondition(dialogue.contains { $0["text"] as? String == "Действие разрешено" } == false)
        precondition(opened["stage"] as? String == Stage.review.rawValue)
        precondition(opened["unread"] as? Bool == true,"Новый ответ помечен как непросмотренный")
        precondition(api.respond(to:post(path + "/viewed")).status == 200)
        let viewed = try json(api.respond(to:get(path)))
        precondition(viewed["unread"] as? Bool == false,"Открытая на телефоне задача помечается просмотренной")

        precondition(api.respond(to:post(path + "/message",["text":"Долгое поручение"])).status == 200)
        for _ in 0..<200 where agents.progress[card.id] == nil { try await Task.sleep(for:.milliseconds(25)) }
        precondition(api.respond(to:post(path + "/stop")).status == 200)
        release.signal()
        for _ in 0..<400 where agents.busy { try await Task.sleep(for:.milliseconds(25)) }
        let stopped = try require(store.board.cards.first,"Задача исчезла")
        precondition(stopped.activity.last?.label == "Остановлено" && stopped.running != true)
        precondition(stopped.draft.contains("Долгое поручение"),"Прерванное поручение возвращается в черновик")

        let shell = api.respond(to:MobileRequest(method:"GET",path:"/"))
        precondition(shell.status == 200 && shell.type.hasPrefix("text/html"))
        precondition(String(decoding:shell.body,as:UTF8.self).contains("AI - Command Center"))
        precondition(api.respond(to:MobileRequest(method:"GET",path:"/app.js")).type.hasPrefix("text/javascript"))
        precondition(api.respond(to:MobileRequest(method:"GET",path:"/manifest.webmanifest")).status == 200)
        precondition(api.respond(to:MobileRequest(method:"GET",path:"/icon-192.png")).type == "image/png")
        precondition(api.respond(to:MobileRequest(method:"GET",path:"/portrait/" + area.photo)).type == "image/jpeg")
        precondition(api.respond(to:MobileRequest(method:"GET",path:"/portrait/../Info.plist")).status == 404)
        precondition(api.respond(to:MobileRequest(method:"GET",path:"/нет-такого")).status == 404)
        print("PASS · Доска, переписка, поручение, подтверждение и остановка доступны по API телефона")
    }

    // MARK: Реальное соединение

    @MainActor static func checkConnection(in folder: URL) async throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let store = Workspace(directory:folder,seed:false)
        let project = Project(name:"Сеть",folder:folder.path)
        let card = Card(project:project.id,area:project.areas[1].id,title:"Задача по сети")
        store.change { $0.projects = [project]; $0.cards = [card] }
        let agents = Agents { _,_,_,_,_,_ in "Ответ по сети." }
        let api = MobileAPI(store:store,agents:agents,token:token)

        var ready = false
        let server = try MobileServer(port:0,host:"127.0.0.1") { request,reply in
            DispatchQueue.main.async { MainActor.assumeIsolated { reply(api.respond(to:request)) } }
        } onState: { state in
            MainActor.assumeIsolated { if case .ready = state { ready = true } }
        }
        server.start()
        defer { server.cancel() }
        for _ in 0..<200 where !ready { try await Task.sleep(for:.milliseconds(25)) }
        let port = try require(server.port,"Мост не занял порт")
        precondition(ready && port > 0)
        let base = "http://127.0.0.1:\(port)"

        let shell = try await fetch(base + "/")
        precondition(shell.code == 200 && String(decoding:shell.body,as:UTF8.self).contains("app.js"))
        let denied = try await fetch(base + "/api/board")
        precondition(denied.code == 401)
        let board = try await fetch(base + "/api/board?token=" + token)
        precondition(board.code == 200)
        let payload = try require(try JSONSerialization.jsonObject(with:board.body) as? [String:Any],"Доска не разобрана")
        precondition((payload["cards"] as? [[String:Any]])?.first?["title"] as? String == "Задача по сети")

        let sent = try await fetch(base + "/api/cards/" + card.id.uuidString + "/message",
                                   method:"POST",body:["text":"Поручение по сети"],token:token)
        precondition(sent.code == 200)
        for _ in 0..<400 where agents.busy { try await Task.sleep(for:.milliseconds(25)) }
        let answered = try require(store.board.cards.first,"Задача исчезла")
        precondition(answered.activity.contains { $0.text == "Ответ по сети." })
        print("PASS · Телефон открывает приложение и отправляет поручение по сети на порт \(port)")
    }

    // MARK: Код доступа

    static func checkPairing(in folder: URL) throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let first = MobilePairing.token(in:folder)
        precondition(first.count == 32 && MobilePairing.token(in:folder) == first,"Код доступа сохраняется между запусками")
        let file = folder.appendingPathComponent("mobile-token")
        let mode = try require(try FileManager.default.attributesOfItem(atPath:file.path)[.posixPermissions] as? NSNumber,
                               "Нет прав на файле кода")
        precondition(mode.intValue & 0o077 == 0,"Код доступа читает только владелец")
        precondition(MobilePairing.matches(first,first) && !MobilePairing.matches(first + "0",first))
        precondition(!MobilePairing.matches("",""))
        precondition(MobilePairing.reset(in:folder) != first)
        print("PASS · Код доступа телефона создаётся один раз, хранится закрытым и сменяется по запросу")
    }

    // MARK: Приложение телефона

    /// Окружение телефона для проверки разметки ответов без браузера.
    static let browser = """
    var nodes = {};
    function node() {
        return { style:{}, dataset:{}, hidden:false, innerHTML:"", textContent:"", value:"", disabled:false,
                 scrollTop:0, scrollHeight:0, clientHeight:0,
                 classList:{ toggle:function(){}, add:function(){}, remove:function(){} },
                 querySelector:function(){ return node(); }, querySelectorAll:function(){ return []; } };
    }
    var document = {
        getElementById:function(id){ if (!nodes[id]) nodes[id] = node(); return nodes[id]; },
        querySelectorAll:function(){ return []; },
        documentElement:{ dataset:{} },
        addEventListener:function(){},
        visibilityState:"hidden"
    };
    var localStorage = { getItem:function(){ return null; }, setItem:function(){}, removeItem:function(){} };
    var location = { href:"http://127.0.0.1/" };
    var history = { replaceState:function(){} };
    var window = { innerHeight:800 };
    var URL = function(){ this.searchParams = { get:function(){ return null; } }; };
    function setInterval(){}
    function setTimeout(){}
    function clearTimeout(){}
    function fetch(){ return Promise.reject(new Error("нет сети")); }
    """

    static func checkClient() throws {
        let folder = MobileAssets.standard.mobile
        let html = try String(contentsOf:folder.appendingPathComponent("index.html"),encoding:.utf8)
        for id in ["project","stages","messages","thread","approval","card-title","input","send","stop","pairing-input"] {
            precondition(html.contains("id=\"" + id + "\""),"В index.html нет узла " + id)
        }
        for file in ["app.js","app.css","manifest.webmanifest","icon-192.png"] {
            precondition(html.contains(file),"index.html не ссылается на " + file)
            precondition(MobileAssets.standard.read(file,from:folder) != nil,"Нет файла " + file)
        }
        let context = try require(JSContext(),"JavaScript недоступен")
        var failure: String?
        context.exceptionHandler = { _,value in failure = value?.toString() ?? "ошибка JavaScript" }
        context.evaluateScript(browser)
        context.evaluateScript(try String(contentsOf:folder.appendingPathComponent("app.js"),encoding:.utf8))
        if let failure { throw BuroError("app.js: " + failure) }

        func value(_ script: String) throws -> String {
            let result = context.evaluateScript(script)?.toString() ?? ""
            if let failure { throw BuroError(script + " → " + failure) }
            return result
        }
        let risky = try value(#"markdown("<img src=x onerror=alert(1)> **жирный** `код`")"#)
        precondition(!risky.contains("<img") && risky.contains("&lt;img"),"Текст агента вставляется как разметка")
        precondition(risky.contains("<strong>жирный</strong>") && risky.contains("<code>код</code>"))
        let listing = try value(##"markdown("# Шаг\n- первый\n- второй\n\n```\nкод\n```")"##)
        precondition(listing.contains("<h3>Шаг</h3>") && listing.contains("<li>первый</li>") && listing.contains("<pre><code>код"))
        let question = try value(#"markdown("> [!ВОПРОС]\n> Какой вариант выбрать?")"#)
        precondition(question.contains("<blockquote>Какой вариант выбрать?</blockquote>") && !question.contains("ВОПРОС"))
        let link = try value(#"markdown("[Сборка](https://example.com/x) и [файл](/Users/example/project/build.sh)")"#)
        precondition(link.contains(#"<a href="https://example.com/x""#) && !link.contains(#"href="/Users"#))
        let hours = try value("clock(3725)"), minutes = try value("clock(75)")
        precondition(hours == "1 h 02 min" && minutes == "1 min 15 s")

        let board = """
        renderBoard({ app:{ theme:"light", version:"0.7.0" },
            projects:[{ id:"p1", name:"AI - Command Center" }],
            stages:[{ name:"В работе", color:"#4ce3f0" }],
            waiting:1, pending:0,
            cards:[{ id:"c1", project:"p1", title:"<Задача>", reference:"NW-1", stage:"В работе",
                     agent:"Разработчик", area:"Разработка", photo:"development", color:"#aabbcc",
                     running:true, progress:"Codex · думает", unread:true, approvals:1, starred:false,
                     preview:"Ты: поручение", updated:"2026-11-29T10:00:00Z", started:"", worked:0 }] });
        document.getElementById("stages").innerHTML
        """
        let rendered = try value(board)
        precondition(rendered.contains("&lt;Задача&gt;") && !rendered.contains("<Задача>"),"Заголовок задачи не экранирован")
        precondition(rendered.contains("Awaiting approval") && rendered.contains("Codex · думает") && rendered.contains("/portrait/development"))
        let theme = try value("document.documentElement.dataset.theme")
        let note = try value(#"document.getElementById("board-note").textContent"#)
        precondition(theme == "light","Телефон повторяет тему Mac")
        precondition(note.contains("Awaiting a reply: 1"))

        let halted = try value("""
        renderBoard({ app:{ theme:"light", version:"0.7.0" },
            projects:[{ id:"p1", name:"AI - Command Center" }],
            stages:[{ name:"Ожидают очереди", color:"#8899aa" },{ name:"В работе", color:"#4ce3f0" }],
            waiting:0, pending:0,
            cards:[{ id:"c2", project:"p1", title:"Правка в очереди", reference:"", stage:"Ожидают очереди",
                     agent:"Разработчик", area:"Разработка", photo:"", color:"#aabbcc",
                     running:true, progress:"В очереди · Запись · ждёт задачу", unread:false, approvals:0,
                     starred:false, preview:"", updated:"2026-11-29T10:00:00Z",
                     started:"", paused:true, run:75, worked:75 },
                   { id:"c3", project:"p1", title:"Работает", reference:"", stage:"В работе",
                     agent:"Разработчик", area:"Разработка", photo:"", color:"#aabbcc",
                     running:true, progress:"Codex · пишет", unread:false, approvals:0, starred:false,
                     preview:"", updated:"2026-11-29T10:00:00Z",
                     started:"2026-11-29T10:00:00Z", paused:false, run:0, worked:0 }] });
        document.getElementById("stages").innerHTML
        """)
        precondition(halted.contains("Paused 1 min 15 s"),"На паузе телефон показывает замершие показания запуска")
        precondition(halted.contains("В очереди · Запись"),"Телефон объясняет, почему таймер стоит")
        precondition(halted.components(separatedBy:"data-started").count == 2,
                     "Телефон отсчитывает секунды только у работающей задачи")
        precondition(halted.contains(#"data-started="2026-11-29T10:00:00Z""#))
        let detail = try value("""
        var fixture = { id:"c2", title:"Правка в очереди", stage:"Ожидают очереди", running:true,
                        paused:true, started:"", run:75, worked:75, queued:[], messages:[], approvals:[] };
        renderCard(fixture);
        document.getElementById("card-progress").innerHTML
        """)
        precondition(detail.contains("Paused 1 min 15 s") && !detail.contains("data-started"))
        let resumed = try value("""
        renderCard({ ...fixture, stage:"В работе", paused:false, started:"2026-11-29T10:00:00Z" });
        document.getElementById("card-progress").innerHTML
        """)
        precondition(resumed.contains("data-started") && !resumed.contains("Paused"))
        print("PASS · Телефон собирает доску, замирает таймер на паузе и безопасно показывает Markdown агента")
    }

    // MARK: Вспомогательное

    static func get(_ path: String) -> MobileRequest {
        MobileRequest(method:"GET",path:path,headers:["authorization":"Bearer " + token])
    }
    static func post(_ path: String, _ body: [String:Any] = [:]) -> MobileRequest {
        MobileRequest(method:"POST",path:path,headers:["authorization":"Bearer " + token],
                      body:(try? JSONSerialization.data(withJSONObject:body)) ?? Data())
    }
    static func json(_ response: MobileResponse) throws -> [String:Any] {
        guard response.status == 200 else { throw BuroError("Ответ \(response.status): " + String(decoding:response.body,as:UTF8.self)) }
        guard let value = try JSONSerialization.jsonObject(with:response.body) as? [String:Any] else {
            throw BuroError("Ответ не разобран как JSON")
        }
        return value
    }
    static func fetch(_ address: String, method: String = "GET", body: [String:Any]? = nil,
                      token: String? = nil) async throws -> (code: Int, body: Data) {
        var request = URLRequest(url:URL(string:address)!)
        request.httpMethod = method
        if let token { request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization") }
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject:body)
            request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        }
        let (data,response) = try await session.data(for:request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0,data)
    }
    static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw BuroError(message) }
        return value
    }
}
