// Modified for the fork: link and last shared response.
import SwiftUI
import AppKit

struct CardDetail: View {
    @ViewState private var showSharedAnswer=false
    @ObservedObject var store:Workspace
    @ObservedObject var agents:Agents
    @ObservedObject var voice:Voice
    let project:Project, card:Card
    private let openRelated: (Card) -> Void
    @ViewState private var transfer: HandoffRequest?
    @ViewState var tab = "Чат"
    @ViewState var saveKnowledge = false
    @ViewState var knowledge = ""
    @ViewState private var draftText: String
    @ViewState private var messageEditor = MessageEditor.Handle()
    @ViewState private var editingTitle = false
    @ViewState private var titleDraft = ""
    @FocusState private var titleFocused: Bool
    init(store: Workspace, agents: Agents, voice: Voice, project: Project, card: Card, openRelated:@escaping (Card)->Void = { _ in }) {
        self.openRelated = openRelated
        self.store = store; self.agents = agents; self.voice = voice; self.project = project; self.card = card
        _draftText = State(initialValue:card.draft)
    }
    var candidates: [Area] { project.areas.filter { $0.id != card.area } }
    var related: [Card] {
        var seen = Set<UUID>()
        return card.activity.compactMap(\.peerCardID).filter { seen.insert($0).inserted }.compactMap { id in
            store.workingCard(id) ?? store.archivedCard(id)
        }.filter { $0.project == card.project }
    }
    var area:Area? { project.areas.first { $0.id == card.area } }
    var preferred:TeamMode { card.team ?? area?.team ?? .single }
    var writing:Bool { card.allowsFileEdits(in:area) }
    var mode:TeamMode { preferred.resolved(writing:writing) }
    var worker:Engine { mode == .peerReview ? (card.reviewWorker ?? area?.reviewWorker ?? .codex) : card.engine }
    var limit:Int { TeamMode.count(card.rounds ?? area?.rounds) }
    var engines: [Engine] { mode == .single ? [worker] : [worker,worker.other] }
    @ViewBuilder var modelChoices: some View {
        ForEach(engines) { engine in
            ViewThatFits(in:.horizontal) {
                HStack(spacing:8) { modelSetting(engine); effortSetting(engine); speedSetting(engine) }
                VStack(alignment:.leading,spacing:5) { modelSetting(engine); effortSetting(engine); speedSetting(engine) }
            }
        }
    }
    @ViewBuilder private func modelSetting(_ engine: Engine) -> some View {
        HStack(spacing:5) {
            if mode == .automatic {
                Text(engine.rawValue).font(.system(size:13)).foregroundStyle(Color.muted)
            } else if mode == .peerReview {
                Text(engine == worker ? L("Исполнитель") : L("Рецензент")).font(.system(size:13)).foregroundStyle(Color.muted)
            }
            ChatModelPicker(engine:engine,selection:card.model(for:engine,area:area),resetLabel:L("Как у агента"),usesDefault:card.modelOverride(for:engine) == nil){ model in store.edit(card.id){ $0.setModel(model,for:engine,area:area) } }
        }
    }
    private func effortSetting(_ engine: Engine) -> some View {
        let model = card.model(for:engine,area:area)
        let levels = ChatModels.efforts(for:engine,model:model)
        let inherited = area?[defaultsFor:engine].effort.flatMap { levels.contains($0) ? $0.title : nil } ?? L("Авто")
        return ChatEffortPicker(engine:engine,model:model,inherited:inherited,selection:Binding(get:{
            let choice = card.effortChoice(for:engine)
            if case .level(let level) = choice, !levels.contains(level) { return .automatic }
            return choice
        },set:{ value in store.edit(card.id){ $0.chooseEffort(value,for:engine) } }))
    }
    @ViewBuilder private func speedSetting(_ engine: Engine) -> some View {
        let model = card.model(for:engine,area:area)
        let tiers = ChatModels.speeds(for:engine,model:model)
        if !tiers.isEmpty {
            let inherited = area?[defaultsFor:engine].speed.flatMap { tiers.contains($0) ? $0.title : nil } ?? L("Обычная")
            ChatSpeedPicker(engine:engine,model:model,inherited:inherited,selection:Binding(get:{
                let choice = card.speedChoice(for:engine)
                if case .tier(let tier) = choice, !tiers.contains(tier) { return .standard }
                return choice
            },set:{ value in store.edit(card.id){ $0.chooseSpeed(value,for:engine) } }))
        }
    }
    var busy:Bool { agents.progress[card.id] != nil }
    var result:Activity? { card.visibleActivity.last(where:\.isAgentReply) }
    var outputs: [Activity] {
        guard let result else { return [] }
        guard result.role != nil, let id = result.runID else { return [result] }
        return card.visibleActivity.filter { $0.runID == id && $0.role != nil }
    }
    private var visibleUnreadResult: UUID? {
        guard let id = card.unreadResultID else { return nil }
        switch tab {
        case "Чат", "История": return id
        case "Результат": return outputs.contains { $0.id == id } ? id : nil
        default: return nil
        }
    }
    var draft:Binding<String> {
        Binding(get:{ draftText },set:{ value in draftText = value; store.setDraft(value,for:card.id) })
    }
    private func send(allowEmpty: Bool = false) {
        guard route == .native, card.ubuntuJob == nil, store.draftImports[card.id] == nil else { return }
        let runWithoutMessage = allowEmpty && !voice.busy && !busy
        voice.finishForSend { sendDraft(allowEmpty:runWithoutMessage) }
    }
    private func sendDraft(allowEmpty: Bool) {
        guard store.draftImports[card.id] == nil,
              let current = store.board.cards.first(where:{ $0.id == card.id }), current.ubuntuJob == nil else { return }
        let entered = draftText.trim
        let hasFiles = !(current.draftDocuments ?? []).isEmpty
        if current.stage == .awaitingAnswer && entered.isEmpty && !hasFiles { return }
        guard allowEmpty || !entered.isEmpty || hasFiles else { return }
        if busy {
            guard !entered.isEmpty || hasFiles else { return }
            if agents.enqueueMessage(card.id,text:entered.isEmpty ? "Разбери вложения к этому сообщению." : entered,store:store) {
                draftText = ""
            }
            tab = "Чат"
            return
        }
        if let request = HandoffRequest.from(entered,candidates:candidates,sender:area?.agent) {
            guard !candidates.isEmpty else { store.error = L("Добавь в проект агента, которому можно передать задачу."); return }
            transfer = request
            return
        }
        let part: PromptPart = mode.isSingle ? .single : .team
        let fallback = hasFiles ? "Разбери вложения к этому сообщению." : (area?.prompt(part) ?? PromptPart.single.standard)
        let command = entered.isEmpty ? fallback : entered
        agents.launch(current,command:command,store:store,sendDraft:true)
        if agents.scheduled(card.id), store.board.cards.first(where:{ $0.id == card.id })?.draft.isEmpty == true {
            draftText = ""
        }
        tab = "Чат"
    }
    func binding<T>(_ key:WritableKeyPath<Card,T>)->Binding<T> { Binding(get:{ card[keyPath:key] },set:{ v in store.edit(card.id){ $0[keyPath:key] = v } }) }

