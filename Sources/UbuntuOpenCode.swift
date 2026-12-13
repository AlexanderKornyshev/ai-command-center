import SwiftUI
import Foundation

struct UbuntuRequestLimits: Decodable {
    let taskBytes: Int
    let maxCalls: Int?
    var bytes: Int { taskBytes > 0 ? min(taskBytes,16000) : 6000 }
    var ceiling: Int? { maxCalls.flatMap { (1...48).contains($0) ? $0 : nil } }

    func valid(_ text: String) -> Bool {
        if text.isEmpty { return true }
        guard let ceiling, let n = Int(text) else { return false }
        return String(n) == text && (1...ceiling).contains(n)
    }
}

struct UbuntuPreview: Decodable {
    let limits: UbuntuRequestLimits?
    struct Parameters: Decodable {
        let codex_project, codex_model, codex_task: String
        let opencode_reviewer: String?
        let opencode_max_calls: Int?
        let codex_read_only: Bool
    }
    struct Body: Decodable {
        let parameters: Parameters
        let idempotency_key: String
        let opencode_after: String?
    }
    struct Destination: Decodable { let repo, base: String }
    let body: Body
    let dest: Destination?
    let qa: String
    let specialists: Bool
    let after: String?
    let binding: UbuntuScope?
    var params: Parameters { body.parameters }
    var write: Bool { !params.codex_read_only }
}
struct UbuntuSession: Codable, Equatable, Identifiable {
    let id, role, model: String
    var state: String
    let report: String?
}
enum OpenCodeVerdict {
    static func title(_ code: String) -> String {
        switch code {
        case "ACCEPT": return L("Принято проверяющим") + " (ACCEPT)"
        case "REPAIR": return L("Нужна доработка") + " (REPAIR)"
        case "BLOCK": return L("Отклонено проверяющим") + " (BLOCK)"
        default: return L("Нет вердикта")
        }
    }
    static func hint(_ code: String) -> String {
        switch code {
        case "ACCEPT": return L("Правки сохранены отдельно. Можно продолжить в этом чате. Перед слиянием проверьте файлы и тесты.")
        case "REPAIR": return L("Откройте отчёт независимого проверяющего и поручите исправления. Ветку пока не сливайте.")
        case "BLOCK": return L("Прочитайте причину в отчёте проверяющего. Ветку не сливайте, уточните задачу.")
        default: return L("Откройте отчёты ролей и проверьте, сохранён ли коммит. Не запускайте копию задания.")
        }
    }
}

struct CallEstimate: Equatable {
    let count, median, maximum: Int

    init?(_ cards: [Card], for preview: UbuntuPreview) {
        var seen = Set<String>(), calls: [Int] = []
        for card in cards {
            for event in card.activity {
                guard let job = event.ubuntuReceipt, let id = job.id, job.state == "completed",
                      let previous = job.preview, previous.params.codex_project == preview.params.codex_project,
                      previous.write == preview.write, let proof = job.proof, proof.confirmed(previous),
                      let n = proof.calls, n >= 0, seen.insert(id).inserted else { continue }
                calls.append(n)
            }
        }
        guard !calls.isEmpty else { return nil }
        calls.sort()
        count = calls.count
        median = calls[count / 2]
        maximum = calls[count - 1]
    }
}

struct UbuntuProof: Codable, Equatable {
    let children, completed, calls: Int?
    let receipt, commit, tree, reviewer, verdict, branch, repo: String?
    let reports: [String:String]?

    func confirmed(_ preview: UbuntuPreview) -> Bool {
        if preview.write {
            return repo == preview.dest?.repo && ubuntuHex(commit,40) && ubuntuHex(tree,40)
                && ubuntuHex(reviewer,64) && ["ACCEPT","REPAIR","BLOCK"].contains(verdict ?? "")
        }
        return (children ?? 0) >= 2 && completed == children && receipt?.hasPrefix("codex_subagents:v1;s=VERIFIED;p=opencode;") == true
    }
    var title: String {
        if let commit, let verdict { return String(commit.prefix(10)) + " · " + OpenCodeVerdict.title(verdict) }
        return "Job Manager подтвердил завершение дочерних сессий · \(completed ?? 0) из \(children ?? 0)"
    }
}
private func ubuntuHex(_ value: String?, _ length: Int) -> Bool {
    guard let value, value.utf8.count == length else { return false }
    return value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
}

struct UbuntuJob: Codable, Equatable {
    private(set) var previewData: Data
    var originalMessage: String?
    var jevRequested: Bool
    var id: String?
    var state = "creating"
    var jev: String?
    var sessions: [UbuntuSession] = []
    var proof: UbuntuProof?
    var reason: String?
    var error: String?
    var missing = false

