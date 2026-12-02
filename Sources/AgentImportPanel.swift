import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Диалоги Finder для обмена агентами. Экспорт предупреждает, что файл содержит тексты владельца.
enum AgentFile {
    static var type: UTType? {
        UTType(AgentTransfer.typeIdentifier) ?? UTType(filenameExtension:AgentTransfer.fileExtension)
    }

    @MainActor static func choose() -> URL? {
        let dialog = NSOpenPanel()
        dialog.canChooseDirectories = false
        dialog.allowsMultipleSelection = false
        dialog.message = L("Выбери файл агента .") + AgentTransfer.fileExtension + L(". Файлы прежнего расширения .buroagent тоже читаются.")
        dialog.prompt = L("Открыть")
        if let type { dialog.allowedContentTypes = [type,.json] }
        dialog.allowsOtherFileTypes = true
        guard dialog.runModal() == .OK else { return nil }
        return dialog.url
    }

    /// Возвращает false, если владелец отменил диалог: доска и файлы при этом не меняются.
    @MainActor static func save(_ agent: Area) throws -> Bool {
        let bytes = try AgentTransfer.data(for:agent)
        let dialog = NSSavePanel()
        dialog.nameFieldStringValue = AgentTransfer.filename(for:agent)
        dialog.message = L("Файл содержит все настройки агента, включая твои указания и тексты промптов. Передавай его только тем, кому доверяешь.")
        dialog.prompt = L("Экспортировать")
        if let type { dialog.allowedContentTypes = [type] }
        dialog.allowsOtherFileTypes = true
        guard dialog.runModal() == .OK, let url = dialog.url else { return false }
        try bytes.write(to:url,options:.atomic)
        return true
    }
}

/// Предпросмотр файла агента до изменения доски: что именно получит владелец и что было заменено.
struct AgentImportPanel: View {
    @ObservedObject var store: Workspace
    let project: Project
    let source: AgentImport
    let imported: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @ViewState private var areaName: String
    @ViewState private var personName: String
    @ViewState private var acceptsAutomatic = false
    @ViewState private var issue = ""

    init(store: Workspace, project: Project, source: AgentImport, imported: @escaping (UUID) -> Void) {
        self.store = store
        self.project = project
        self.source = source
        self.imported = imported
        _areaName = State(initialValue:source.agent.name)
        _personName = State(initialValue:source.agent.agent)
    }

    private var preview: Area {
        var value = source.resolved(acceptingAutomaticApprovals:acceptsAutomatic)
        value.name = areaName.trim
        value.agent = personName.trim
        return value
    }
    private var ready: Bool { !areaName.trim.isEmpty && !personName.trim.isEmpty }