    private func saveTitle() {
        if store.renameCard(card.id,title:titleDraft) { editingTitle = false }
    }

    @ViewBuilder private var titleHeader: some View {
        if editingTitle {
            VStack(alignment:.leading,spacing:8) {
                TextField(L("Заголовок задачи"),text:$titleDraft)
                    .textFieldStyle(.roundedBorder).font(.title3)
                    .accessibilityIdentifier("task-title-field")
                    .focused($titleFocused)
                    .onAppear { titleFocused = true }
                    .onSubmit(saveTitle)
                HStack(spacing:8) {
                    Spacer(minLength:0)
                    Button(L("Отмена")) { editingTitle = false }
                        .buttonStyle(SoftButton()).keyboardShortcut(.cancelAction)
                    Button(L("Сохранить"),action:saveTitle)
                        .buttonStyle(SolidButton()).disabled(titleDraft.trim.isEmpty)
                }
            }
        } else {
            HStack(alignment:.top,spacing:8) {
                Text(card.title).font(.system(size:27,weight:.semibold)).lineLimit(3).textSelection(.enabled)
                    .accessibilityIdentifier("opened-task-title")
                Spacer(minLength:0)
                Button {
                    titleDraft = card.title
                    editingTitle = true
                } label:{ Label(L("Переименовать"),systemImage:"pencil") }
                    .buttonStyle(SoftButton()).fixedSize()
                TaskStarButton(card:card) { store.toggleStar(card.id) }
                    .accessibilityIdentifier("opened-task-star")
            }
        }
    }

