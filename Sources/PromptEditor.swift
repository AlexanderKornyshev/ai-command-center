import SwiftUI
import AppKit

private struct Exchange: Identifiable {
    let id = UUID()
    var speaker: String
    var text: String
    var request: String?
}
struct PromptEditor: View {
    @ObservedObject var store: Workspace
    let project: Project
    let agent: Area
    @ObservedObject var voice: Voice
    @Environment(\.dismiss) var dismiss
    @ViewState private var working: Area
    @ViewState private var part = PromptPart.rules
    @ViewState private var section = "Редактирование"
    @ViewState private var sampleID: UUID?
    @ViewState private var question = ""
    @ViewState private var questionEditor = MessageEditor.Handle()
    @ViewState private var job: Job?
    @ViewState private var conversations: [PromptPart:[Exchange]] = [:]
    @ViewState private var proposals: [PromptPart:String] = [:]
    @ViewState private var issue = ""
    @ViewState private var confirmClose = false
    @ViewState private var saved = false
    init(store: Workspace, project: Project, agent: Area, voice: Voice) {
        self.store = store; self.project = project; self.agent = agent; self.voice = voice
        _working = State(initialValue:agent)
    }
    private var text: Binding<String> { Binding(get:{ working.prompt(part) },set:{ working.set(part,$0); saved = false }) }
    private var current: Area { store.board.projects.first { $0.id == project.id }?.areas.first { $0.id == agent.id } ?? agent }
    private var dirty: Bool { PromptPart.allCases.contains { working.prompt($0) != current.prompt($0) } }
    private var cards: [Card] { store.board.cards.filter { $0.project == project.id && $0.area == agent.id } }
    private func save() {
        for key in PromptPart.allCases where key != .rules && working.prompt(key).trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
            issue = L("Заполни раздел «") + key.title + L("»."); return
        }
        guard working.prompt(.template).contains("{{command}}"), [PromptPart.handoff,.review].allSatisfy({ working.prompt($0).contains("{{previous}}") }) else {
            issue = L("Для передачи задачи сохрани {{command}} в шаблоне и {{previous}} в передаче ответа и рецензии."); return
        }
        guard store.editAgent(agent.id,in:project.id,{ profile in
            profile.rules = working.rules
            profile.prompts = working.prompts
        }) else { issue = store.error ?? L("Ошибка сохранения"); return }
        issue = ""; saved = true
    }
    private func sendQuestion() {
        guard job == nil else { return }
        voice.finishForSend { discuss() }
    }
    private func discuss() {
        let message = question.trim
        guard !message.isEmpty, job == nil else { return }
        issue = ""; question = ""
        let key = part
        conversations[key,default:[]].append(Exchange(speaker:L("Ты"),text:message))
        let history = (conversations[key] ?? []).map { $0.speaker + ": " + $0.text }
        let defaults = working[defaultsFor:.codex]
        let pending = Job(model:defaults.model,effort:defaults.effort)
        job = pending
        do {
            let prompt = try EditorReply.request(agent:working,section:key,current:text.wrappedValue,proposal:proposals[key],discussion:history)
            if let index = conversations[key]?.indices.last { conversations[key]?[index].request = prompt }
            DispatchQueue.global(qos:.userInitiated).async {
                let result = Result { () throws -> EditorReply in
                    let fm = FileManager.default
                    let dir = ScratchDirectory.root.appendingPathComponent("Buro-editor-" + UUID().uuidString)
                    try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
                    defer { try? fm.removeItem(at:dir) }
                    let raw = try pending.run(engine:.codex,cwd:dir.path,prompt:prompt,writing:false){ _ in }
                    return try EditorReply.parse(raw)
                }
                DispatchQueue.main.async {
                    guard job === pending else { return }
                    job = nil
                    switch result {
                    case .success(let answer):
                        conversations[key,default:[]].append(Exchange(speaker:"Codex",text:answer.reply))
                        if let proposal = answer.proposal { proposals[key] = proposal }
                    case .failure(let error):
                        issue = error.localizedDescription
                        question = message
                    }
                }
            }
        } catch { job = nil; issue = error.localizedDescription; question = message }
    }
    private func stop() { let previous = job; job = nil; previous?.cancel(); voice.stop() }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:12) {
                Portrait(key:working.photo,size:50)
                VStack(alignment:.leading,spacing:3) {
                    Text(L("Редактор промптов")).font(.title2.bold())
                    Text(working.agent + " · " + working.name).foregroundStyle(Color.muted)
                }
                Spacer()
                Picker(L("Вид"),selection:$section) {
                    Text(L("Редактирование")).tag("Редактирование")
                    Text(L("Запрос по карточке")).tag("Запрос по карточке")
                }.pickerStyle(.segmented).labelsHidden().frame(width:295)
            }
            Divider()
            if section == "Редактирование" { editor } else { preview }
            Divider()
            HStack {
                if !issue.isEmpty { Text(issue).foregroundStyle(.red).font(.callout).textSelection(.enabled) }
                else if dirty { Text(L("Есть несохранённые правки")).foregroundStyle(Color.muted) }
                else if saved { Label(L("Сохранено"),systemImage:"checkmark.circle.fill").foregroundStyle(Color.pine) }
                Spacer()
                Button(L("Закрыть")){ if dirty || !proposals.isEmpty { confirmClose = true } else { dismiss() } }.buttonStyle(SoftButton())
                Button(L("Сохранить промпты")){ save() }.buttonStyle(SolidButton()).disabled(!dirty).keyboardShortcut("s")
            }
        }.padding(20).frame(width:950,height:610).background(Color.paper).foregroundStyle(Color.ink)
        .onDisappear { stop(); voice.synthesizer.stopSpeaking(at:.immediate) }
        .interactiveDismissDisabled(dirty || !proposals.isEmpty || job != nil)
        .confirmationDialog(L("Закрыть редактор и отбросить несохранённые изменения?"),isPresented:$confirmClose) {
            Button(L("Отбросить и закрыть"),role:.destructive){ dismiss() }
            Button(L("Продолжить редактирование"),role:.cancel){}
        }
    }
    private var editor: some View {
        HStack(alignment:.top,spacing:15) {
            VStack(alignment:.leading,spacing:3) {
                ForEach(PromptPart.allCases) { key in
                    Button {
                        voice.stop(); part = key; question = ""; issue = ""
                    } label: {
                        HStack { Text(key.title); Spacer(); if proposals[key] != nil { Image(systemName:"pencil.circle") } }
                            .padding(.horizontal,9).padding(.vertical,8).background(key == part ? Color.sage.opacity(0.65) : .clear,in:RoundedRectangle(cornerRadius:7))
                    }.buttonStyle(.plain)
                }
            }.frame(width:166)
            VStack(alignment:.leading,spacing:8) {
                Text(part.title).font(.headline)
                TextEditor(text:text).font(.system(size:13,design:.monospaced)).padding(7)
                    .background(Color.panel,in:RoundedRectangle(cornerRadius:8))
                if part == .template { Text(L("Поля карточки: {{project}}, {{area}}, {{agent}}, {{rules}}, {{mode}}, {{reference}}, {{title}}, {{detail}}, {{history}}, {{command}}, {{documents}}")).font(.caption).foregroundStyle(Color.muted).textSelection(.enabled) }
                if part == .handoff || part == .review { Text(L("Поля передачи: {{engine}}, {{author}}, {{previous}}, {{round}}, {{limit}}")).font(.caption).foregroundStyle(Color.muted).textSelection(.enabled) }
                if part == .editor {
                    DisclosureGroup(L("Формат ответа CLI")) { Text(EditorReply.responseFormat).font(.caption).textSelection(.enabled) }
                }
                let defaultText = working.defaultPrompt(part)
                Button(L("Вернуть текст профиля")){ text.wrappedValue = defaultText }.disabled(text.wrappedValue == defaultText)
            }
            Divider()
            VStack(alignment:.leading,spacing:9) {
                Label(L("Обсудить с Codex"),systemImage:"waveform").font(.headline)
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(alignment:.leading,spacing:9) {
                            if (conversations[part] ?? []).isEmpty { Text(L("Можно спросить, как работает инструкция, или попросить изменить её.")).foregroundStyle(Color.muted) }
                            ForEach(conversations[part] ?? []) { entry in
                                VStack(alignment:.leading,spacing:3) { Text(entry.speaker).font(.caption.bold()); Text(entry.text).textSelection(.enabled)
                                    if let request = entry.request {
                                        DisclosureGroup(L("Текст запроса")) { Text(request).font(.caption).textSelection(.enabled) }
                                    }
                                }.id(entry.id)
                            }
                            if let value = proposals[part] {
                                VStack(alignment:.leading,spacing:6) {
                                    Text(L("Предложенная редакция")).font(.headline)
                                    Text(value).textSelection(.enabled)
                                    HStack {
                                        Button(L("В редактор")){ text.wrappedValue = value; proposals[part] = nil }
                                        Button(L("Отклонить")){ proposals[part] = nil }
                                    }
                                }.padding(9).background(Color.sage.opacity(0.32),in:RoundedRectangle(cornerRadius:7)).id("proposal")
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.onChange(of:conversations[part]?.count) { _,_ in
                        if proposals[part] != nil { reader.scrollTo("proposal",anchor:.top) }
                        else if let id = conversations[part]?.last?.id { reader.scrollTo(id,anchor:.top) }
                    }
                }
                if let entry = conversations[part]?.last(where:{ $0.speaker == "Codex" }) {
                    Button { voice.read(entry.text) } label:{ Label(L("Озвучить / стоп"),systemImage:"speaker.wave.2") }
                }
                if let msg = voice.issue { Text(msg).font(.caption).foregroundStyle(.red) }
                if job != nil { HStack { ProgressView().controlSize(.small); Text(L("Codex готовит ответ")); Spacer(); Button(L("Стоп")){ stop() } } }
                MessageEditor(text:$question,send:sendQuestion,handle:questionEditor,lines:2...4,label:L("Вопрос или правка"))
                    .fixedSize(horizontal:false,vertical:true).padding(5)
                    .background(alignment:.topLeading) {
                        if question.isEmpty {
                            Text(L("Вопрос или правка…")).font(.system(size:17)).foregroundStyle(Color.muted)
                                .padding(.top,8).padding(.leading,12).accessibilityHidden(true)
                        }
                    }
                    .background(Color.panel,in:RoundedRectangle(cornerRadius:7))
                    .overlay(RoundedRectangle(cornerRadius:7).stroke(Color.hairline).allowsHitTesting(false))
                HStack { Dictate(voice:voice,editor:questionEditor); Spacer()
                    Button(L("Отправить"),action:sendQuestion)
                        .disabled(job != nil || voice.sendPending || (!voice.busy && question.trim.isEmpty))
                        .keyboardShortcut(.return,modifiers:.command)
                }
            }.frame(width:265)
        }.frame(maxHeight:.infinity)
    }
    private var preview: some View {
        let card = cards.first(where: { $0.id == sampleID }) ?? cards.first
            ?? Card(project:project.id,area:agent.id,title:L("Пример задачи"),engine:working.defaultEngine ?? .codex)
        let writing = card.allowsFileEdits(in:working)
        let configuredMode = card.team ?? working.team ?? .single
        let mode = configuredMode.resolved(writing:writing)
        let command = card.draft.trim.isEmpty ? working.prompt(mode.isSingle ? .single : .team) : card.draft
        return VStack(alignment:.leading,spacing:12) {
            if !cards.isEmpty {
                Picker(L("Карточка"),selection:Binding(get:{card.id},set:{sampleID = $0})) {
                    ForEach(cards) { Text($0.title).tag($0.id) }
                }
            } else { Text(L("Пример задачи")).font(.headline) }
            let access = writing ? L("с изменением файлов") : L("только чтение")
            let previewWorker = mode == .automatic && writing != card.allowsFileEdits(in:working,worker:card.engine.other)
                ? " · " + card.engine.rawValue : ""
            Text(L("Первый запрос%@ · %@",previewWorker,access)).font(.headline)
            ScrollView { Text(working.render(card:card,project:project.name,command:command,writing:writing,documents:store.documentContext(card))).font(.system(.body,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(12) }
                .background(Color.panel,in:RoundedRectangle(cornerRadius:8))
            Text(L("Отправленные запросы каждого шага доступны в истории карточки.")).font(.caption).foregroundStyle(Color.muted)
        }.frame(maxHeight:.infinity,alignment:.top)
    }
}
