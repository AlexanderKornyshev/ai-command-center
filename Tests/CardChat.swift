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
        let longPrompt = String(repeating:"я",count:4400) + prompt
        let expanded = card.ubuntuRequest(longPrompt,limit:16000)
        precondition(expanded.text.hasSuffix(longPrompt) && expanded.text.contains("передай каждой роли"))
        let guided = card.ubuntuRequest(prompt)
        precondition(guided.text.hasSuffix(prompt) && guided.text.contains("по-русски") && guided.text.contains("Повторное ревью"))
        precondition(guided.shortened && guided.text.utf8.count <= 6000)
        let empty = Card(project:UUID(),area:UUID(),title:"Без истории")
        let full = String(repeating:"я",count:3000)
        precondition(empty.ubuntuRequest(full).text == full)
        precondition(expanded.text.utf8.count > 6000 && expanded.text.utf8.count <= 16000)
        let limits = UbuntuRequestLimits(taskBytes:16000,maxCalls:12)
        precondition(limits.valid("") && limits.valid("1") && limits.valid("12"))
        precondition(!limits.valid("0") && !limits.valid("13") && !limits.valid("1.0"))
        let data = Data(#"{"specialists":false,"qa":"review","limits":{"taskBytes":16000,"maxCalls":12},"body":{"idempotency_key":"x","parameters":{"codex_model":"model","codex_task":"question","codex_project":"project","codex_read_only":true}}}"#.utf8)
        var job = UbuntuJob(previewData:data,jevRequested:false)
        try job.setCallLimit(4)
        precondition(job.preview?.params.opencode_max_calls == 4 && job.preview?.params.codex_task == "question")
        precondition((try? job.setCallLimit(5)) == nil)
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