    var body:some View {
        let related = related
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:8) {
                if let area { Portrait(key:area.photo,size:30); Text(area.agent).fontWeight(.semibold) }
                if let url=SharedDesk.link(card.source) {
                    Link("Источник ↗",destination:url)
                }
                if let reply=card.sharedUbuntuAnswer, !reply.isEmpty {
                    Button("Ответ Ubuntu") { showSharedAnswer = true }
                        .popover(isPresented:$showSharedAnswer) {
                            ScrollView { Text(reply).textSelection(.enabled).padding() }.frame(width:500,height:380)
                        }
                }
                if !card.reference.isEmpty {
                    Text(card.reference).font(.system(size:15,weight:.medium,design:.monospaced)).foregroundStyle(Color.pine)
                }
                Spacer()
                Button {
                    transfer = HandoffRequest(command:draftText.trim,recipient:nil)
                } label:{ Label(L("Передать"),systemImage:"arrowshape.turn.up.right") }
                    .buttonStyle(SoftButton()).disabled(card.ubuntuJob != nil || busy || voice.busy || candidates.isEmpty || store.draftImports[card.id] != nil)
                    .accessibilityIdentifier("handoff-task")
                Menu {
                    Picker(L("Этап"),selection:binding(\.stage)) {
                        if !card.stage.manuallyAssignable { Text(card.stage.title).tag(card.stage).disabled(true) }
                        ForEach(Stage.manual){ Text($0.title).tag($0) }
                    }.disabled(agents.scheduled(card.id) || card.ubuntuJob != nil)
                    Picker(L("Область"),selection:binding(\.area)) { ForEach(project.areas){ Text($0.name).tag($0.id) } }.disabled(busy)
                    if card.source.hasPrefix("/") { Button(L("Открыть в Finder")){ NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:card.source)]) } }
                    Divider()
                    Button(L("В архив")) { store.archiveCard(card.id) }
                        .disabled(agents.scheduled(card.id) || voice.busy || !store.canArchive(card))
                    Button("Удалить задачу…",role:.destructive) {
                        store.confirmRemoval(card.id) { agents.scheduled($0) || voice.busy }
                    }
                } label:{
                    let stage = agents.stage(for:card)
                    Label(stage.title,systemImage:stage.icon).foregroundStyle(stage.tint)
                }.fixedSize().help(L("Этап задачи"))
            }
            titleHeader
            if !related.isEmpty {
                Menu {
                    ForEach(related) { peer in
                        Button((store.area(for:peer)?.agent ?? L("Агент")) + " · " + peer.title) { openRelated(peer) }
                    }
                } label:{ Label(L("Связанные задачи · ") + String(related.count),systemImage:"link") }
                .menuStyle(.borderlessButton).fixedSize()
            }
            Picker(L("Раздел карточки"),selection:$tab) { ForEach(["Чат","Постановка","Результат","История"],id:\.self){Text(L($0))} }.pickerStyle(.segmented).labelsHidden()
            if let id = visibleUnreadResult {
                Button {
                    store.markResultViewed(id,on:card.id)
                } label:{ Label(L("Отметить просмотренным"),systemImage:"eye") }
                    .buttonStyle(SoftButton()).frame(maxWidth:.infinity,alignment:.trailing)
            }
            if tab == "Чат" {
                CardConversation(card:card,area:area,projectFolder:project.folder,profile:store.profile,
                                 runActivity:agents.conversationActivity(for:card))
            } else {
                ScrollView {
                    VStack(alignment:.leading,spacing:12) {
                        switch tab {
                        case "Постановка":
                            if card.isSupportTicket {
                                let ticket = TicketContent(card)
                                TicketSummary(card:card,content:ticket)
                                ReadableMarkdown(sections:ticket.markdownSections)
                            } else { ReadableMarkdown(card.detail.isEmpty ? card.title : card.detail) }
                            Divider()
                            CardFiles(store:store,card:card)
                        case "Результат":
                            ForEach(outputs) { result in
                                HStack { Text(result.heading).font(.headline); Spacer()
                                    Button { voice.read(result.text) } label:{Label(L("Озвучить / стоп"),systemImage:"speaker.wave.2")}.buttonStyle(SoftButton())
                                    Button(L("В базу знаний")){ knowledge = result.text; saveKnowledge = true }.buttonStyle(SoftButton()) }
                                Button(L("Сохранить версию в Word (.docx)…")) {
                                    do { try WordExport.save(result.text,title:card.title) }
                                    catch { store.error = error.localizedDescription }
                                }
                                ReadableMarkdown(result.text,projectFolder:project.folder)
                                Divider()
                            }
                            if outputs.isEmpty { Text(L("Здесь появится результат исполнителя.")).foregroundStyle(Color.muted) }
                        default:
                            if card.activity.isEmpty { Text(L("Запусков пока нет.")).foregroundStyle(Color.muted) }
                            ForEach(Array(card.visibleActivity.reversed())) { entry in
                                VStack(alignment:.leading,spacing:5) {
                                    HStack { Text(entry.heading).font(.headline); Spacer()
                                        // Отрезок работы этой записи: видно, сколько ушло на конкретное решение.
                                        if let seconds = entry.seconds {
                                            Label(RunDuration.brief(seconds),systemImage:"stopwatch").font(.system(size:13)).foregroundStyle(Color.muted)
                                                .help(L("Время работы над этой записью")).accessibilityIdentifier("history-entry-time")
                                        }
                                        Text(entry.date.formatted(date:.abbreviated,time:.shortened)).font(.system(size:13)).foregroundStyle(Color.muted) }
                                    ReadableMarkdown(entry.text,projectFolder:entry.isAgentReply ? project.folder : nil)
                                    if let receipt = entry.ubuntuReceipt {
                                        DisclosureGroup("Сессии OpenCode и проверка") { UbuntuSessions(job: receipt) }
                                    }
                                    if let prompt = entry.sentPrompt {
                                        DisclosureGroup(L("Текст запроса")) { Text(prompt).font(.system(.callout,design:.monospaced)).textSelection(.enabled) }
                                    }
                                }; Divider()
                            }
                        }
                    }.padding(15).frame(maxWidth:.infinity,alignment:.leading)
                }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.panel,in:RoundedRectangle(cornerRadius:11))
            }
            routePicker
            if route == .openCode {
                UbuntuCardPanel(store:store,agents:agents,card:card,projectName:project.name,draft:draft)
                    .id(card.id).frame(maxHeight:340)
            } else if route.website != nil {
                WebsiteChatComposer(store:store,card:card,route:route,draft:draft)
            } else { localComposer }
        }.padding(17).frame(maxWidth:.infinity,maxHeight:.infinity)
        .onChange(of:card.draft) { _,value in draftText = value }
        .onChange(of:tab) { _,_ in
            if let id = visibleUnreadResult { store.markResultViewed(id,on:card.id) }
        }
        .onDisappear { voice.stop(); voice.synthesizer.stopSpeaking(at:.immediate); store.flushDrafts() }
        .sheet(item:$transfer) { request in
            if let area {
                HandoffForm(candidates:candidates,request:request,brief:HandoffRequest.brief(for:card,from:area,command:request.command)) { destination,brief,start in
                    let target = try store.handoff(sourceID:card.id,recipientID:destination,brief:brief,request:request)
                    if start {
                        agents.launchHandoff(target,brief:brief,store:store)
                    }
                    openRelated(target)
                }
            }
        }
        .sheet(isPresented:$saveKnowledge) {
            FormShell(title:L("Указание для области «%@»",area?.name ?? ""),action:L("Утвердить"),enabled:!knowledge.trim.isEmpty,save:{
                store.editAgent(card.area,in:project.id) { profile in
                    profile.set(.rules,profile.prompt(.rules) + "\n\n" + (card.reference.isEmpty ? card.title : card.reference) + "\n" + knowledge.trim)
                }
            }) {
                Text(L("Оставь правило и условия, при которых его можно применять к другим задачам.")).font(.callout)
                TextEditor(text:$knowledge).frame(height:190)
            }
        }
    }


    private var route: CardChatRoute {
        card.ubuntuJob != nil ? .openCode : card.chatRoute ?? .native
    }
    private var routeSelection: Binding<String> {
        Binding(get: {
            if route != .native { return route.rawValue }
            if card.team == .single { return card.engine.rawValue }
            return card.team?.rawValue ?? "inherit"
        }, set: { choice in
            guard card.ubuntuJob == nil, !agents.scheduled(card.id), !voice.busy,
                  card.stage != .awaitingAnswer else { return }
            store.edit(card.id) { updated in
                updated.documentGoal = nil
                if choice == "answerGoal" || choice == "documentGoal" {
                    updated.selectLocalGoal(document:choice == "documentGoal")
                    return
                }
                if let target = CardChatRoute(rawValue:choice), target != .native {
                    updated.chatRoute = target
                    return
                }
                updated.chatRoute = .native
                if let engine = Engine(rawValue:choice) {
                    updated.team = .single
                    updated.engine = engine
                } else { updated.team = TeamMode(rawValue:choice) }
                if !(updated.team ?? area?.team ?? .single).supportsWriting {
                    if updated.fileEdits == true { updated.fileEdits = nil }
                    updated.fileAccessOverrides = updated.fileAccessOverrides?.filter { $0.value == .readOnly }
                }
            }
            tab = "Чат"
        })
    }

    private var routePicker: some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:6) {
                Button(L("Ответ")) { routeSelection.wrappedValue = "answerGoal" }
                Button(L("Документ")) { routeSelection.wrappedValue = "documentGoal" }
                Button(L("Код")) { routeSelection.wrappedValue = CardChatRoute.openCode.rawValue }
                Button(L("Сайт")) { routeSelection.wrappedValue = CardChatRoute.chatGPT.rawValue }
            }
            if card.documentGoal == true && route == .native {
                Text(L("Новая версия документа появится в разделе «Результат». Сохраните нужный ответ в Word."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            detailedModes
        }.disabled(agents.scheduled(card.id) || card.ubuntuJob != nil || voice.busy || card.stage == .awaitingAnswer)
    }

    private var detailedModes: some View {
        Picker(L("Другие режимы"),selection:routeSelection) {
            Section("Чаты на сайте") {
                ForEach([CardChatRoute.chatGPT,.claudeWeb],id:\.self) { Text($0.title).tag($0.rawValue) }
            }
            Section("Исполнители и проверки") {
                Text(L("Как у агента") + " · " + (area?.team ?? .single).title).tag("inherit")
                ForEach(Engine.allCases) { Text("Только " + $0.rawValue).tag($0.rawValue) }
                ForEach(TeamMode.allCases.filter { $0 != .single }) { Text($0.title).tag($0.rawValue) }
            }
            Section("Проект Ubuntu") { Text(CardChatRoute.openCode.title).tag(CardChatRoute.openCode.rawValue) }
        }.pickerStyle(.menu).frame(maxWidth:.infinity,alignment:.leading)
            .disabled(agents.scheduled(card.id) || card.ubuntuJob != nil || voice.busy || card.stage == .awaitingAnswer)
            .accessibilityIdentifier("card-chat-mode")
    }

    @ViewBuilder private var localComposer: some View {
            Divider()
            if let requests = agents.approvals[card.id], let request = requests.first {
                AgentApprovalPanel(request:request,count:requests.count,
                                   activePolicy:agents.activeApprovalPolicy(for:request.engine,on:card.id),
                                   nextPolicy:area.map { card.approvalPolicy(for:request.engine,in:$0) }) { allow in
                    agents.answerApproval(request,for:card.id,allow:allow)
                }
            } else if card.stage == .awaitingAnswer {
                Label(L("Агент ждёт ответа на вопрос в чате"),systemImage:Stage.awaitingAnswer.icon)
                    .font(.callout.weight(.semibold)).foregroundStyle(Stage.awaitingAnswer.tint)
            }
            HStack(alignment:.top,spacing:10) {
                Text(engines.count == 1 ? L("Модель") : L("Модели")).font(.system(size:13)).foregroundStyle(Color.muted)
                ViewThatFits(in:.horizontal) {
                    HStack(spacing:12){ modelChoices }
                    VStack(alignment:.leading,spacing:5){ modelChoices }
                }.disabled(busy)
                Spacer(minLength:0)
            }
            HStack {
                Spacer()
                if let timer = agents.started[card.id] {
                    RunClock(timer:timer,worked:card.workedTime)
                        .font(.system(size:13)).foregroundStyle(Color.muted)
                        .accessibilityIdentifier("task-run-clock")
                } else {
                    // После запуска счётчик пропадает, а замер остаётся: иначе от решения видны только токены.
                    let spent = card.timeReadout()
                    if spent.total > 0 {
                        RunTime(session:spent.session,total:spent.total)
                            .font(.system(size:13)).foregroundStyle(Color.muted)
                    }
                }
                if tab != "Чат", let status = agents.progress[card.id] {
                    if agents.stage(for:card) == .active { ProgressView().controlSize(.small) }
                    Text(status).lineLimit(agents.stage(for:card) == .queued ? 3 : 1)
                        .fixedSize(horizontal:false,vertical:true).font(.system(size:13)).help(status)
                }
            }
            let usage = agents.tokenBreakdown(for:card)
            if !usage.total.total.isEmpty {
                RunTokens(session:usage.session,total:usage.total)
                    .font(.system(size:13)).foregroundStyle(Color.muted)
            }
            if let area {
                VStack(alignment:.leading,spacing:6) {
                    ForEach(mode == .peerReview ? [worker] : engines) { engine in
                        ViewThatFits(in:.horizontal) {
                            HStack(spacing:12) { launchPermissions(for:engine,in:area) }
                            VStack(alignment:.leading,spacing:6) { launchPermissions(for:engine,in:area) }
                        }
                    }
                }
            }
            if mode != .single {
                HStack { Spacer(minLength:0)
                    Picker(mode == .automatic ? L("Резервный исполнитель") : L("Исполнитель"),selection:Binding(get:{ worker },set:{ engine in store.edit(card.id){ if mode == .peerReview { $0.reviewWorker = engine } else { $0.engine = engine } } })){ ForEach(Engine.allCases){ Text($0.rawValue).tag($0) } }.fixedSize().disabled(busy)
                        .help(mode == .automatic ? L("При равных оценках или отсутствии данных по обоим сервисам.") : L("Исполнитель задачи"))
                }
                HStack(spacing:12) {
                    if preferred == .rounds {
                        Stepper(L("Максимум раундов: ") + String(limit),value:Binding(get:{ limit },set:{ n in store.edit(card.id){ $0.rounds = n } }),in:TeamMode.limits).fixedSize()
                    }
                    Spacer(minLength:0)
                }.disabled(busy)
            }
            if let files = card.draftDocuments, !files.isEmpty {
                DocumentChips(items:store.viewerItems(files,for:card)) { item in
                    if let doc = files.first(where:{ $0.id == item.id }) { store.removeDraftDocument(doc,from:card.id) }
                }
            }
            if store.draftImports[card.id] != nil { ProgressView(L("Прикрепляю файлы…")).controlSize(.small) }
            if let issue = voice.issue { Text(issue).font(.caption).foregroundStyle(.red) }
            MessageEditor(text:draft,send:{ send() },attach:{ store.attachToDraft($0,card:card) },handle:messageEditor)
                .fixedSize(horizontal:false,vertical:true).padding(8)
                .background(Color.panel,in:RoundedRectangle(cornerRadius:8)).overlay(RoundedRectangle(cornerRadius:8).stroke(Color.hairline))
            QuickReplyBar(editor:messageEditor)
            HStack {
                Dictate(voice:voice,editor:messageEditor).buttonStyle(SoftButton())
                if card.activity.last?.label == "Ошибка запуска" && card.activity.last?.text.contains("Claude") == true {
                    Button(L("Войти в Claude Code")){ openClaudeLogin() }.buttonStyle(SoftButton())
                }
                Spacer()
                if busy {
                    Button(L("Остановить")){ agents.stop(card.id) }.buttonStyle(SoftButton())
                }
                Button { send(allowEmpty:true) } label:{
                    let analyze = !busy && !voice.busy && draftText.trim.isEmpty && (card.draftDocuments ?? []).isEmpty
                    let action = mode == .automatic ? L("Запустить задачу") : (writing ? L("Выполнить задачу") : L("Разобрать задачу"))
                    Label(card.stage == .awaitingAnswer ? L("Ответить") : (analyze ? action : L("Отправить")),systemImage:"play.fill")
                }.buttonStyle(SolidButton()).accessibilityIdentifier("send-task-message").keyboardShortcut(.return,modifiers:.command)
                    .disabled(voice.sendPending || store.draftImports[card.id] != nil ||
                              ((busy || card.stage == .awaitingAnswer) && !voice.busy && draftText.trim.isEmpty && (card.draftDocuments ?? []).isEmpty))
                    .help(busy ? L("В очередь сообщений этой задачи") : L("Отправить поручение"))
            }
    }

    @ViewBuilder private func launchPermissions(for engine: Engine, in area: Area) -> some View {
        if area.canEditProjectFiles && (mode == .automatic || engine == worker) {
            let writing = card.allowsFileEdits(in:area,worker:engine)
            let access = card.fileAccess(for:engine,writing:writing)
            Picker(mode == .automatic ? L("Доступ · ") + engine.rawValue : L("Доступ"),selection:Binding(get:{ access },set:{ value in
                store.edit(card.id) { $0.setFileAccess(value,for:engine) }
            })) {
                ForEach(AgentFileAccess.allCases) { Text($0.title).tag($0) }
            }.fixedSize().disabled(busy).accessibilityIdentifier("agent-file-access")
                .help(L("Рабочая папка запускает исполнителя сразу после освобождения папки. Параллельная запись сначала планирует отдельные файлы. Полный доступ разрешает команды с правами текущего пользователя."))
        }
        let title = busy ? L("Подтверждения следующего запуска") : L("Подтверждения")
        let label = engines.count > 1 && mode != .peerReview ? "\(title) · \(engine.rawValue)" : title
        Picker(label,selection:Binding(get:{ card.approvalPolicies?[engine.rawValue] },set:{ policy in
            store.edit(card.id) { $0.setApprovalPolicy(policy,for:engine) }
        })) {
            Text(L("Как у агента · ") + area.approvalPolicy(for:engine).title.lowercased()).tag(nil as AgentApprovalPolicy?)
            ForEach(AgentApprovalPolicy.allCases) { Text($0.title).tag(Optional($0)) }
        }
        .pickerStyle(.menu).fixedSize().accessibilityIdentifier("agent-approval-policy")
        .help(mode.supportsWriting ? L("Политика подтверждений для следующего ручного запуска в этом чате.")
              : L("Сохранится для ручного запуска одного исполнителя, автовыбора или исполнения перед рецензией."))
    }
}
