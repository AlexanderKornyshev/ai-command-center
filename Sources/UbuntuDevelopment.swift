import SwiftUI
import AppKit

struct UbuntuScope: Codable, Equatable {
    let project, repo, base, sha, after: String
    var json: [String:String] { ["project":project,"repo":repo,"base":base,"sha":sha,"after":after] }
    var title: String { repo + " · " + (after.isEmpty ? base : "после ACCEPT") + " · " + sha.prefix(12) }
}

struct UbuntuPlan: Codable, Equatable {
    let text: String
    let scope: UbuntuScope?
}

extension Card {
    func ubuntuRequest(_ original: String, limit: Int = 6000) -> CardChatRequest {
        var message = original
        if let plan = ubuntuPlan, let s = plan.scope {
            message = "Согласованный план · \(s.repo) · \(s.sha)\n\(plan.text)\n\n" + original
        }
        // Include the reporting preference in both the exact preview and the
        // confirmation check. A full-size user message always takes priority.
        let guide = "Ведущий, передай каждой роли и соблюдай сам: в начале отчёта кратко и простыми словами по-русски объясни, что выяснил или изменил, что проверил и что осталось. Сохрани обязательный формат вердикта, язык файлов и цитат.\n\n"
        if !message.trim.isEmpty, (guide + message.trim).utf8.count <= limit {
            let guided = CardChatRequest(card:self,message:guide + message.trim,limit:limit)
            if guided.text.utf8.count <= limit { return guided }
        }
        return CardChatRequest(card:self,message:message,limit:limit)
    }

    func ubuntuBinding(_ project:String, _ write:Bool, _ after:String) throws -> UbuntuScope? {
        let sources = [ubuntuSource,ubuntuPlan?.scope].compactMap { $0 }
        if sources.contains(where: { $0.project != project }) {
            throw BuroError("План или файлы относятся к другому проекту.")
        }
        guard write else { return nil }
        if let parent = ubuntuParent, parent != after || ubuntuProject != project {
            throw BuroError("В этой карточке выберите исходный проект и шаг после ACCEPT.")
        }
        if let plan = ubuntuPlan, plan.scope == nil {
            throw BuroError("Согласуйте план или уберите черновик.")
        }
        if sources.contains(where: { $0.after != after || $0 != sources.first }) {
            throw BuroError("Сверьте исходную версию плана и фрагментов.")
        }
        return sources.first
    }
}

private struct DevRevision: Codable, Identifiable {
    let project, job, commit, tree, verdict: String
    var id: String { job }
    var params: [String:Any] { ["project":project,"job":job,"commit":commit,"tree":tree] }
}

private struct DevResults: Decodable {
    struct Changed: Decodable { let path, patch: String; let added, deleted: Int }
    struct Pull: Decodable { let number: Int; let state: String; let existed: Bool? }
    struct Checks: Decodable {
        struct Item: Decodable { let name, state: String; let notes: [String]? }
        let items: [Item]
        let failed: [String]
        let state: String
    }
    let repo, sha: String
    let head: String?
    let pr: Pull?
    let truncated: Bool?
    let files: [Changed]
    let ci: Checks
}

private struct CreatedPull: Decodable {
    let repo: String
    let pr: DevResults.Pull
}