    // A resumed job must retain the exact approved body, including any budget.
    mutating func setCallLimit(_ value: Int) throws {
        guard id == nil, state == "creating", let p = preview,
              p.params.opencode_max_calls == nil, p.limits?.valid(String(value)) == true,
              var root = try JSONSerialization.jsonObject(with:previewData) as? [String:Any],
              var body = root["body"] as? [String:Any],
              var params = body["parameters"] as? [String:Any] else {
            throw BuroError(L("Проверьте лимит вызовов Anthropic."))
        }
        params["opencode_max_calls"] = value
        body["parameters"] = params
        root["body"] = body
        previewData = try JSONSerialization.data(withJSONObject:root)
    }

    var preview: UbuntuPreview? { try? JSONDecoder().decode(UbuntuPreview.self,from:previewData) }
    var terminal: Bool { ["completed","failed","cancelled"].contains(state) }
    var stage: Stage { terminal ? .review : (["assigned","running","cancelling"].contains(state) ? .active : .queued) }
    var title: String { Self.states[state] ?? state }
    static let states = ["waiting_confirmation":"Нужно подтверждение","waiting":"В очереди","creating":"Отправка",
        "assigned":"Назначено","running":"В работе","retrying":"Ожидание","cancelling":"Запрошена отмена",
        "completed":"Завершено","failed":"Ошибка","cancelled":"Отменено","interrupted":"Прервано","unknown":"Нет данных"]
    var advice: String {
        switch jev {
        case "none": return "Дополнительная роль не требуется"
        case "unavailable": return "Рекомендация недоступна"
        case "missing_key": return "Нет ключа TypeSafe на Ubuntu"
        case "research-analyst", "release-auditor", "fact-checker": return "Рекомендована роль " + (jev ?? "")
        default: return terminal ? "Нет подтверждённого ответа Jev" : "Ведущий может запросить рекомендацию"
        }
    }
}
private struct UbuntuStatus: Decodable {
    let id, state, jev, answer, reason, error: String?
    let sessions: [UbuntuSession]?
    let proof: UbuntuProof?
    let missing: Bool?
}
private struct UbuntuModels: Decodable {
    let limits: UbuntuRequestLimits?
    struct Catalog: Decodable { let engineers, reviewers: [String] }
    let catalog: Catalog?
    let models: [String:String]
    let projects: [String]
    let specialists: Bool
    let chains: Bool?
    struct Step: Decodable, Identifiable { let id, project, created: String }
    let steps: [Step]?
}

// The desk observes already-submitted jobs. No wake-up path calls start or confirm.
@MainActor enum UbuntuCalls {
    static var busy = Set<UUID>()

    static func load(_ request: [String:Any]) async throws -> Data {
        let data = try JSONSerialization.data(withJSONObject:request)
        let response = try await UbuntuTransport.request(data,development:request["action"] as? String == "development")
        if let object = try JSONSerialization.jsonObject(with:response) as? [String:Any],
           let error = object["error"] as? String, !error.isEmpty, object["missing"] as? Bool != true {
            throw BuroError(error)
        }
        return response
    }

