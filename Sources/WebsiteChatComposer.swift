import AppKit
import SwiftUI

struct WebsiteChatComposer: View {
    @ObservedObject var store: Workspace
    let card: Card
    let route: CardChatRoute
    @Binding var draft: String
    @ViewState private var preview: String?
    @ViewState private var error = ""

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
                Button("Добавить ответ") { saveAnswer() }.disabled(reply.wrappedValue.trim.isEmpty)
            } else {
                Button("Подготовить вопрос") {
                    preview = CardChatRequest(card:card,message:question,limit:180000).text
                }.disabled(question.isEmpty)
            }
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
        store.edit(card.id) { c in
            c.activity.append(Activity(label:route.title,text:answer,authorName:route.title.components(separatedBy:" · ").first))
            c.pendingWebsiteQuestions?.removeValue(forKey:route.rawValue)
            c.websiteAnswerDrafts?.removeValue(forKey:route.rawValue)
        }
    }
}
