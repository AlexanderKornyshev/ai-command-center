import AppKit
import Foundation
import WebKit

/// Снимки приложения телефона: доска, переписка и запрос подтверждения в настоящем браузерном движке.
@main struct Phone {
    static let token = "0123456789abcdef0123456789abcdef"

    @MainActor static func main() async throws {
        let prefix = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ScratchDirectory.root.appendingPathComponent("phone").path
        let temp = ScratchDirectory.root.appendingPathComponent("buro-phone-" + UUID().uuidString)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:temp) }
        setvbuf(stdout,nil,_IONBF,0)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let store = Workspace(directory:temp,seed:false)
        var project = Project(name:"AI - Command Center",folder:temp.path)
        project.areas[1].portrait = "orion"
        let support = project.areas[0].id, development = project.areas[1].id
        var question = Card(project:project.id,area:development,title:"Версия для Android",reference:"NW-204",stage:.awaitingAnswer)
        question.detail = "Сделать первую версию доски для телефона и показать порядок установки."
        question.activity = [
            Activity(label:"Поручение",text:"Реализуй первую версию для телефона и покажи, как её установить."),
            Activity(label:"Codex",text:"""
                Доска, переписка и запуск агентов доступны с телефона.

                - Поручение уходит на Mac и запускает **Codex** или **Claude Code**.
                - Подтверждения приходят на телефон.

                ```bash
                ./build.sh && bash install.sh
                ```
                """,requestedModel:"gpt-5.1-codex",authorName:"Орион",authorPortrait:"orion"),
            Activity(label:"Codex",text:"> [!ВОПРОС]\n> Открывать доску только в домашней сети или ещё и через интернет?",
                     role:"Вопрос",authorName:"Орион",authorPortrait:"orion")
        ]
        question.unreadResultID = question.activity.last?.id
        let running = Card(project:project.id,area:development,title:"Проверить сборку и подпись",reference:"NW-205")
        let review = Card(project:project.id,area:support,title:"Ответ складу по расхождению",reference:"ДЕМО-12",stage:.review)
        let inbox = Card(project:project.id,area:support,title:"Разобрать очередь поддержки",stage:.inbox)
        store.change { $0.projects = [project]; $0.cards = [question,running,review,inbox] }

        let hold = DispatchSemaphore(value:0)
        let agents = Agents { job,engine,_,_,_,progress in
            progress("собирает проект")
            job.onApproval(.requested(AgentApproval(id:.number(1),engine:engine,title:"Выполнить команду",
                                                    reason:"Нужна подпись сборки",
                                                    details:"codesign --verify --strict «AI - Command Center.app»") { _ in hold.signal() }))
            guard hold.wait(timeout:.now()+120) == .success else { throw BuroError("Проверка прервана") }
            return "Готово."
        }
        agents.launch(running,command:"Собери приложение и проверь подпись.",writing:false,store:store)

        let api = MobileAPI(store:store,agents:agents,token:token)
        var ready = false
        let server = try MobileServer(port:0,host:"127.0.0.1") { request,reply in
            DispatchQueue.main.async { MainActor.assumeIsolated { reply(api.respond(to:request)) } }
        } onState: { state in
            MainActor.assumeIsolated { if case .ready = state { ready = true } }
        }
        server.start()
        defer { server.cancel(); hold.signal() }
        for _ in 0..<200 where !ready { try await Task.sleep(for:.milliseconds(25)) }
        guard let port = server.port else { throw BuroError("Мост не занял порт") }

        let frame = NSRect(x:0,y:0,width:402,height:874)
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame:frame,configuration:configuration)
        let window = NSWindow(contentRect:frame,styleMask:[.borderless],backing:.buffered,defer:false)
        window.contentView = web
        window.orderFrontRegardless()
        web.load(URLRequest(url:URL(string:"http://127.0.0.1:\(port)/?token=" + token)!))

        try await wait(web,until:"document.querySelectorAll('.task').length",expected:4,what:"Доска не загрузилась")
        try await shoot(web,to:prefix + "-board.png")

        try await open(web,title:"Версия для Android")
        try await wait(web,until:"document.querySelectorAll('#messages .msg').length",expected:4,what:"Переписка не открылась")
        try await shoot(web,to:prefix + "-card.png")

        _ = try await script(web,"document.getElementById('back').click(); 0")
        try await wait(web,until:"document.querySelectorAll('.task').length",expected:4,what:"Возврат к доске не сработал")
        try await open(web,title:"Проверить сборку и подпись")
        try await wait(web,until:"document.getElementById('approval').hidden ? 0 : 1",expected:1,what:"Запрос подтверждения не показан")
        try await shoot(web,to:prefix + "-approval.png")

        let allow = try await script(web,"document.querySelector('#approval .yes').textContent")
        print("PASS · телефон показал доску, переписку и запрос «" + allow + "» на порту \(port)")
    }

    @MainActor static func script(_ web: WKWebView, _ source: String) async throws -> String {
        let value = try await web.evaluateJavaScript(source)
        return String(describing:value ?? "")
    }
    @MainActor static func wait(_ web: WKWebView, until source: String, expected: Int, what: String) async throws {
        for _ in 0..<160 {
            if let value = try? await script(web,source), Int(value) == expected { return }
            try await Task.sleep(for:.milliseconds(100))
        }
        throw BuroError(what + ": " + ((try? await script(web,source)) ?? "нет ответа"))
    }
    @MainActor static func open(_ web: WKWebView, title: String) async throws {
        _ = try await script(web,"""
            Array.from(document.querySelectorAll('.task')).find((node) => node.textContent.includes('\(title)')).click(); 0
            """)
    }
    @MainActor static func shoot(_ web: WKWebView, to path: String) async throws {
        try await Task.sleep(for:.milliseconds(400))
        let image = try await web.takeSnapshot(configuration:nil)
        guard let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data:data),
              let png = bitmap.representation(using:.png,properties:[:]) else { throw BuroError("Снимок не получился") }
        try png.write(to:URL(fileURLWithPath:path))
        print("Снимок: " + path + " · \(bitmap.pixelsWide) × \(bitmap.pixelsHigh)")
    }
}