    static func update(_ action: String, store: Workspace, id: UUID, expected: UbuntuJob) async {
        guard store.workingCard(id)?.ubuntuJob == expected, busy.insert(id).inserted else { return }
        defer { busy.remove(id) }
        var job = expected
        var answer = ""
        do {
            guard let p = job.preview else { throw BuroError("Не удалось прочитать параметры запуска.") }
            var request: [String:Any] = ["action":action,"preview":try JSONSerialization.jsonObject(with:job.previewData)]
            if let known = job.id { request["id"] = known }
            if action == "start" || action == "confirm" {
                request["jev"] = job.jevRequested
                if let dest = p.dest { request["publish"] = dest.repo }
            }
            let data = try await load(request)
            let v = try JSONDecoder().decode(UbuntuStatus.self,from:data)
            job.missing = action == "observe" && job.id == nil && v.missing == true
            if job.missing { throw BuroError("Job Manager не нашёл задание по ключу.") }
            guard let sid = v.id, ubuntuHex(sid,32), job.id == nil || sid == job.id, let state = v.state else {
                throw BuroError("Не удалось подтвердить номер или состояние задания.")
            }
            job.id = sid
            job.state = state
            job.error = nil
            job.reason = v.reason
            if let jev = v.jev, !jev.isEmpty { job.jev = jev }
            for session in v.sessions ?? [] {
                if let i = job.sessions.firstIndex(where:{$0.id == session.id}) {
                    job.sessions[i] = session
                } else { job.sessions.append(session) }
            }
            if job.terminal {
                for i in job.sessions.indices where job.sessions[i].state == "running" { job.sessions[i].state = "unknown" }
                if state == "completed", let text = v.answer, !text.trim.isEmpty, let proof = v.proof, proof.confirmed(p) {
                    answer = text
                    job.proof = proof
                } else if (job.reason ?? "").isEmpty { job.reason = "Нет подтверждённого результата." }
            }
        } catch {
            job.error = error.localizedDescription
        }
        guard job != expected, store.workingCard(id)?.ubuntuJob == expected else { return }
        store.edit(id) { c in
            c.stage = job.stage
            if !job.terminal { c.ubuntuJob = job; return }
            c.ubuntuJob = nil
            guard !c.activity.contains(where:{$0.ubuntuReceipt?.id == job.id}) else { return }
            let p = job.preview
            let text = job.originalMessage ?? p?.params.codex_task ?? ""
            c.activity.append(Activity(label:"Поручение",text:text))
            let summary: String
            if let proof = job.proof {
                summary = answer + "\n\n" + proof.title
                if c.draft.trim == text { c.draft = ""; c.ubuntuSource = nil }
                if job.preview?.write == true { c.ubuntuParent = nil }
            } else {
                summary = "OpenCode · " + job.title + " · " + (job.reason ?? "")
                    + (p?.write == true ? "\nПроверьте ветку перед повторным запуском." : "")
            }
            let result = summary + "\nUbuntu · \(job.id ?? "") · отчёты в истории карточки"
            var entry = Activity(label:job.proof == nil ? "Ошибка запуска" : "OpenCode",text:result)
            entry.ubuntuReceipt = job
            entry.requestedModel = p?.params.codex_model
            entry.authorName = "Ubuntu"
            c.activity.append(entry)
            c.unreadResultID = entry.id
            c.lastRunSucceeded = job.proof != nil && (job.proof?.verdict ?? "ACCEPT") == "ACCEPT"
        }
    }
}

// Display only. The original receipt, transcript and input to future jobs stay intact.
extension UbuntuJob {
    var chatSteps: [String] {
        let names = ["chief-reviewer":"Ведущий", "project-scout":"Анализ проекта",
                     "code-builder":"Разработчик", "independent-qa":"Независимая проверка",
                     "research-analyst":"Исследование", "fact-checker":"Проверка фактов",
                     "release-auditor":"Проверка выпуска"]
        func line(_ role: String, _ detail: String) -> String {
            let first = detail.components(separatedBy:"\n\n").first ?? detail
            let text = first.split(whereSeparator:\.isWhitespace).joined(separator:" ")
            return (names[role] ?? role) + " · " + String(text.prefix(215)) + (text.count > 215 || first != detail ? "…" : "")
        }
        var steps = sessions.compactMap { s -> String? in
            if s.state == "completed", var report = s.report?.trim, !report.isEmpty {
                if s.role == "chief-reviewer", proof?.receipt != nil { return nil }
                if s.role == "independent-qa", s.id == proof?.reviewer, let verdict = proof?.verdict {
                    if verdict == "ACCEPT", report.wholeMatch(of:/ACCEPT\s+Diff matches the request\.(?:\s+Diff lines: [\d ,–-]+)?/) != nil {
                        report = "Изменения соответствуют заданию."
                    } else if report.hasPrefix(verdict + "\n") {
                        report = String(report.dropFirst(verdict.count)).trim
                    }
                }
                return line(s.role,report)
            }
            if terminal && s.state == "running" { return line(s.role,"Итог не получен") }
            return line(s.role,s.state == "completed" ? "Работа завершена, отчёт не передан" : Self.states[s.state] ?? "Нет данных")
        }
        if let reports = proof?.reports {
            for role in reports.keys.sorted() where !sessions.contains(where:{ $0.role == role && $0.report != nil }) {
                if let text = reports[role], !text.trim.isEmpty { steps.append(line(role,text)) }
            }
        }
        return steps
    }

    func chatText(_ original: String) -> String {
        let result: String
        if let proof, let preview, proof.confirmed(preview), let verdict = proof.verdict, preview.write {
            result = OpenCodeVerdict.title(verdict) + ". " + OpenCodeVerdict.hint(verdict)
        } else if let proof, proof.receipt != nil {
            // Older clients saved a technical footer after the read-only answer.
            let footer = "\n\n" + proof.title + "\nUbuntu · " + (id ?? "") + " · отчёты в истории карточки"
            result = original.hasSuffix(footer) ? String(original.dropLast(footer.count)) : original
        } else {
            result = original
        }
        return ([result] + chatSteps).joined(separator:"\n\n")
    }
}