enum PullTarget {
    static func link(_ repo: String, _ number: Int) -> URL? {
        guard number > 0, repo.range(of:#"^[A-Za-z0-9_-]+/[A-Za-z0-9_][A-Za-z0-9_.-]*$"#,options:.regularExpression) != nil else { return nil }
        return URL(string:"https://github.com/" + repo + "/pull/" + String(number))
    }
    static func allowed(_ verdict: String, commit: String, sha: String, head: String?) -> Bool {
        ["ACCEPT","REPAIR"].contains(verdict) && commit == sha && sha == head
            && sha.range(of:#"^[0-9a-f]{40}$"#,options:.regularExpression) != nil
    }
}

private struct DevResponse: Decodable {
    struct Artifact: Decodable, Identifiable { let id: Int; let name: String }
    struct Screenshot: Decodable { let name, src: String }
    let scope: UbuntuScope?
    let files: [String]?
    let partial: Bool?
    let text: String?
    let items: [Artifact]?
    let images: [Screenshot]?
    let write: Bool?
    let revisions: [DevRevision]?
}

struct UbuntuDevelopment: View {
    @ObservedObject var store: Workspace
    let card: Card
    let project, after: String
    @Binding var draft: String
    var taskLimit = 6000
    @Environment(\.dismiss) private var dismiss
    @ViewState private var section = 0
    @ViewState private var query = ""
    @ViewState private var paths: [String] = []
    @ViewState private var partial = false
    @ViewState private var version: UbuntuScope?
    @ViewState private var file = ""
    @ViewState private var lines: [String] = []
    @ViewState private var first = 1
    @ViewState private var last = 1
    @ViewState private var plan = ""
    @ViewState private var checked: UbuntuScope?
    @ViewState private var working = false
    @ViewState private var issue = ""
    @ViewState private var remote: [DevRevision] = []
    @ViewState private var selected: DevRevision?
    @ViewState private var result: DevResults?
    @ViewState private var artifacts: [DevResponse.Artifact] = []
    @ViewState private var pictures: [DevResponse.Screenshot] = []
    @ViewState private var mayWrite: Bool?
    @ViewState private var created = false
    @ViewState private var published: DevResults.Pull?
    @ViewState private var confirmPull = false
    @ViewState private var pullTitle = ""

    private var revisions: [DevRevision] {
        let local = card.visibleActivity.reversed().compactMap { entry -> DevRevision? in
            guard let job = entry.ubuntuReceipt, let id = job.id, let proof = job.proof,
                  let preview = job.preview, let commit = proof.commit, let tree = proof.tree,
                  let verdict = proof.verdict, proof.confirmed(preview) else { return nil }
            return DevRevision(project:preview.params.codex_project,job:id,commit:commit,tree:tree,verdict:verdict)
        }
        return local + remote.filter { r in !local.contains(where:{ $0.id == r.id }) }
    }

    @MainActor private func read(_ op:String, _ args:[String:Any] = [:]) async throws -> Data {
        var q: [String:Any] = ["action":"development","op":op,"project":project,"after":after]
        q.merge(args) { _,r in r }
        return try await UbuntuCalls.load(q)
    }
    @MainActor private func fetch(_ op:String, _ args:[String:Any] = [:]) async throws -> DevResponse {
        let data = try await read(op,args)
        return try JSONDecoder().decode(DevResponse.self,from:data)
    }
    private func run(_ task: @escaping @MainActor () async throws -> Void) {
        guard !working else { return }
        working = true
        issue = ""
        Task { @MainActor in
            defer { working = false }
            do { try await task() }
            catch { issue = error.localizedDescription }
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("Разработка · " + project).font(.headline)
                Spacer()
                if working { ProgressView().controlSize(.small) }
                Button("Закрыть") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Picker("",selection:$section) {
                Text("@ Файл проекта").tag(0)
                Text("План").tag(1)
                Text("Изменения и история").tag(2)
            }.labelsHidden().pickerStyle(.segmented)
            if !issue.isEmpty { Text(issue).foregroundStyle(.orange).textSelection(.enabled) }
            Group {
                if section == 0 { sources }
                else if section == 1 { planning }
                else { history }
            }.disabled(working)
            Spacer(minLength:0)
        }.padding(18).frame(minWidth:610,idealWidth:740,minHeight:520,idealHeight:630)
        .onAppear { plan = card.ubuntuPlan?.text ?? "" }
    }

    private func search() {
        run {
            let data = try await fetch("files",["query":query])
            paths = data.files ?? []
            partial = data.partial == true
            version = data.scope
            file = ""
        }
    }
    private var snippet: String {
        guard first > 0, last >= first, last <= lines.count else { return "" }
        return lines[(first-1)..<last].joined(separator:"\n")
    }
    @ViewBuilder private var sources: some View {
        HStack {
            TextField("Имя или путь. Пустое поле покажет весь список.",text:$query).onSubmit(search)
            Button("Найти файлы",action:search)
        }
        if let s = version {
            Text(s.title).textSelection(.enabled).font(.caption)
            if file.isEmpty {
                if partial { Text("Показана часть файлов. Уточните поиск.").font(.caption) }
                if paths.isEmpty { Text("Нет доступных файлов по запросу.") }
                List(paths,id:\.self) { path in
                    Button(path) {
                        run {
                            let data = try await fetch("file",["scope":s.json,"path":path])
                            guard data.scope == s, let value = data.text else { throw BuroError("Версия изменилась.") }
                            lines = value.components(separatedBy:"\n")
                            if lines.last == "" { lines.removeLast() }
                            first = 1; last = min(lines.count,30); file = path
                        }
                    }.buttonStyle(.plain)
                }
            } else {
                HStack {
                    Button("К списку") { file = "" }
                    Text(file).lineLimit(1).truncationMode(.middle)
                    TextField("С",value:$first,format:.number).frame(width:82)
                    TextField("по",value:$last,format:.number).frame(width:82)
                }
                ScrollView { Text(verbatim:snippet).font(.system(.body,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
                HStack {
                    Text("Строк \(lines.count) · выбрано \(snippet.utf8.count) байт")
                    Spacer()
                    Button("Вставить в черновик") {
                        if let old = card.ubuntuSource, old != s { issue = "Очистите прежний фрагмент перед сменой версии."; return }
                        guard store.edit(card.id,{ $0.ubuntuSource = s }) else { return }
                        append("Материал · \(s.repo) · \(file) · \(first)–\(last) · \(s.sha)\n\(snippet)")
                    }.disabled(snippet.trim.isEmpty || snippet.utf8.count > taskLimit)
                }
            }
        } else {
            Text("Откройте список файлов GitHub. Вы сможете выбрать строки и проверить текст перед отправкой.").foregroundStyle(.secondary)
        }
    }

    private func append(_ value:String) {
        draft += (draft.isEmpty ? "" : "\n\n") + value
        dismiss()
    }

    private func savePlan(_ value:UbuntuPlan?) {
        guard let current = store.workingCard(card.id), current.ubuntuPlan == card.ubuntuPlan,
              current.ubuntuJob == nil, store.edit(card.id,{ $0.ubuntuPlan = value }) else {
            issue = "Проверьте состояние карточки."
            return
        }
        dismiss()
    }
    @ViewBuilder private var planning: some View {
        Text("Согласованный план добавляется к следующим сообщениям OpenCode. Черновик приостанавливает правки.").foregroundStyle(.secondary)
        if let s = card.ubuntuPlan?.scope { Text("Согласовано · " + s.title) }
        TextEditor(text:$plan).onChange(of:plan) { _,_ in checked = nil }
        Text("\(plan.utf8.count) из 4 500 байт").font(.caption)
        HStack {
            if card.ubuntuPlan != nil { Button("Убрать план") { savePlan(nil) } }
            Spacer()
            Group {
                Button("Сохранить черновик") { savePlan(UbuntuPlan(text:plan.trim,scope:nil)) }
                Button("Сверить версию") { run { checked = try await fetch("scope").scope } }
            }.disabled(plan.trim.isEmpty || plan.utf8.count > 4500)
        }
        if let s = checked {
            Text(s.title + "\n" + s.sha).textSelection(.enabled)
            Button("Согласовать план") { savePlan(UbuntuPlan(text:plan.trim,scope:s)) }
        }
    }

    private func select(_ p:DevRevision) {
        selected = p; result = nil; artifacts = []; pictures = []
        mayWrite = nil; created = false; issue = ""; published = nil
        pullTitle = "OpenCode · " + String(p.commit.prefix(12))
    }
    private func newCard(_ p:DevRevision,write:Bool) {
        run {
            guard !created, let source = store.workingCard(card.id),
                  source.project == card.project, source.ubuntuJob == nil else { throw BuroError("Проверьте карточку.") }
            let title = (write ? "Продолжение" : "Анализ") + " · " + p.commit.prefix(10)
            var next = Card(project:card.project,area:card.area,title:String(title))
            next.chatRoute = .openCode
            next.ubuntuProject = p.project
            next.ubuntuParent = write ? p.job : nil
            next.draft = (write ? "Продолжи с принятой версии " : "Изучи текущую версию. Предыдущий коммит ") + p.commit + ". "
            try await store.saveAttachments([],for:next,to:.newCard)
            created = true
            issue = "Черновик «\(title)» на доске. Задание не запущено."
        }
    }

    private var history: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:10) {
                Button("Показать также результаты с Ubuntu") {
                    run { remote = try await fetch("history",["card":SharedDesk.hex(card.id)]).revisions ?? [] }
                }
                if revisions.isEmpty { Text("Здесь появятся квитанции о проверенных коммитах.").foregroundStyle(.secondary) }
                ForEach(revisions) { p in
                    Button("\(p.project) · \(p.commit.prefix(12)) · \(OpenCodeVerdict.title(p.verdict))") { select(p) }
                }
                if let p = selected {
                    Divider()
                    Text(p.commit).textSelection(.enabled).font(.caption.monospaced())
                    HStack {
                        Button("Файлы и проверки") {
                            run {
                                let data = try await read("review",p.params)
                                result = try JSONDecoder().decode(DevResults.self,from:data)
                            }
                        }
                        Button("Снимки CI") {
                            run {
                                artifacts = try await fetch("artifacts",p.params).items ?? []
                                pictures = []
                                if artifacts.isEmpty { issue = "Нет подходящих артефактов CI для этой версии." }
                            }
                        }
                        Button("Продолжить в новой карточке") {
                            run { mayWrite = try await fetch("continue",p.params).write }
                        }.disabled(created)
                    }
                    if let write = mayWrite, !created {
                        Text(write ? "На доске появится черновик. Для продолжения от принятого коммита выберите режим правок." :
                            "Можно подготовить чтение текущей версии со ссылкой на предыдущую.")
                        Button(write ? "Создать черновик правок" : "Создать черновик чтения") { newCard(p,write:write) }
                    }
                    if let r = result { changes(p,r) }
                    ForEach(artifacts) { item in
                        Button(item.name) {
                            run {
                                var args = p.params
                                args["artifact"] = item.id
                                pictures = try await fetch("images",args).images ?? []
                                if pictures.isEmpty { issue = "В архиве нет подходящих PNG." }
                            }
                        }
                    }
                    if !pictures.isEmpty {
                        LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],alignment:.leading) {
                            ForEach(pictures.indices,id:\.self) { i in
                                let pic = pictures[i]
                                if let data = Data(base64Encoded:String(pic.src.dropFirst("data:image/png;base64,".count))),
                                   let image = NSImage(data:data) {
                                    VStack { Text(pic.name); Image(nsImage:image).resizable().scaledToFit() }
                                }
                            }
                        }
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
        }
    }

    private func requestPull(_ p: DevRevision, _ r: DevResults) {
        let title = pullTitle.trim
        guard !title.isEmpty, title.count <= 120, r.pr == nil, published == nil, selected?.id == p.id,
              PullTarget.allowed(p.verdict,commit:p.commit,sha:r.sha,head:r.head) else { return }
        run {
            var args = p.params
            args["title"] = title
            let data = try await read("pull",args)
            let response = try JSONDecoder().decode(CreatedPull.self,from:data)
            guard response.repo == r.repo, selected?.id == p.id,
                  PullTarget.link(response.repo,response.pr.number) != nil else {
                throw BuroError(L("Проверьте репозиторий и статус PR на GitHub."))
            }
            published = response.pr
        }
    }

    @ViewBuilder private func changes(_ p:DevRevision,_ r:DevResults) -> some View {
        let labels = ["success":"пройдено","partial":"с пропусками","failure":"есть ошибки",
                      "pending":"идут проверки","unknown":"нет полных данных"]
        Text(OpenCodeVerdict.title(p.verdict) + " · CI " + (labels[r.ci.state] ?? "нет данных")).font(.headline)
        Text(L("Что дальше") + " · " + OpenCodeVerdict.hint(p.verdict))
        if r.head != r.sha { Text(r.head == nil ? "Текущая версия ветки неизвестна." : "Ветка изменилась после ревью.").foregroundStyle(.orange) }
        if let pr = published ?? r.pr, let url = PullTarget.link(r.repo,pr.number) {
            Link("Запрос на слияние №\(pr.number) · \(pr.state)",destination:url)
            if pr.existed == true { Text(L("Этот PR уже существует.")).font(.caption) }
        } else if PullTarget.allowed(p.verdict,commit:p.commit,sha:r.sha,head:r.head),
                  PullTarget.link(r.repo,1) != nil {
            DisclosureGroup("Предложить изменения на GitHub") {
                Text("Это откроет запрос на слияние (PR). Основная версия останется без изменений.").font(.caption)
                TextField("Название запроса",text:$pullTitle)
                Button("Проверить предложение") { confirmPull = true }
                    .disabled(pullTitle.trim.isEmpty || pullTitle.count > 120 || working)
            }.alert("Отправить запрос на слияние на GitHub?",isPresented:$confirmPull) {
                Button(L("Отмена"),role:.cancel) {}
                Button("Отправить запрос") { requestPull(p,r) }
            } message: { Text(r.repo + "\n" + p.commit + "\n" + pullTitle.trim + "\n" + L("Слияния не будет.")) }
        }
        ForEach(r.ci.items.indices,id:\.self) { i in
            Text(r.ci.items[i].name + " · " + r.ci.items[i].state)
        }
        if !r.ci.failed.isEmpty {
            Button("Разобрать ошибки в черновике") {
                let details = r.ci.failed + r.ci.items.flatMap { $0.notes ?? [] }
                append("Разбери ошибки CI для \(r.repo) · \(r.sha)\n" + details.joined(separator:"\n"))
            }
        }
        if r.truncated == true { Text("Показано до 100 файлов. Полный список доступен на GitHub.").font(.caption) }
        ForEach(r.files.indices,id:\.self) { index in
            let f = r.files[index]
            DisclosureGroup("\(f.path)  +\(f.added) −\(f.deleted)") {
                Text(verbatim:f.patch.isEmpty ? "Содержимое недоступно или скрыто." : f.patch)
                    .font(.system(.caption,design:.monospaced)).textSelection(.enabled)
                    .frame(maxWidth:.infinity,alignment:.leading)
                Button("Замечание к файлу") { append("\(f.path) · \(r.sha.prefix(12))\n") }
            }
        }
    }
}
