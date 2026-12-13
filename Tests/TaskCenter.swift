import AppKit

@main struct TaskCenterTests {
    static func receipt(_ calls: Int, project: String = "example", read: Bool = false) throws -> UbuntuJob {
        let parameters: [String:Any] = ["codex_model":"gpt-fixture","codex_task":"request",
                                       "codex_read_only":read,"codex_project":project]
        var request: [String:Any] = ["body":["parameters":parameters,"idempotency_key":"key"],
                                     "specialists":false,"qa":"reviewer"]
        if !read { request["dest"] = ["repo":"owner/example","base":"main"] }
        let data = try JSONSerialization.data(withJSONObject:request)
        let proof = UbuntuProof(children:3,completed:3,calls:calls,
                                receipt:"codex_subagents:v1;s=VERIFIED;p=opencode;",
                                commit:read ? nil : String(repeating:"a",count:40),
                                tree:read ? nil : String(repeating:"b",count:40),
                                reviewer:String(repeating:"c",count:64),verdict:read ? nil : "ACCEPT",
                                branch:nil,repo:"owner/example",reports:nil)
        return UbuntuJob(previewData:data,jevRequested:false,id:SharedDesk.hex(UUID()),state:"completed",proof:proof)
    }
    @MainActor static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let p = Project(name:"Документы",folder:root.path)
        let area = p.areas.first { $0.kind == .development }!
        var card = Card(project:p.id,area:area.id,title:"Памятка")
        card.setFileAccess(.full,for:.codex)
        card.selectLocalGoal(document:true)
        precondition(card.team == .peerReview && card.reviewWorker == .codex && !card.allowsFileEdits(in:area))
        card.selectLocalGoal(document:false)
        precondition(card.team == .automatic && !card.allowsFileEdits(in:area))
        let accepted = try receipt(2)
        var story = accepted
        story.sessions = [UbuntuSession(id:"one",role:"code-builder",model:"fixture",state:"completed",report:"Обновил памятку."),
                          UbuntuSession(id:String(repeating:"c",count:64),role:"independent-qa",model:"fixture",state:"completed",report:"ACCEPT\nDiff matches the request.\nDiff lines: 1-3")]
        let displayed = story.chatText("Служебное сообщение")
        precondition(displayed.contains("Обновил памятку.") && displayed.contains("Изменения соответствуют заданию."))
        precondition(!displayed.contains("Служебное сообщение") && !displayed.contains("Создать PR"))
        story.sessions[0].state = "running"
        precondition(!story.chatSteps.joined().contains("Обновил памятку"))
        let other = try receipt(90,project:"other")
        let readonly = try receipt(25,read:true)
        let jobs = [accepted,accepted,other,readonly,try receipt(4),try receipt(7),try receipt(9)]
        card.activity = jobs.map { Activity(label:"OpenCode",text:"Ответ",ubuntuReceipt:$0) }
        let estimate = CallEstimate([card],for:accepted.preview!)
        precondition(estimate?.count == 4 && estimate?.median == 7 && estimate?.maximum == 9)
        precondition(CallEstimate([card],for:readonly.preview!)?.count == 1)
        let sha = accepted.proof!.commit!
        precondition(PullTarget.allowed("ACCEPT",commit:sha,sha:sha,head:sha))
        precondition(!PullTarget.allowed("BLOCK",commit:sha,sha:sha,head:sha))
        precondition(!PullTarget.allowed("REPAIR",commit:sha,sha:sha,head:nil))
        precondition(!PullTarget.allowed("ACCEPT",commit:sha,sha:sha,head:"moved"))
        precondition(PullTarget.link("owner/example",7)?.absoluteString == "https://github.com/owner/example/pull/7")
        precondition(PullTarget.link("owner/../../private",7) == nil)
        precondition(SiteReply.allowed(URL(string:"https://chatgpt.com/c/" + UUID().uuidString)!,for:.chatGPT))
        precondition(!SiteReply.allowed(URL(string:"https://chatgpt.com.evil.example/")!,for:.chatGPT))
        precondition(!SiteReply.allowed(URL(string:"https://claude.ai/settings")!,for:.claudeWeb))
        precondition(!SiteReply.allowed(URL(string:"https://claude.ai/")!,for:.chatGPT))
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        let version = root.appendingPathComponent("Памятка.docx")
        try WordExport.writeNew("Памятка\nСтрока & <текст>",to:version)
        do {
            try WordExport.writeNew("Не заменять",to:version)
            preconditionFailure("Документ перезаписан")
        } catch { }
        let doc = try Data(contentsOf:version)
        precondition(doc.starts(with:[0x50,0x4b]))
        let text = try NSAttributedString(data:doc,options:[.documentType:NSAttributedString.DocumentType.officeOpenXML],documentAttributes:nil)
        precondition(text.string.contains("Памятка") && text.string.contains("& <текст>"))
        precondition(TaskAlert.status(card,needsApproval:true) == .approval)
        card.stage = .review
        precondition(TaskAlert.status(card,needsApproval:false) == .review)
        card.stage = .inbox
        card.lastRunSucceeded = false
        precondition(TaskAlert.status(card,needsApproval:false) == .stopped)
        card.draft = "Не отправлять"
        let store = Workspace(directory:root,seed:false)
        precondition(store.change { $0.projects = [p]; $0.cards = [card] })
        let rows = HistoryRow.all(store.statisticsBoard())
        precondition(rows.count == jobs.count)
        precondition(rows.contains(where:{ $0.matches(accepted.id!) && $0.matches("EXAMPLE") && $0.matches(sha) }))
        try store.detach(card.id,project:false)
        let reopened = Workspace(directory:root,seed:false)
        let removed = try reopened.trashItems()
        precondition(removed.map(\.id) == [card.id])
        let copy = try reopened.restoreCopy(card.id,into:p.id)
        precondition(copy.id != card.id && copy.activity == card.activity && copy.draft == card.draft)
        precondition(copy.ubuntuJob == nil && copy.stage == .inbox && copy.running != true)
        do {
            _ = try reopened.restoreCopy(card.id,into:p.id)
            preconditionFailure("Вторая копия")
        } catch { }
        let last = Workspace(directory:root,seed:false)
        let remaining = try last.trashItems()
        precondition(remaining.isEmpty && last.workingCard(card.id) == nil)
        precondition(last.workingCard(copy.id)?.activity == card.activity)
        print("OK · цели, квитанции, оценка, PR, сайты, Word, оповещения, история, корзина")
    }
}