struct UbuntuObserver: View {
    @ObservedObject var store: Workspace
    let card: Card
    var body: some View {
        if card.ubuntuJob != nil {
            Color.clear.frame(height:0).task(id:card.id) {
                while let job = store.workingCard(card.id)?.ubuntuJob, !Task.isCancelled {
                    if !job.missing { await UbuntuCalls.update("observe",store:store,id:card.id,expected:job) }
                    do { try await Task.sleep(nanoseconds:job.error == nil ? 4_000_000_000 : 25_000_000_000) }
                    catch { return }
                }
            }
        }
    }
}

struct UbuntuSessions: View {
    let job: UbuntuJob
    private func detail(_ caption: String, _ value: String?) -> some View {
        Text(caption + " · " + (value ?? "нет данных")).font(.callout).textSelection(.enabled)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            Text(job.title).font(.headline)
            if let id = job.id { detail("Задание",id) }
            if let p = job.preview {
                detail(p.params.codex_project,p.params.codex_model + " · проверка " + p.qa)
                if let after = p.after, !after.isEmpty { detail("После ACCEPT",after) }
                DisclosureGroup("Текст задания") { Text(p.params.codex_task).textSelection(.enabled) }
            }
            if let reason = job.reason, !reason.isEmpty { Text(reason).foregroundStyle(.orange).textSelection(.enabled) }
            if let error = job.error {
                Text(error + " Показаны последние известные сведения.").foregroundStyle(.orange).textSelection(.enabled)
            }
            if let proof = job.proof {
                if let verdict = proof.verdict {
                    Text(L("Что дальше") + " · " + OpenCodeVerdict.hint(verdict)).font(.callout)
                }
                DisclosureGroup(proof.title) {
                    if proof.commit != nil {
                        detail("Репозиторий",proof.repo)
                        detail("Ветка",proof.branch)
                        detail("Коммит",proof.commit)
                        detail("Дерево",proof.tree)
                        detail("Хеш проверяющего",proof.reviewer)
                    } else { detail("Подтверждение",proof.receipt) }
                    if let n = proof.calls { detail("Основные вызовы Anthropic",String(n)) }
                }
            }
            if job.jevRequested || job.jev != nil { detail("Jev",job.advice) }
            if job.sessions.isEmpty { Text("Нет данных об отдельных сессиях.").foregroundStyle(.secondary) }
            else {
                Text("Сессии OpenCode · \(job.sessions.count)").font(.headline)
                ForEach(Array(job.sessions.enumerated()),id:\.element.id) { item in
                    sessionRow(item.element,number:item.offset+1)
                }
                Text("Отчёты могут быть сокращены. Подтверждение результата выдаёт Job Manager отдельно.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let reports = job.proof?.reports {
                ForEach(reports.keys.sorted(),id:\.self) { role in
                    if !job.sessions.contains(where:{$0.role == role && $0.report != nil}) {
                        DisclosureGroup("Отчёт без ID · \(role)") { Text(reports[role] ?? "").textSelection(.enabled) }
                    }
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func sessionRow(_ s: UbuntuSession, number: Int) -> some View {
        DisclosureGroup {
            detail("Хеш сессии",s.id)
            if s.id == job.proof?.reviewer { detail("Проверка коммита",job.proof?.verdict) }
            Text(s.report ?? "Отдельный отчёт не передан.").textSelection(.enabled)
        } label: {
            HStack {
                Text("\(number)").foregroundStyle(Color.pine)
                VStack(alignment:.leading) {
                    Text(s.role).fontWeight(.semibold)
                    Text(s.model).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(UbuntuJob.states[s.state] ?? "Нет данных")
                    .foregroundStyle(s.state == "completed" ? Color.pine : (s.state == "failed" ? Color.orange : Color.muted))
            }
        }.padding(9).overlay(RoundedRectangle(cornerRadius:8).stroke(Color.hairline))
    }
}

private struct UbuntuConsent: Identifiable {
    let id = UUID()
    let job: UbuntuJob
    let resume: Bool
}

struct UbuntuCardPanel: View {
    @ObservedObject var store: Workspace
    @ObservedObject var agents: Agents
    let card: Card
    let projectName: String
    @Binding var draft: String
    @ViewState private var settings: UbuntuModels?
    @ViewState private var project = ""
    @ViewState private var reviewer = ""
    @ViewState private var model = ""
    @ViewState private var write = false
    @ViewState private var after = ""
    @ViewState private var loading = false
    @ViewState private var issue = ""
    @ViewState private var consent: UbuntuConsent?
    @ViewState private var cancelJob: UbuntuJob?
    @ViewState private var development = false
    @ViewState private var showModels = false
    @ViewState private var editor = MessageEditor.Handle()
    @ObservedObject private var templates = QuickReplies.shared

    private var reviewers: [String] {
        guard let catalog = settings?.catalog, catalog.engineers.contains(model) else { return [] }
        return catalog.reviewers
    }
    private var selectedQA: String? {
        reviewer.isEmpty ? settings?.models[model] : (reviewers.contains(reviewer) ? reviewer : nil)
    }
    private var models: [String] {
        guard let settings else { return [] }
        return Set(Array(settings.models.keys) + (settings.catalog?.engineers ?? [])).filter { !write || $0 != "gpt-6-luna" }.sorted()
    }
    private var predecessor: String { write && settings?.chains == true ? after.trim : "" }
    private var localBusy: Bool {
        agents.scheduled(card.id) || card.stage == .awaitingAnswer || store.draftImports[card.id] != nil
    }
    private var taskLimit: Int { settings?.limits?.bytes ?? 6000 }
    private var chatRequest: CardChatRequest { card.ubuntuRequest(draft, limit:taskLimit) }
    private var canPreview: Bool {
        !localBusy && !draft.trim.isEmpty && chatRequest.text.utf8.count <= taskLimit && models.contains(model) && selectedQA != nil
            && settings?.projects.contains(project) == true && (predecessor.isEmpty || ubuntuHex(predecessor,32))
    }
    private func resetModel() {
        if !model.isEmpty && !(write && model == "gpt-6-luna") { return }
        let preferred = write ? "gpt-6.1-terra" : "gpt-6-luna"
        model = models.contains(preferred) ? preferred : (models.first ?? "")
    }
    private func refresh() async {
        guard !loading else { return }
        loading = true; issue = ""
        defer { loading = false }
        do {
            let data = try await UbuntuCalls.load(["action":"models"])
            let found = try JSONDecoder().decode(UbuntuModels.self,from:data)
            settings = found
            if !found.projects.contains(project) {
                let initial = card.ubuntuProject ?? card.ubuntuPlan?.scope?.project ?? card.ubuntuSource?.project ?? projectName
                project = found.projects.contains(initial) ? initial : ""
                after = ""
            }
            resetModel()
        } catch { settings = nil; issue = error.localizedDescription }
    }
    private func prepare() async {
        guard canPreview, !loading else { return }
        loading = true; issue = ""
        defer { loading = false }
        do {
            let message = draft.trim
            let packet = chatRequest.text
            var request: [String:Any] = ["action":"preview","model":model,"project":project,"task":packet,"write":write]
            let source = try card.ubuntuBinding(project,write,predecessor)
            if let source { request["source"] = source.json }
            if !reviewer.isEmpty { request["reviewer"] = reviewer }
            if !predecessor.isEmpty { request["after"] = predecessor }
            let data = try await UbuntuCalls.load(request)
            let job = UbuntuJob(previewData:data,originalMessage:message,jevRequested:false)
            guard let p = job.preview, p.params.codex_project == project, p.params.codex_model == model,
                  p.params.opencode_max_calls == nil, p.qa == selectedQA, (p.params.opencode_reviewer ?? "") == reviewer, p.params.codex_task == packet, chatRequest.text == packet, draft.trim == message,
                  p.write == write, write == (p.dest != nil), (p.after ?? "") == predecessor,
                  p.binding == (write ? source : nil),
                  (p.body.opencode_after ?? "") == predecessor else {
                throw BuroError("Параметры задания изменились. Обновите список и проверьте запрос заново.")
            }
            consent = UbuntuConsent(job:job,resume:false)
        } catch { issue = error.localizedDescription }
    }
    private func send(_ choice: UbuntuConsent, jev: Bool, maxCalls: Int?) async {
        guard let current = store.workingCard(card.id), let p = choice.job.preview, !UbuntuCalls.busy.contains(card.id) else {
            issue = "Дождитесь ответа контроллера и повторите проверку."
            return
        }
        var job = choice.job
        if choice.resume {
            guard let pending = current.ubuntuJob, pending.previewData == job.previewData, pending.id == job.id,
                  pending.state == "waiting_confirmation" else { issue = "Состояние задания изменилось."; return }
            job = pending
        } else {
            guard !localBusy, current.ubuntuJob == nil, current.draft.trim == job.originalMessage,
                  current.ubuntuRequest(current.draft,limit:taskLimit).text == p.params.codex_task,
                  current.ubuntuPlan == card.ubuntuPlan, current.ubuntuSource == card.ubuntuSource,
                  p.params.codex_project == project, p.write == write, (p.after ?? "") == predecessor,
                  current.project == card.project, current.stage != .awaitingAnswer else {
                issue = "Карточка изменилась. Проверьте задание заново."
                return
            }
        }
        if !choice.resume, let maxCalls {
            do { try job.setCallLimit(maxCalls) }
            catch { issue = error.localizedDescription; return }
        }
        job.jevRequested = jev
        guard store.edit(card.id, { $0.ubuntuJob = job; $0.stage = job.stage }) else { return }
        issue = ""; write = false; after = ""
        await UbuntuCalls.update(choice.resume ? "confirm" : "start",store:store,id:card.id,expected:job)
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                Label("OpenCode · Ubuntu",systemImage:"desktopcomputer").font(.headline)
                if let job = card.ubuntuJob { pending(job) }
                else { composer.task(id:card.id) {
                    while !Task.isCancelled {
                        await refresh()
                        try? await Task.sleep(nanoseconds:300_000_000_000)
                    }
                } }
                if !issue.isEmpty { Text(issue).foregroundStyle(.orange).textSelection(.enabled) }
                history
            }.padding(14).frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.panel,in:RoundedRectangle(cornerRadius:11))
        .sheet(isPresented:$development) {
            UbuntuDevelopment(store:store,card:card,project:project,after:predecessor,draft:$draft,taskLimit:taskLimit)
                .id(card.id)
        }
        .sheet(item:$consent) { choice in
            if let p = choice.job.preview {
                UbuntuConsentView(preview:p,resume:choice.resume,accept:{ jev, cap in Task { await send(choice,jev:jev,maxCalls:cap) } }).id(choice.id)
            }
        }
        .environmentObject(store)
        .alert("Запросить отмену в Job Manager?",isPresented:Binding(get:{cancelJob != nil},set:{if !$0 {cancelJob = nil}}),presenting:cancelJob) { job in
            Button("Запросить отмену",role:.destructive) { perform("cancel",job) }
            Button("Назад",role:.cancel) {}
        } message: { _ in Text("Уже выполненные вызовы API могут быть платными.") }
    }
    private func perform(_ action: String, _ job: UbuntuJob) {
        guard let current = store.workingCard(card.id)?.ubuntuJob, current.previewData == job.previewData,
              !UbuntuCalls.busy.contains(card.id) else { issue = "Дождитесь обновления и повторите действие."; return }
        issue = ""
        Task { await UbuntuCalls.update(action,store:store,id:card.id,expected:current) }
    }
    private func pending(_ job: UbuntuJob) -> some View {
        VStack(alignment:.leading,spacing:10) {
            DisclosureGroup("Сведения о задании и отчёты") { UbuntuSessions(job:job) }
            if let error = job.error { Text(error).foregroundStyle(.orange) }
            Text("Состояние обновляется, пока открыт Центр задач. Выполнение продолжается на Ubuntu.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Обновить") { perform("observe",job) }
                if job.id != nil { Button("Запросить отмену") { cancelJob = job } }
            }
            if job.state == "waiting_confirmation" {
                Button("Проверить и подтвердить") { consent = UbuntuConsent(job:job,resume:true) }
            }
            if job.missing {
                Button("Вернуться к черновику") {
                    guard !UbuntuCalls.busy.contains(card.id), store.workingCard(card.id)?.ubuntuJob == job else { return }
                    store.edit(card.id) { $0.ubuntuJob = nil; $0.stage = .inbox }
                }
            }
        }
    }
    private var acceptedStep: UbuntuJob? {
        guard settings?.chains == true, card.ubuntuJob == nil, !localBusy,
              let job = card.visibleActivity.reversed().compactMap({ $0.ubuntuReceipt }).first,
              let preview = job.preview, let proof = job.proof, job.state == "completed",
              preview.write, proof.verdict == "ACCEPT", proof.confirmed(preview), ubuntuHex(job.id,32),
              settings?.projects.contains(preview.params.codex_project) == true else { return nil }
        return job
    }
    private var history: some View {
        ForEach(Array(card.visibleActivity.reversed())) { entry in
            if let job = entry.ubuntuReceipt {
                Divider()
                DisclosureGroup(entry.date.formatted(date:.abbreviated,time:.shortened) + " · " + (job.proof?.title ?? "Без подтверждения")) {
                    UbuntuSessions(job:job)
                }
            }
        }
    }
    private var modelOptions: some View {
        DisclosureGroup(isExpanded:$showModels) {
            Picker("Исполнитель",selection:$model) {
                if models.isEmpty { Text("Нет доступных моделей").tag("") }
                ForEach(models,id:\.self) { Text($0).tag($0) }
                if !model.isEmpty && !models.contains(model) { Text(model + " · недоступна").tag(model) }
            }
            if !reviewers.isEmpty || !reviewer.isEmpty {
                Picker("Claude для ревью",selection:$reviewer) {
                    Text(settings?.models[model].map { "Авто · " + $0 } ?? "Выберите Claude").tag("")
                    ForEach(reviewers,id:\.self) { Text($0).tag($0) }
                    if !reviewer.isEmpty && !reviewers.contains(reviewer) { Text(reviewer + " · недоступна").tag(reviewer) }
                }
            } else if let qa = selectedQA { Text("Независимая проверка · " + qa).foregroundStyle(.secondary) }
            if write, settings?.chains == true {
                HStack {
                    Menu("После задачи…") {
                        Button("Самостоятельное задание") { after = "" }
                        ForEach((settings?.steps ?? []).filter { $0.project == project }) { step in
                            Button(step.created + " · " + String(step.id.prefix(8))) { after = step.id }
                        }
                    }.fixedSize()
                    TextField("ID предыдущего задания, если нужно",text:$after)
                }
            }
        } label: {
            let who = models.contains(model) ? model : "Выберите исполнителя"
            Text("Модели · " + who + " → " + (selectedQA ?? "Выберите Claude"))
                .foregroundStyle(selectedQA == nil || !models.contains(model) ? Color.orange : Color.primary)
                .font(.callout).fixedSize(horizontal:false,vertical:true)
        }
    }
    private var composer: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                if let settings {
                    Picker("Проект",selection:Binding(get:{ project },set:{ value in
                        if value != project { after = "" }
                        project = value
                    })) {
                        Text("Выберите проект").tag("")
                        ForEach(settings.projects,id:\.self) { Text($0).tag($0) }
                    }
                }
                Button("Обновить") { Task { await refresh() } }
                Button(card.ubuntuPlan?.scope == nil ? "Разработка" : "Разработка · план ✓") { development = true }
                    .disabled(project.isEmpty || localBusy)
                if loading { ProgressView().controlSize(.small) }
            }
            Picker("Доступ",selection:$write) {
                Text("Только чтение").tag(false)
                Text("Правки в ветке GitHub без слияния").tag(true)
            }.onChange(of:write) { _,active in
                if !active { after = "" }
                else if after.isEmpty { after = card.ubuntuParent ?? "" }
                resetModel()
            }
            if let job = acceptedStep, let id = job.id, predecessor != id {
                Button(L("Продолжить правки в этом чате")) {
                    guard let prior = job.preview, id == acceptedStep?.id else { return }
                    project = prior.params.codex_project
                    write = true
                    after = id
                    resetModel()
                }
            }
            modelOptions
            if !predecessor.isEmpty {
                Text(ubuntuHex(predecessor,32) ? "После принятия правок по заданию " + String(predecessor.prefix(8)) : "В «Моделях» укажите ID задания Ubuntu из 32 символов.").font(.caption)
            }
            MessageEditor(text:$draft,handle:editor,lines:3...7)
                .fixedSize(horizontal:false,vertical:true).padding(8)
                .overlay(RoundedRectangle(cornerRadius:8).stroke(Color.hairline))
                .onChange(of:draft) { _,text in
                    if text.isEmpty && card.ubuntuSource != nil { store.edit(card.id) { $0.ubuntuSource = nil } }
                    if text == "@", !project.isEmpty, !localBusy { draft = ""; development = true }
                }
            HStack {
                if !templates.items.isEmpty {
                    Menu("Шаблоны") {
                        ForEach(templates.items) { item in
                            Button(item.title) { editor.insert(item.text) }.help(item.text)
                        }
                    }.fixedSize()
                }
                Text("\(chatRequest.text.utf8.count) из \(taskLimit) байт" + (chatRequest.shortened ? " · история сокращена" : "")).font(.caption)
                Spacer()
                Button("Проверить перед запуском") { Task { await prepare() } }
                    .buttonStyle(SolidButton()).disabled(!canPreview)
            }
            Text((chatRequest.hasContext ? "С историей чата. " : "") + "Возможна оплата API. Перед отправкой откроется предпросмотр.")
                .font(.caption).foregroundStyle(.secondary)
            if chatRequest.text.utf8.count > taskLimit { Text("Сократите новое поручение до доступного объёма.").foregroundStyle(.orange) }
            if !(card.draftDocuments ?? []).isEmpty { Text("Вложения Mac не входят в запрос. Вставьте нужную выдержку в сообщение.").font(.caption) }
            if localBusy { Text("Сначала завершите локальную задачу этой карточки.").foregroundStyle(.orange) }
        }.disabled(loading)
    }
}

