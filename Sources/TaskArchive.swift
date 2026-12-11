import SwiftUI

struct ProjectSettings: View {
    @Environment(\.dismiss) private var dismiss
    let project: Project
    let save: (Int?, Bool) -> Bool
    @ViewState private var fullAccess: Bool
    @ViewState private var enabled: Bool
    @ViewState private var days: String

    init(project: Project, save: @escaping (Int?, Bool) -> Bool) {
        self.project = project; self.save = save
        _fullAccess = State(initialValue:project.fullAccessForNewTasks == true)
        _enabled = State(initialValue:project.archiveAfterDays != nil)
        _days = State(initialValue:String(project.archiveAfterDays ?? 30))
    }

    var body: some View {
        let value = Int(days.trim).flatMap { (1...36500).contains($0) ? $0 : nil }
        VStack(alignment:.leading,spacing:16) {
            Text(L("Настройки проекта…")).font(.title2.bold())
            Text(project.name).font(.headline).foregroundStyle(Color.muted)
            VStack(alignment:.leading,spacing:4) {
                Toggle(L("Полный доступ"),isOn:$fullAccess)
                    .accessibilityIdentifier("project-full-access")
                Text(L("Новые задачи с правом записи запускаются без файловой песочницы и занимают общую очередь записи."))
                    .font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            }
            Divider()
            Toggle(L("Автоархивация завершённых задач"),isOn:$enabled)
            if enabled {
                LabeledContent(L("Дней после последнего изменения")) {
                    TextField("30",text:$days).textFieldStyle(.roundedBorder).frame(width:90)
                        .accessibilityIdentifier("project-archive-days")
                }
                Text(L("В архив попадут задачи из «Готово» без черновиков и непросмотренных результатов."))
                    .font(.callout).foregroundStyle(Color.muted)
            }
            HStack {
                Spacer()
                Button(L("Отмена")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Сохранить")) {
                    if save(enabled ? value : nil,fullAccess) { dismiss() }
                }.buttonStyle(SolidButton()).keyboardShortcut(.defaultAction).disabled(enabled && value == nil)
            }
        }.padding(24).frame(width:490).foregroundStyle(Color.ink).background(Color.paper)
    }
}

struct ArchivePanel: View {
    private struct Request: Equatable {
        let project: UUID?
        let query: String
        let page: Int
        let revision: Int
    }

    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: Workspace
    let restore: (Card) -> Void
    @ViewState private var project: UUID?
    @ViewState private var selection: UUID?
    @ViewState private var query = ""
    @ViewState private var page = 0
    @ViewState private var rows: [ArchivedTaskRow] = []
    @ViewState private var canAdvance = false
    @ViewState private var selectedTask: Card?
    @ViewState private var restoreArea: UUID?
    @ViewState private var issue: String?
    private let pageSize = 50

    init(store: Workspace, project: UUID?, initialCard: UUID?, restore: @escaping (Card) -> Void) {
        self.store = store; self.restore = restore
        _project = State(initialValue:initialCard.flatMap { store.archivedCard($0)?.project } ?? project)
        _selection = State(initialValue:initialCard)
    }

