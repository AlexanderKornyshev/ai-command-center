import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct FormShell<Content:View>: View {
    @Environment(\.dismiss) var dismiss
    let title:String, action:String, enabled:Bool, save:()->Void
    var scrolls = false
    @ViewBuilder var content:()->Content
    var body: some View {
        VStack(alignment:.leading,spacing:17) {
            Text(title).font(.title2.bold())
            if scrolls {
                ScrollView { VStack(alignment:.leading,spacing:15) { content() }.frame(maxWidth:.infinity,alignment:.leading).padding(2) }
                    .frame(height:min(550,(NSScreen.main?.visibleFrame.height ?? 800)-175))
            } else { content() }
            HStack { Spacer(); Button(L("Отмена")){ dismiss() }.keyboardShortcut(.cancelAction)
                Button(action){ save(); dismiss() }.buttonStyle(SolidButton()).disabled(!enabled).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width:scrolls ? 570 : 480).foregroundStyle(Color.ink).background(Color.paper)
    }
}
struct ProjectForm: View {
    @ViewState var name = ""
    @ViewState var folder = ""
    let save:(String,String)->Void
    var body: some View {
        FormShell(title:L("Новый проект"),action:L("Добавить"),enabled:!name.trim.isEmpty && !folder.isEmpty,save:{ save(name.trim,folder) }) {
            Button(L("Выбрать папку проекта…")) {
                let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false
                if p.runModal() == .OK, let url = p.url { folder = url.standardizedFileURL.path; if name.isEmpty { name = url.lastPathComponent } }
            }
            if !folder.isEmpty { Text(folder).font(.caption).textSelection(.enabled) }
            TextField(L("Название проекта"),text:$name)
        }
    }
}
struct AreaForm: View {
    @ViewState var value: Area
    let save:(Area)->Void
    init(existing:Area?,save:@escaping(Area)->Void) { _value = State(initialValue:existing ?? Area(name:"",agent:"",kind:.custom)); self.save = save }
    var body: some View {
        FormShell(title:L("Настройки агента"),action:L("Сохранить"),enabled:!value.name.trim.isEmpty && !value.agent.trim.isEmpty,save:{ save(value) },scrolls:true) {
            VStack(alignment:.leading,spacing:6) {
                Text(L("Аватар")).font(.headline)
                LazyVGrid(columns:[GridItem(.adaptive(minimum:63),spacing:8)],spacing:10) {
                    ForEach(Portrait.options,id:\.key) { option in
                        Button { value.portrait = option.key } label: {
                            VStack(spacing:4) {
                                Portrait(key:option.key,size:42).padding(2).overlay(Circle().stroke(value.photo == option.key ? Color.pine : .clear,lineWidth:2))
                                Text(option.name).font(.caption2).foregroundStyle(value.photo == option.key ? Color.pine : Color.muted)
                            }
                        }.buttonStyle(.plain).accessibilityLabel(option.name)
                            .accessibilityAddTraits(value.photo == option.key ? .isSelected : [])
                    }
                }
            }
            LabeledContent(L("Область")) { TextField(L("Например, техподдержка"),text:$value.name) }
            LabeledContent(L("Исполнитель")) { TextField(L("Имя исполнителя"),text:$value.agent) }
            Picker(L("Профиль"),selection:$value.kind) {
                Text(L("Поддержка")).tag(RoleKind.support); Text(L("Разработка")).tag(RoleKind.development); Text(L("Маркетинг")).tag(RoleKind.marketing); Text(L("Свой")).tag(RoleKind.custom)
            }
            if value.kind != .development {
                Toggle(L("Изменение файлов"),isOn:Binding(
                    get:{ value.canEditProjectFiles },
                    set:{ value.projectFileEdits = $0 ? true : nil }
                )).accessibilityIdentifier("agent-project-file-edits")
            }
            HStack {
                ColorPicker(L("Цвет блока"),selection:Binding(get:{ value.tint },set:{ value.setTint($0) }),supportsOpacity:false)
                Spacer()
                Button(L("Цвет профиля")){ value.tileRGB = nil }.disabled(value.tileRGB == nil)
            }
            Divider()
            Text(L("Подтверждения по умолчанию для чатов")).font(.headline)
            ForEach(Engine.allCases) { engine in
                Picker(engine.rawValue,selection:Binding(get:{ value.approvalPolicy(for:engine) },set:{ policy in
                    value.setApprovalPolicy(policy,for:engine)
                })) {
                    ForEach(AgentApprovalPolicy.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.menu)
            }
            Divider()
            Picker(L("Движок по умолчанию"),selection:Binding(get:{ value.defaultEngine ?? .codex },set:{ value.defaultEngine = $0 })) {
                ForEach(Engine.allCases) { Text($0.rawValue).tag($0) }
            }
            Text(L("Модели по умолчанию")).font(.headline)
            ForEach(Engine.allCases) { engine in
                let settings = value[defaultsFor:engine]
                let model = settings.model ?? ChatModels.choices(engine).first?.id
                HStack {
                    Text(engine.rawValue).frame(width:88,alignment:.leading)
                    ChatModelPicker(engine:engine,selection:model,usesDefault:settings.model == nil) { pick in
                        value.setDefaultModel(pick,for:engine)
                    }
                    Spacer()
                    ChatEffortPicker(engine:engine,model:model,selection:Binding(
                        get:{ settings.effort.map(EffortChoice.level) ?? .automatic },
                        set:{ choice in
                            if case .level(let level) = choice { value[defaultsFor:engine].effort = level }
                            else { value[defaultsFor:engine].effort = nil }
                        }))
                    if !ChatModels.speeds(for:engine,model:model).isEmpty {
                        ChatSpeedPicker(engine:engine,model:model,selection:Binding(
                            get:{ settings.speed.map(SpeedChoice.tier) ?? .standard },
                            set:{ choice in
                                if case .tier(let tier) = choice { value[defaultsFor:engine].speed = tier }
                                else { value[defaultsFor:engine].speed = nil }
                            }))
                    }
                }
            }
            Picker(L("Работа Codex и Claude"),selection:Binding(get:{ value.team ?? .single },set:{ value.team = $0 })) {
                ForEach(TeamMode.allCases) { Text($0.title).tag($0) }
            }
            if value.team == .peerReview {
                Picker(L("Выполняет работу"),selection:Binding(get:{ value.reviewWorker ?? .codex },set:{ value.reviewWorker = $0 })) {
                    ForEach(Engine.allCases) { Text($0.rawValue).tag($0) }
                }
                LabeledContent(L("Пишет рецензию"),value:(value.reviewWorker ?? .codex).other.rawValue)
            }
            if value.team == .rounds {
                Stepper(L("Максимум раундов: ") + String(TeamMode.count(value.rounds)),value:Binding(get:{ TeamMode.count(value.rounds) },set:{ value.rounds = $0 }),in:TeamMode.limits)
                Text(L("Как только выводы совпадут, в карточке появится итоговый ответ.")).font(.caption)
            }
            Text(L("Знания и указания владельца")).font(.headline)
            TextEditor(text:$value.rules).scrollContentBackground(.hidden).font(.body).frame(height:110).padding(6).background(Color.panel,in:RoundedRectangle(cornerRadius:8))
            Text(L("Оба исполнителя получают эти указания при запуске задачи в этой области.")).font(.caption).foregroundStyle(Color.muted)
        }
    }
}
extension String { var trim: String { trimmingCharacters(in:.whitespacesAndNewlines) } }
struct CardForm: View {
    let project:Project
    @ViewState var area:UUID
    @ViewState var name = ""
    @ViewState var detail = ""
    @ViewState private var descriptionEditor = MessageEditor.Handle()
    @ViewState var files: [AttachmentInput] = []
    @ViewState var saving = false
    @ViewState var readingDrop = false
    @ViewState var issue = ""
    @ObservedObject var voice:Voice
    @Environment(\.dismiss) var dismiss
    /// Последний флаг говорит, нужно ли сразу отдать задачу исполнителю.
    let save:(String,String,UUID,[AttachmentInput],Bool) async throws -> Void
    private var hasContent: Bool { !name.trim.isEmpty || !detail.trim.isEmpty || !files.isEmpty }
    private var canCreate: Bool { !saving && !readingDrop && !voice.sendPending && (voice.busy || hasContent) }

    private func create(launch: Bool = false) {
        guard canCreate else { return }
        voice.finishForSend {
            guard !readingDrop, hasContent else { return }
            saving = true
            issue = ""
            Task {
                do {
                    let title = name.trim.isEmpty ? (detail.trim.isEmpty ? files.first?.name ?? L("Задача") : String(detail.trim.prefix(85))) : name.trim
                    try await save(title,detail,area,files,launch)
                    dismiss()
                } catch {
                    issue = error.localizedDescription
                    saving = false
                }
            }
        }
    }

    private func add(_ inputs:[AttachmentInput]) {
        for item in inputs {
            if case .file(let url) = item.source, files.contains(where:{ if case .file(let other) = $0.source { return other == url }; return false }) { continue }
            files.append(item)
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack { Text(L("Новая задача")).font(.title.bold()); Spacer(); Text(project.name).foregroundStyle(Color.muted) }
            HStack {
                TextField(L("Название задачи"),text:$name).textFieldStyle(.roundedBorder)
                Picker(L("Агент"),selection:$area) { ForEach(project.areas) { Text($0.agent + " · " + $0.name).tag($0.id) } }.fixedSize()
            }
            HStack { Text(L("Постановка")).font(.headline); Spacer(); Dictate(voice:voice,editor:descriptionEditor) }
            MessageEditor(text:$detail,attach:add,taskForm:true,handle:descriptionEditor).padding(10)
                .frame(minHeight:220,maxHeight:.infinity).background(Color.panel,in:RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).stroke(Color.hairline))
            Text(L("Документы")).font(.headline)
            DocumentPicker(loadingChanged:{ readingDrop = $0 },receive:add)
            if !files.isEmpty {
                ScrollView {
                    VStack(spacing:6) {
                        ForEach(files) { file in
                            HStack { AttachmentIcon(source:file.source,id:file.id); Text(file.name).lineLimit(1); Spacer()
                                Button { files.removeAll { $0.id == file.id } } label:{Image(systemName:"xmark.circle")}.buttonStyle(.plain).help(L("Убрать из задачи")) }
                        }
                    }.padding(4)
                }.frame(height:min(84,CGFloat(files.count)*23+8))
            }
            if let error = voice.issue ?? (issue.isEmpty ? nil : issue) { Text(error).font(.caption).foregroundStyle(.orange) }
            HStack { if saving { ProgressView().controlSize(.small); Text(L("Сохраняю…")) }; Spacer()
                Button(L("Отмена")){ voice.stop(); dismiss() }.buttonStyle(SoftButton()).keyboardShortcut(.cancelAction)
                Button(L("Создать задачу")){ create() }
                    .buttonStyle(SolidButton()).keyboardShortcut(.return,modifiers:.command).disabled(!canCreate)
                Button(L("Создать и в работу")){ create(launch:true) }
                    .buttonStyle(VioletButton()).keyboardShortcut(.return,modifiers:[.command,.shift]).disabled(!canCreate)
                    .accessibilityIdentifier("create-and-launch").help(L("Создать задачу и сразу отдать её исполнителю"))
            }
        }.padding(22).frame(width:min(900,(NSScreen.main?.visibleFrame.width ?? 1050)-70),
                            height:min(700,(NSScreen.main?.visibleFrame.height ?? 820)-85))
            .background(Color.paper).foregroundStyle(Color.ink).disabled(saving).interactiveDismissDisabled(saving)
    }
}
