import AppKit
import SwiftUI
import WebKit

struct WebsiteChatComposer: View {
    @ObservedObject var store: Workspace
    let card: Card
    let route: CardChatRoute
    @Binding var draft: String
    @ViewState private var preview: String?
    @ViewState private var error = ""
    @ViewState private var readingSite = false

    private var question: String { draft.trim.isEmpty ? card.detail.trim : draft.trim }
    private var waiting: Bool { card.pendingWebsiteQuestions?[route.rawValue] != nil }
    private var reply: Binding<String> {
        Binding(get:{ card.websiteAnswerDrafts?[route.rawValue] ?? "" },set:{ value in
            store.edit(card.id) { c in
                if c.websiteAnswerDrafts == nil { c.websiteAnswerDrafts = [:] }
                c.websiteAnswerDrafts?[route.rawValue] = value
            }
        })
    }
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Text(waiting ? "Вставьте ответ сайта в эту карточку." : "Проверьте вопрос и отправьте его на сайте.")
            TextEditor(text:waiting ? reply : $draft).frame(height:75)
            if !(card.draftDocuments ?? []).isEmpty { Text("На сайт попадёт текст из предпросмотра. Файлы можно приложить на самом сайте.").font(.caption) }
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            if waiting {
                HStack {
                    Button("Добавить ответ") { saveAnswer() }.disabled(reply.wrappedValue.trim.isEmpty)
                    Button(L("Добавить последний ответ")) { readingSite = true }
                        .disabled(!reply.wrappedValue.trim.isEmpty)
                }
            } else {
                Button("Подготовить вопрос") {
                    preview = CardChatRequest(card:card,message:question,limit:180000).text
                }.disabled(question.isEmpty)
            }
        }.sheet(isPresented:$readingSite) {
            SiteAnswerReader(route:route) { answer in
                guard let current = store.workingCard(card.id),
                      current.chatRoute == route, let question = current.pendingWebsiteQuestions?[route.rawValue],
                      question == card.pendingWebsiteQuestions?[route.rawValue],
                      (current.websiteAnswerDrafts?[route.rawValue] ?? "").trim.isEmpty else {
                    throw BuroError(L("Карточка изменилась. Откройте её заново."))
                }
                try record(answer)
            }.id(route)
        }.sheet(isPresented:Binding(get:{ preview != nil },set:{ if !$0 { preview = nil } })) {
            VStack(alignment:.leading,spacing:12) {
                Text(route.title).font(.headline)
                ScrollView { Text(preview ?? "").textSelection(.enabled) }.frame(maxHeight:300)
                Text("Вставьте вопрос в разговор на сайте и отправьте его. Затем перенесите ответ сюда.")
                HStack { Button("Назад") { preview = nil }; Spacer()
                    Button("Скопировать и открыть сайт") { openSite() }.disabled((preview ?? "").utf8.count > 180000)
                }
            }.padding(18).frame(width:510)
        }
    }

    private func openSite() {
        guard let url = route.website, let text = preview else { return }
        preview = nil
        guard NSWorkspace.shared.open(url) else { error = "Не удалось открыть сайт."; return }
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.setString(text,forType:.string) else { error = "Не удалось скопировать вопрос."; return }
        let question = self.question
        if store.edit(card.id, { c in
            if c.pendingWebsiteQuestions == nil { c.pendingWebsiteQuestions = [:] }
            c.pendingWebsiteQuestions?[route.rawValue] = question
            c.activity.append(Activity(label:"Поручение",text:question))
            c.draft = ""
        }) { error = ""; draft = "" }
    }

    private func saveAnswer() {
        let answer = reply.wrappedValue.trim
        guard !answer.isEmpty, waiting else { return }
        do { try record(answer) } catch { self.error = error.localizedDescription }
    }

    private func record(_ answer: String) throws {
        guard store.edit(card.id, { c in
            c.activity.append(Activity(label:route.title,text:answer,authorName:route.title.components(separatedBy:" · ").first))
            c.pendingWebsiteQuestions?.removeValue(forKey:route.rawValue)
            c.websiteAnswerDrafts?.removeValue(forKey:route.rawValue)
        }) else { throw BuroError(L("Не удалось сохранить ответ.")) }
    }
}

// The system browser remains external. Only inspect the conversation the user opens here.
enum SiteReply {
    static func allowed(_ url: URL, for route: CardChatRoute) -> Bool {
        guard let host = route.website?.host, url.scheme == "https", url.host == host,
              url.port == nil || url.port == 443, url.user == nil, url.password == nil else { return false }
        let path = url.path
        if path.isEmpty || path == "/" || path == "/new" { return true }
        let prefix = route == .chatGPT ? "/c/" : "/chat/"
        return path.hasPrefix(prefix) && UUID(uuidString:String(path.dropFirst(prefix.count))) != nil
    }
    static let script = """
        (() => {
          if (document.querySelector('[data-testid="stop-button"],[data-is-streaming="true"]')) return 'acc:busy';
          const replies = [...document.querySelectorAll('[data-message-author-role="assistant"],.font-claude-response,[data-testid="assistant-message"]')]
            .filter(e => e.innerText && e.innerText.trim());
          return replies.length ? replies.at(-1).innerText : '';
        })()
        """
}

private struct SiteBrowser: NSViewRepresentable {
    let web: WKWebView
    let route: CardChatRoute
    func makeNSView(context: Context) -> WKWebView {
        if let site = route.website { web.load(URLRequest(url:site)) }
        return web
    }
    func updateNSView(_ view: WKWebView, context: Context) {}
}

private struct SiteAnswerReader: View {
    let route: CardChatRoute
    let add: (String) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @ViewState private var web = WKWebView()
    @ViewState private var error = ""
    @ViewState private var busy = false
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Text(L("Откройте нужный разговор здесь. Может потребоваться вход. Во внешнем браузере скопируйте ответ вручную."))
            SiteBrowser(web:web,route:route)
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            HStack {
                Button(L("Закрыть")) { dismiss() }.keyboardShortcut(.cancelAction).disabled(busy)
                Spacer()
                Button(L("Добавить последний ответ")) { importAnswer() }.disabled(busy)
            }
        }.padding(16).frame(minWidth:660,minHeight:520)
    }
    private func importAnswer() {
        guard !web.isLoading, let initial = web.url, SiteReply.allowed(initial,for:route) else {
            error = L("Откройте разговор на выбранном сайте."); return
        }
        busy = true
        web.evaluateJavaScript(SiteReply.script,in:nil,in:WKContentWorld.defaultClient) { result in
            defer { busy = false }
            guard !web.isLoading, web.url == initial, case .success(let value) = result,
                  let text = (value as? String)?.trim, !text.isEmpty else {
                error = L("Ответ не найден. Скопируйте его вручную."); return
            }
            guard text != "acc:busy" else { error = L("Сайт ещё пишет ответ. Дождитесь окончания."); return }
            do { try add(text); dismiss() }
            catch { self.error = error.localizedDescription }
        }
    }
}