    var body: some View {
        let request = Request(project:project,query:query.trim,page:page,revision:store.archiveRevision)
        VStack(spacing:0) {
            HStack(spacing:12) {
                Label(L("Архив задач"),systemImage:"archivebox").font(.title2.weight(.semibold))
                Spacer()
                Picker(L("Проект"),selection:$project) {
                    Text(L("Все проекты")).tag(UUID?.none)
                    ForEach(store.board.projects) { project in Text(project.name).tag(Optional(project.id)) }
                }.labelsHidden().frame(maxWidth:200).accessibilityLabel(L("Проект"))
                HStack(spacing:6) {
                    Image(systemName:"magnifyingglass").foregroundStyle(Color.muted)
                    TextField(L("Поиск по задачам и переписке"),text:$query).textFieldStyle(.plain)
                        .accessibilityIdentifier("archive-search")
                }.padding(7).frame(width:245).background(Color.panel,in:RoundedRectangle(cornerRadius:7))
                Button(L("Закрыть")) { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(16)
            Divider()
            HStack(spacing:0) {
                archiveList.frame(width:315)
                Divider()
                if let task = selectedTask { preview(task).id(task.id) }
                else {
                    ContentUnavailableView(L("Выбери задачу в архиве"),systemImage:"bubble.left.and.text.bubble.right")
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            }
        }.frame(minWidth:900,idealWidth:1080,minHeight:590,idealHeight:720)
        .foregroundStyle(Color.ink).background(Color.paper)
        .onChange(of:project) { _,_ in page = 0; selection = nil }
        .onChange(of:query) { _,_ in page = 0; selection = nil }
        .task(id:request) {
            if !request.query.isEmpty {
                do { try await Task.sleep(for:.milliseconds(160)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            refresh(request)
        }
        .onChange(of:selection,initial:true) { _,id in
            selectedTask = nil
            restoreArea = nil
            if let id {
                do {
                    selectedTask = try store.archivedCardForDisplay(id)
                    if let task = selectedTask, store.area(for:task) != nil { restoreArea = task.area }
                } catch { issue = error.localizedDescription }
            }
        }
        .alert(L("Архив задач"),isPresented:Binding(get:{ issue != nil },set:{ if !$0 { issue = nil } })) {
            Button(L("Понятно")) { issue = nil }
        } message:{ Text(issue ?? "") }
    }

    private var archiveList: some View {
        VStack(spacing:0) {
            if rows.isEmpty {
                ContentUnavailableView(query.trim.isEmpty ? L("В архиве пока нет задач") : L("Задачи не найдены"),
                                       systemImage:query.trim.isEmpty ? "archivebox" : "magnifyingglass")
                    .frame(maxHeight:.infinity)
            } else {
                List(selection:$selection) {
                    ForEach(rows) { row in
                        VStack(alignment:.leading,spacing:6) {
                            Text(row.title).font(.callout.weight(.medium)).lineLimit(3)
                            HStack {
                                let projectName = store.board.projects.first { $0.id == row.project }?.name ?? L("Без проекта")
                                Text(row.reference.isEmpty ? projectName : row.reference + " · " + projectName).lineLimit(1)
                                Spacer(minLength:4)
                                Text(row.date,format:.dateTime.day().month().year()).fixedSize()
                            }.font(.caption).foregroundStyle(Color.muted)
                        }.padding(.vertical,4).tag(row.id)
                        .contextMenu {
                            Button("Открыть задачу") { selection = row.id }
                            Button("Удалить задачу…",role:.destructive) { store.confirmRemoval(row.id) }
                        }
                    }
                }.listStyle(.sidebar).accessibilityIdentifier("archive-results")
            }
            if page > 0 || canAdvance {
                Divider()
                HStack {
                    Button { page -= 1 } label: { Image(systemName:"chevron.backward") }
                        .disabled(page == 0).accessibilityLabel(L("Предыдущая страница"))
                    Spacer()
                    Text(L("Страница %d",page+1)).monospacedDigit()
                    Spacer()
                    Button { page += 1 } label: { Image(systemName:"chevron.forward") }
                        .disabled(!canAdvance).accessibilityLabel(L("Следующая страница"))
                }.buttonStyle(.borderless).padding(10)
            }
        }.background(Color.sidebar)
    }

    private func preview(_ task: Card) -> some View {
        let project = store.board.projects.first { $0.id == task.project }
        let area = store.area(for:task)
        let documents = store.viewerItems((task.documents ?? []) + (task.draftDocuments ?? []),for:task)
        return VStack(alignment:.leading,spacing:10) {
            HStack(alignment:.top,spacing:12) {
                VStack(alignment:.leading,spacing:6) {
                    Text(task.title).font(.title2.weight(.semibold)).textSelection(.enabled)
                    let labels = [project?.name,area?.agent ?? task.archivedAgent,task.stage.title].compactMap { $0 }
                    Text(labels.joined(separator:" · ")).font(.caption).foregroundStyle(Color.muted)
                    if let date = task.archivedAt {
                        Text(L("В архиве с %@",date.formatted(date:.abbreviated,time:.shortened)))
                            .font(.caption).foregroundStyle(Color.muted)
                    }
                }
                Spacer()
                Button {
                    do { restore(try store.restoreCard(task.id,to:restoreArea)) }
                    catch { issue = error.localizedDescription }
                } label:{ Label(L("Вернуть на доску"),systemImage:"arrow.uturn.backward") }
                    .buttonStyle(SolidButton()).disabled(restoreArea == nil)
                    .accessibilityIdentifier("restore-archived-task")
            }
            if area == nil {
                if let project, !project.areas.isEmpty {
                    Picker(L("Агент для восстановления"),selection:$restoreArea) {
                        Text(L("Выбери агента")).tag(UUID?.none)
                        ForEach(project.areas) { area in Text(area.agent + " · " + area.name).tag(Optional(area.id)) }
                    }
                } else {
                    Text(L("Добавь агента в проект, чтобы вернуть задачу на доску."))
                        .font(.callout).foregroundStyle(Color.muted)
                }
            }
            if !task.draft.isEmpty {
                DisclosureGroup(L("Черновик")) {
                    ScrollView { Text(task.draft).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
                        .frame(maxHeight:105)
                }
            }
            if !documents.isEmpty {
                DisclosureGroup(L("Вложения")) {
                    ScrollView { DocumentGallery(items:documents) }.frame(maxHeight:160)
                }
            }
            CardConversation(card:task,area:area,projectFolder:project?.folder ?? "",profile:store.profile,
                             emptyMessage:L("Переписка пуста."))
        }.padding(16).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }

    private func refresh(_ request: Request) {
        do {
            let found = try store.archivedRows(project:request.project,query:request.query,limit:pageSize+1,offset:request.page*pageSize)
            if found.isEmpty, request.page > 0 { page = max(0,request.page-1); return }
            rows = Array(found.prefix(pageSize))
            if let id = selection, !rows.contains(where:{ $0.id == id }) {
                selection = nil
                selectedTask = nil
            }
            canAdvance = found.count > pageSize
        } catch { issue = error.localizedDescription }
    }
}