    private func add() {
        issue = ""
        do {
            let id = try store.importAgent(preview,into:project.id)
            imported(id)
            dismiss()
        } catch { issue = error.localizedDescription }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack { Text(L("Импорт агента")).font(.title.bold()); Spacer(); Text(project.name).foregroundStyle(Color.muted) }
            ScrollView {
                VStack(alignment:.leading,spacing:15) {
                    identity
                    Divider().overlay(Color.rule)
                    work
                    Divider().overlay(Color.rule)
                    engines
                    if !source.notes.isEmpty {
                        Divider().overlay(Color.rule)
                        replacements
                    }
                    Divider().overlay(Color.rule)
                    prompts
                }.frame(maxWidth:.infinity,alignment:.leading).padding(2)
            }
            if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true) }
            HStack {
                Text(L("Агент добавится в каталог и в проект «%@». Запуск не выполняется.",project.name))
                    .font(.caption).foregroundStyle(Color.muted)
                Spacer()
                Button(L("Отмена")){ dismiss() }.buttonStyle(SoftButton()).keyboardShortcut(.cancelAction)
                Button(L("Добавить агента"),action:add).buttonStyle(SolidButton()).disabled(!ready).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width:min(680,(NSScreen.main?.visibleFrame.width ?? 1050)-70),
                            height:min(700,(NSScreen.main?.visibleFrame.height ?? 820)-85))
            .background(Color.paper).foregroundStyle(Color.ink)
    }

    private var identity: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:12) {
                Portrait(key:preview.photo,size:49).padding(3)
                    .overlay(Circle().stroke(preview.tint,lineWidth:1.2))
                VStack(alignment:.leading,spacing:6) {
                    LabeledContent(L("Исполнитель")) { TextField(L("Имя исполнителя"),text:$personName) }
                    LabeledContent(L("Область")) { TextField(L("Например, разработка"),text:$areaName) }
                }
            }
            HStack(spacing:10) {
                Label(kindTitle(preview.kind),systemImage:preview.kind.symbol)
                RoundedRectangle(cornerRadius:4).fill(preview.tint).frame(width:22,height:14)
                    .overlay(RoundedRectangle(cornerRadius:4).stroke(Color.hairline))
                Text(preview.tileRGB == nil ? L("Цвет профиля") : L("Цвет блока #%06X",preview.tileRGB ?? 0))
                if let app = source.app { Text(L("· Файл из версии ") + app).foregroundStyle(Color.muted) }
            }.font(.caption)
        }
    }

    private var work: some View {
        let mode = preview.team ?? .single
        let engine = preview.defaultEngine ?? .codex
        return VStack(alignment:.leading,spacing:6) {
            Text(L("Работа Codex и Claude")).font(.headline)
            Text(mode.title)
            LabeledContent(L("Движок по умолчанию"),value:engine.rawValue)
            if preview.team == nil {
                Text(L("Режим в файле не задан: применяется «%@».",TeamMode.single.title)).font(.caption).foregroundStyle(Color.muted)
            }
            if !mode.isSingle {
                let first = mode == .peerReview ? (preview.reviewWorker ?? .codex) : engine
                Text(mode.detail(first:first,limit:TeamMode.count(preview.rounds)))
                    .font(.caption).foregroundStyle(Color.muted)
            }
            if let rounds = preview.rounds, mode != .rounds {
                Text(L("Максимум раундов: %d",rounds)).font(.caption).foregroundStyle(Color.muted)
            }
            if let worker = preview.reviewWorker, mode != .peerReview {
                Text(L("Исполнитель в режиме с рецензентом: ") + worker.rawValue).font(.caption).foregroundStyle(Color.muted)
            }
        }
    }

    private var engines: some View {
        VStack(alignment:.leading,spacing:8) {
            Text(L("Модели и подтверждения")).font(.headline)
            ForEach(Engine.allCases) { engine in
                let settings = preview[defaultsFor:engine]
                VStack(alignment:.leading,spacing:3) {
                    Text(engine.rawValue).font(.callout.weight(.semibold))
                    HStack(spacing:6) {
                        Image(systemName:"cpu").foregroundStyle(Color.pine)
                        Text(ChatModels.title(settings.model,for:engine))
                        Text("·").foregroundStyle(Color.muted)
                        Text(L("Усиление: ") + (settings.effort?.title ?? L("Авто")))
                        if source.uncheckedModels.contains(engine) {
                            Text(L("модель не проверена")).foregroundStyle(.orange)
                        }
                    }.font(.caption)
                    HStack(spacing:6) {
                        Image(systemName:"checkmark.shield").foregroundStyle(Color.pine)
                        Text(L("Подтверждения: ") + preview.approvalPolicy(for:engine).title)
                        if source.automaticApprovals.contains(engine) {
                            Text(L("· в файле «%@»",AgentApprovalPolicy.automatic.title)).foregroundStyle(.orange)
                        }
                    }.font(.caption)
                }.padding(9).frame(maxWidth:.infinity,alignment:.leading)
                    .background(Color.panel,in:RoundedRectangle(cornerRadius:8))
            }
            if !source.automaticApprovals.isEmpty {
                Toggle(L("Принять «%@» из файла",AgentApprovalPolicy.automatic.title),isOn:$acceptsAutomatic)
                    .accessibilityIdentifier("accept-automatic-approvals")
                Text(L("Без этого выбора автоподтверждение заменяется на «%@». Запрет запросов переносится как есть.",AgentApprovalPolicy.onRequest.title))
                    .font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            }
        }
    }

    private var replacements: some View {
        VStack(alignment:.leading,spacing:6) {
            Text(L("Замены при чтении файла")).font(.headline)
            ForEach(Array(source.notes.enumerated()),id:\.offset) { _,note in
                Label(note,systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal:false,vertical:true)
            }
        }
    }

    private func own(_ key: PromptPart) -> Bool {
        key == .rules ? !preview.rules.trim.isEmpty : preview.prompts?[key.rawValue] != nil
    }

    private var prompts: some View {
        VStack(alignment:.leading,spacing:10) {
            Text(L("Указания и промпты")).font(.headline)
            Text(L("Тексты показаны дословно, переменные вида {{history}} не подставляются."))
                .font(.caption).foregroundStyle(Color.muted)
            ForEach(PromptPart.allCases) { key in
                let custom = own(key)
                VStack(alignment:.leading,spacing:4) {
                    HStack(spacing:6) {
                        Text(key.title).font(.callout.weight(.semibold))
                        Text(custom ? L("своё") : L("по умолчанию")).font(.caption2.weight(.semibold))
                            .padding(.horizontal,6).padding(.vertical,2)
                            .background((custom ? Color.pine : Color.muted).opacity(0.16),in:Capsule())
                        Spacer(minLength:0)
                    }
                    if key == .template && custom {
                        Label(L("Шаблон задаёт состав задания, которое получает CLI. Прочитай его целиком."),systemImage:"doc.text.magnifyingglass")
                            .font(.caption).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
                    }
                    Text(preview.prompt(key)).font(.system(size:11,design:.monospaced)).textSelection(.enabled)
                        .frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
                }.padding(9)
                    .background(Color.panel,in:RoundedRectangle(cornerRadius:8))
                    .overlay(RoundedRectangle(cornerRadius:8)
                        .stroke(key == .template && custom ? Color.orange.opacity(0.7) : Color.hairline))
            }
        }
    }

    private func kindTitle(_ kind: RoleKind) -> String {
        switch kind {
        case .support: return L("Профиль: поддержка")
        case .development: return L("Профиль: разработка")
        case .marketing: return L("Профиль: маркетинг")
        case .custom: return L("Профиль: свой")
        }
    }
}