private struct UbuntuConsentView: View {
    let preview: UbuntuPreview
    let resume: Bool
    let accept: (Bool,Int?) -> Void
    @ViewState private var budget = ""
    private var validBudget: Bool { budget.isEmpty || preview.limits?.valid(budget) == true }
    @Environment(\.dismiss) private var dismiss
    @ViewState private var paid = false
    @EnvironmentObject private var store: Workspace
    @ViewState private var estimate: CallEstimate?
    @ViewState private var remember = false
    private var preference: String { "acc.readConsent." + preview.params.codex_project }
    @ViewState private var publish = false
    @ViewState private var jev = false
    @ViewState private var submitted = false

    private var permitted: Bool { paid && !submitted && (!preview.write || (publish && preview.dest != nil)) }
    private var details: some View {
        VStack(alignment:.leading,spacing:12) {
            Text(preview.params.codex_model + " · независимая проверка " + preview.qa)
            Text("Весь запрос · \(preview.params.codex_task.utf8.count) байт").foregroundStyle(.secondary)
            ScrollView {
                Text(preview.params.codex_task).textSelection(.enabled).font(.system(.callout,design:.monospaced))
                    .padding(10).frame(maxWidth:.infinity,alignment:.leading)
            }.frame(height:145).background(Color.panel,in:RoundedRectangle(cornerRadius:8))
            if let estimate {
                Text(L("По %d прошлым заданиям проекта. Вызовы Anthropic, медиана %d, максимум %d. Точную сумму смотрите у провайдера.",estimate.count,estimate.median,estimate.maximum)).font(.caption)
            } else {
                Text(L("Оценки пока нет. В этом проекте ещё не было таких заданий с данными о вызовах.")).font(.caption)
            }
            if let dest = preview.dest {
                if let after = preview.after, !after.isEmpty {
                    Text("После ACCEPT задания \(after) Job Manager запустит эту задачу с проверенного коммита.").textSelection(.enabled)
                } else {
                    Text("Основа · ветка \(dest.base) на GitHub, без локальных правок.")
                }
                Toggle("Разрешаю изменить файлы и автоматически опубликовать новую ветку в github.com/\(dest.repo), даже при замечаниях проверяющего. Слияния не будет.",isOn:$publish)
            } else {
                Text("Только чтение. Файлы проекта не изменятся.")
                Toggle(L("Для чтения в проекте %@ сразу отмечать согласие",preview.params.codex_project),isOn:$remember)
                    .onChange(of:remember) { _,next in
                        guard !preview.write else { return }
                        UserDefaults.standard.set(next,forKey:preference)
                        paid = next
                    }
            }
            if preview.specialists {
                Toggle("Разрешаю ведущему один раз запросить рекомендацию Jev для этого задания. TypeSafe получит весь запрос выше. Возможна оплата. Роль выбирает ведущий. После перезапуска контроллера разрешение утратит силу.",isOn:$jev)
                Text("Ключ Jev настраивается только в клиенте Ubuntu.").font(.caption).foregroundStyle(.secondary)
            }
            if resume {
                if let cap = preview.params.opencode_max_calls {
                    Text(L("Максимум вызовов Anthropic") + " · \(cap)")
                }
            } else if let cap = preview.limits?.ceiling {
                HStack {
                    Text(L("Максимум вызовов Anthropic"))
                    TextField("1–\(cap)", text:$budget).frame(width:85)
                }
                if validBudget {
                    Text(L("Пустое поле сохраняет обычные лимиты. Введённый предел включает служебные вызовы и может остановить ревью.")).font(.caption)
                } else {
                    Text(L("Проверьте лимит вызовов Anthropic.")).foregroundStyle(.orange)
                }
            }
            Toggle("Разрешаю один запуск с возможной оплатой API, включая Anthropic. Сумма заранее неизвестна.",isOn:$paid)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("OpenCode · Ubuntu · " + preview.params.codex_project).font(.title2.weight(.semibold))
            ScrollView { details }.frame(height:430)
            HStack {
                Button("Назад") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(preview.write ? "Запустить с публикацией" : "Запустить один раз") {
                    guard permitted && validBudget else { return }
                    submitted = true
                    accept(jev,Int(budget))
                    dismiss()
                }.buttonStyle(SolidButton()).disabled(!permitted || !validBudget)
            }
        }.toggleStyle(.checkbox).padding(20).frame(width:545)
        .onAppear {
            estimate = CallEstimate(store.statisticsBoard().cards,for:preview)
            guard !preview.write, preview.dest == nil else { return }
            remember = UserDefaults.standard.bool(forKey:preference)
            paid = remember
        }
    }
}
