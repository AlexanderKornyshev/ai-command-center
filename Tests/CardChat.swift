import Foundation

@main struct CardChatTest {
    static func main() throws {
        let prompt = "Выполни последнюю версию задания."
        var card = Card(project:UUID(),area:UUID(),title:"Памятка",detail:"Исходная постановка")
        card.activity = [
            Activity(label:"Поручение",text:"Начнём с вопроса"),
            Activity(label:CardChatRoute.chatGPT.title,text:"Нужна памятка"),
            Activity(label:"Codex",text:"Версия документа"),
            Activity(label:"Claude Code",text:"Сверить команды")
        ]
        let request = CardChatRequest(card:card,message:prompt,limit:6000)
        for text in [card.detail,"Начнём с вопроса","Версия документа","Сверить команды",prompt] {
            precondition(request.text.contains(text))
        }
        precondition(request.text.hasSuffix(prompt) && !request.shortened)
        card.activity.append(Activity(label:"Claude Code",text:"Повторное ревью"))
        precondition(card.continuationEntries.contains(where:{ $0.text == "Версия документа" }))
        card.activity[2].text = String(repeating:"я🍎",count:6000)
        let small = CardChatRequest(card:card,message:prompt,limit:6000)
        precondition(small.shortened && small.text.utf8.count <= 6000 && small.text.hasSuffix(prompt))
        precondition(small.text.contains("Повторное ревью"))
        card.chatRoute = .openCode
        card.draft = prompt
        card.pendingWebsiteQuestions = ["chatGPT":"Первый вопрос"]
        card.websiteAnswerDrafts = ["chatGPT":"Незаконченный ответ"]
        let restored = try JSONDecoder().decode(Card.self,from:JSONEncoder().encode(card))
        precondition(restored.draft == prompt && restored.pendingWebsiteQuestions == card.pendingWebsiteQuestions && restored.websiteAnswerDrafts == card.websiteAnswerDrafts)
        precondition(restored.chatRoute == .openCode && restored.visibleActivity.filter(\.isAgentReply).count == 4)
        print("OK · перенос результата и рецензии, UTF-8, черновик и восстановление карточки")
    }
}
