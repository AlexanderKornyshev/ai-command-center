import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum Panel: Identifiable {
    case project, area(UUID?), catalogueAgent(UUID), prompts(UUID), remove(UUID), newCard(Stage), mobile, importAgent, coordinator, statistics(UUID?), background
    case trash, ubuntuJobs, quickStart
    case archive(UUID?), projectSettings(UUID), projectConnections(UUID)
    var id: String { String(describing:self) }
}
private extension ProjectStatus {
    var title: String { self == .running ? L("Задачи выполняются") : L("Есть непросмотренные результаты") }
    var symbol: String { self == .running ? "arrow.clockwise" : "circle.fill" }
}
struct Desk: View {
    @ObservedObject var store: Workspace
    @ObservedObject var agents: Agents
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject var voice = Voice()
    @StateObject private var coordinator = Coordinator()
    @ViewState private var projectID: UUID?
    @ViewState private var areaID: UUID?
    @ViewState private var selection: UUID?
    @ViewState private var panel: Panel?
    @ViewState private var query = ""
    @ViewState private var attention = false
    @ViewState private var importMessage = ""
    @ViewState private var pendingAgent: AgentImport?
    /// Место карточки в очереди «На проверке» после того, как её результат стал просмотренным.
    /// Ключ порядка — дата результата, пока он был непросмотренным: щелчок по верхней задаче
    /// отмечает её просмотренной, но не уводит вниз столбца и не сдвигает соседние карточки.
    @ViewState private var reviewAnchors: [UUID:Date] = [:]
    @ViewState private var archiveScheduleVersion = 0
    @AppStorage("lastProject") private var lastProject = ""
    @AppStorage("lastCard") private var lastCard = ""
    @AppStorage("showCompletedColumn") private var showCompletedColumn = true
    @AppStorage("collapseEmptyColumns") private var collapseEmptyColumns = false
    /// Столбцы, свёрнутые вручную щелчком по заголовку: этап -> состояние, отличное от автоматического.
    @AppStorage("collapsedColumns") private var collapsedColumnsRaw = ""
    let initialCard: UUID?
    init(store: Workspace, agents: Agents, initialArea: UUID? = nil, initialCard: UUID? = nil) {
        self.store = store; self.agents = agents; self.initialCard = initialCard
        _areaID = State(initialValue:initialArea)
    }
    var project: Project? { store.board.projects.first { $0.id == projectID } ?? store.board.projects.first }
    private var taskIndex: DeskTaskIndex { store.deskTasks(for:agents,anchors:reviewAnchors) }
    private func scope(in project: Project) -> DeskTaskScope {
        guard let areaID else { return .project(project.id) }
        return .area(areaID)
    }
    private var visibleColumns: [Stage] {
        if attention { return [.review] }
        return showCompletedColumn ? Stage.columns : Stage.columns.filter { $0 != .done }
    }
    private var collapseOverrides: [String:Bool] {
        (try? JSONDecoder().decode([String:Bool].self,from:Data(collapsedColumnsRaw.utf8))) ?? [:]
    }
    /// Дата результата, по которой карточка стоит в начале столбца проверки: непросмотренный результат
    /// или запомненное место уже просмотренного.
    static func reviewDate(_ card: Card, anchors: [UUID:Date]) -> Date? {
        if let id = card.unreadResultID { return card.date(of:id) ?? card.updated }
        return anchors[card.id]
    }
    /// Порядок столбца «На проверке»: результаты, которых владелец ещё не видел или открыл только что,
    /// идут от свежего к давнему, остальные задачи ниже.
    static func reviewOrder(_ items: [Card], anchors: [UUID:Date]) -> [Card] {
        let queue = items.compactMap { card in reviewDate(card,anchors:anchors).map { (card:card, resultDate:$0) } }
            .sorted { $0.resultDate > $1.resultDate }
        return queue.map(\.card) + items.filter { reviewDate($0,anchors:anchors) == nil }
    }
    private func reviewDate(_ card: Card) -> Date? { Self.reviewDate(card,anchors:reviewAnchors) }
    /// Задачи столбца проверки: пока карточка в нём, её место в очереди сохраняется.
    /// Запуск уводит задачу на другой этап, поэтому следующий результат снова встаёт по своей дате.
    private var reviewIDs: Set<UUID> {
        project.map { taskIndex.reviewIDs[$0.id,default:[]] } ?? []
    }
    /// Непросмотренный результат открытой карточки. Место в очереди запоминается заранее:
    /// кнопка «Отметить просмотренным» и переход по разделам карточки не должны менять порядок столбца.
    private var openUnread: [UUID:Date] {
        guard let id = selection, let card = store.workingCard(id), card.project == project?.id, card.onWorkingBoard,
              agents.stage(for:card) == .review, let date = reviewDate(card) else { return [:] }
        return [id:date]
    }
    /// Столбец с работающим агентом не сворачивается: владельцу нужно видеть ход выполнения.
    private func toggleFold(_ stage: Stage, group: DeskLane) {
        guard !group.working else { return }
        let automatic = collapseEmptyColumns && group.isEmpty
        var overrides = collapseOverrides
        let value = !(overrides[stage.rawValue] ?? automatic)
        overrides[stage.rawValue] = value == automatic ? nil : value
        collapsedColumnsRaw = (try? JSONEncoder().encode(overrides)).flatMap { String(data:$0,encoding:.utf8) } ?? ""
    }
    var boardTitle: String {
        return attention ? L("На проверке") : (project?.areas.first { $0.id == areaID }?.name ?? L("Доска задач"))
    }
    func reset(_ id:UUID?) { if project?.id != id { selection = nil }; projectID = id; areaID = nil; attention = false; query = ""; importMessage = "" }
    private func openCard(_ card: Card) {
        if card.archivedAt != nil { panel = .archive(card.id); return }
        guard let card = store.workingCard(card.id) else { return }
        if selection != card.id, let resultID = card.unreadResultID {
            // Место в очереди запоминается до снятия отметки, иначе карточка уезжает вниз под курсором.
            if let date = reviewDate(card) { reviewAnchors[card.id] = date }
            store.markResultViewed(resultID,on:card.id)
        }
        selection = card.id
    }
    private func openRestored(_ card: Card) {
        panel = nil
        reset(card.project)
        areaID = card.area
        openCard(card)
    }
    private func archiveOverdue() -> Int {
        let kept = selection.map { Set([$0]) } ?? []
        return store.archiveOverdue(keeping:kept,isScheduled:agents.scheduled)
    }
    var body: some View {
        TaskSplit { width in
            HStack(spacing:0) {
                let showsSidebar = width >= 825
                let sidebarWidth: CGFloat = width < 965 ? 164 : 197
                if showsSidebar { sidebar(width:sidebarWidth) }
                if let project {
                    overview(project,compact:!showsSidebar,width:width - (showsSidebar ? sidebarWidth : 0))
                        .contentShape(Rectangle())
                        .dropDestination(for:CatalogueAgentDrag.self) { items,_ in
                            guard let item = items.first else { return false }
                            return store.addAgent(item.id,to:project.id)
                        }
                } else {
                    VStack {
                        Button(L("Добавить проект")) { panel = .project }
                        if !showsSidebar { coordinatorButton; statisticsButton(); taskTools }
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            }
        } detail: {
            if let project, let id = selection, let card = store.workingCard(id), card.project == project.id {
                CardDetail(store:store,agents:agents,voice:voice,project:project,card:card) { peer in
                    if peer.archivedAt != nil { openCard(peer); return }
                    attention = false; query = ""; areaID = peer.area
                    openCard(peer)
                }.id(id)
            } else {
                ContentUnavailableView(L("Выбери задачу на доске"),systemImage:"bubble.left.and.text.bubble.right",
                                       description:Text(L("Здесь откроется её переписка.")))
            }
        }
        .frame(minWidth:980,minHeight:640).foregroundStyle(Color.ink)
        .background(ProjectBackdropView(backdrop:project?.backdrop,workspace:store.file))
        .onAppear {
            projectID = UUID(uuidString:lastProject)
            selection = initialCard ?? UUID(uuidString:lastCard)
            MobileBridge.shared.attach(store:store,agents:agents)
            RemoteMobile.shared.attach(store:store,agents:agents)
        }
        .onChange(of:projectID) { _,id in lastProject = id?.uuidString ?? "" }
        .onChange(of:selection) { _,id in lastCard = id?.uuidString ?? "" }
        .onChange(of:store.archiveRevision) { _,_ in
            if let id = selection, store.workingCard(id) == nil { selection = nil }
            if let id = projectID, !store.board.projects.contains(where:{ $0.id == id }) {
                reset(store.board.projects.first?.id)
            }
        }
        .onChange(of:openUnread,initial:true) { _,value in reviewAnchors.merge(value) { _,new in new } }
        .onChange(of:reviewIDs) { _,ids in reviewAnchors = reviewAnchors.filter { ids.contains($0.key) } }
        .task { await coordinator.monitor(store:store,agents:agents) }
        .task(id:archiveScheduleVersion) {
            while !Task.isCancelled {
                let count = archiveOverdue()
                let delay: Duration = count == Workspace.archiveBatchSize ? .milliseconds(350) : .seconds(300)
                do { try await Task.sleep(for:delay) } catch { return }
            }
        }
        .sheet(item:$panel) { mode in
            switch mode {
            case .project: ProjectForm { name,path in
                if let old = store.board.projects.first(where: { $0.folder == path }) { reset(old.id) }
                else { let item = Project(name:name,folder:path); if store.change({ $0.projects.append(item) }) { reset(item.id) } }
            }
            case .area(let id):
                if let p = project { AreaForm(existing:p.areas.first { $0.id == id }) { area in
                    store.saveAgent(area,in:p.id)
                } }
            case .catalogueAgent(let id):
                if let agent = store.board.agentCatalogue.first(where:{ $0.id == id }) {
                    AreaForm(existing:agent) { updated in store.editCatalogueAgent(id) { $0 = updated } }
                }
            case .prompts(let id):
                if let p = project, let a = p.areas.first(where: { $0.id == id }) {
                    PromptEditor(store:store,project:p,agent:a,voice:voice)
                }
            case .remove(let id):
                if let p = project, let agent = p.areas.first(where: { $0.id == id }) {
                    RemoveAgent(store:store,project:p,agent:agent) {
                        if areaID == id { areaID = nil }
                    }
                }
            case .newCard(let stage):
                if let p = project, let first = p.areas.first { CardForm(project:p,area:areaID ?? first.id,voice:voice) { name,detail,area,files,launch in
                    var card = Card(project:p.id,area:area,title:name,detail:detail,stage:stage)
                    if !launch && files.isEmpty { card.chatRoute = .chatGPT }
                    try await store.saveAttachments(files,for:card,to:.newCard)
                    selection = card.id
                    if launch { agents.launchNewCard(card,store:store) }
                } }
            case .mobile:
                MobileAccessPanel(bridge:MobileBridge.shared)
            case .background:
                ProjectBackgroundPanel(store:store)
            case .coordinator:
                CoordinatorView(store:store,agents:agents,coordinator:coordinator) { card in
                    panel = nil
                    reset(card.project)
                    openCard(card)
                }
            case .trash:
                RemovedCards(store:store,open:openRestored)
            case .quickStart:
                TaskQuickStart()
            case .ubuntuJobs:
                OpenCodeHistory(store:store) { card in
                    panel = nil
                    reset(card.project)
                    openCard(card)
                }
            case .statistics(let scope):
                StatisticsView(store:store,project:scope) { card in
                    if card.archivedAt != nil { panel = .archive(card.id) }
                    else { panel = nil; reset(card.project); openCard(card) }
                }
            case .archive(let id):
                ArchivePanel(store:store,project:project?.id,initialCard:id,restore:openRestored)
            case .projectSettings(let id):
                if let configured = store.board.projects.first(where:{ $0.id == id }) {
                    ProjectSettings(project:configured) { days, fullAccess in
                        guard store.setProjectSettings(archiveAfterDays:days,fullAccessForNewTasks:fullAccess,for:id) else { return false }
                        if days != configured.archiveAfterDays { archiveScheduleVersion &+= 1 }
                        return true
                    }
                }
            case .projectConnections(let id):
                if let configured = store.board.projects.first(where:{ $0.id == id }) {
                    ProjectConnectionSettings(project:configured) { store.setConnections($0,for:id) }
                }
            case .importAgent:
                if let p = project, let pending = pendingAgent {
                    AgentImportPanel(store:store,project:p,source:pending) { id in
                        pendingAgent = nil
                        importMessage = L("Агент добавлен в проект «%@».",p.name)
                        attention = false
                        query = ""
                        areaID = id
                    }
                }
            }
        }
        .alert("AI - Command Center",isPresented:Binding(get:{ store.error != nil || voice.issue != nil },set:{ if !$0 { store.error = nil; voice.issue = nil } })) {
            Button(L("Понятно")){ store.error = nil; voice.issue = nil }
        } message:{ Text(store.error ?? voice.issue ?? "") }
        .onReceive(TaskNotifications.shared.$openID) { id in
            guard let id else { return }
            Task { @MainActor in
                guard TaskNotifications.shared.openID == id else { return }
                TaskNotifications.shared.openID = nil
                if let card = store.workingCard(id) ?? store.archivedCard(id) {
                    panel = nil
                    reset(card.project)
                    openCard(card)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:.init("BuroNew"))) { _ in if project != nil && panel == nil { panel = project?.areas.isEmpty == true ? .area(nil) : .newCard(.inbox) } }
        .onReceive(NotificationCenter.default.publisher(for:.init("BuroProject"))) { _ in if panel == nil { panel = .project } }
        .onReceive(NotificationCenter.default.publisher(for:.init("BuroCoordinator"))) { _ in if panel == nil { panel = .coordinator } }
    }
    private var coordinatorButton: some View {
        Button { panel = .coordinator } label: {
            Label(L("Координатор"),systemImage:"list.bullet.clipboard")
        }.accessibilityIdentifier("open-coordinator")
    }
    @ViewBuilder private var taskTools: some View {
        Button { panel = .ubuntuJobs } label: { Label(L("Задания OpenCode"),systemImage:"list.bullet.rectangle") }
        Button { panel = .trash } label: { Label(L("Корзина"),systemImage:"trash") }
        Button { panel = .quickStart } label: { Label(L("Как начать"),systemImage:"questionmark.circle") }
    }
    private var archiveButton: some View {
        Button { panel = .archive(nil) } label: {
            Label(L("Архив задач"),systemImage:"archivebox")
        }.accessibilityIdentifier("open-task-archive")
    }
    @ViewBuilder private func projectSettingsButton(_ project: Project) -> some View {
        Button { panel = .projectSettings(project.id) } label:{
            Label(L("Настройки проекта…"),systemImage:"gearshape")
        }.accessibilityIdentifier("project-archive-settings")
        Button { panel = .projectConnections(project.id) } label:{
            Label(L("Доступы агентов…"),systemImage:"network")
        }.accessibilityIdentifier("project-agent-connections")
        Divider()
        Button("Убрать проект из Центра…",role:.destructive) {
            store.confirmRemoval(project.id,project:true) { agents.scheduled($0) || (selection == $0 && voice.busy) }
        }
    }
    /// Статистика открывается либо по всей программе, либо сразу по выбранному проекту.
    private func statisticsButton(project: UUID? = nil) -> some View {
        Button { panel = .statistics(project) } label: {
            Label(project == nil ? L("Статистика") : L("Статистика проекта"),systemImage:"chart.bar.xaxis")
        }.accessibilityIdentifier(project == nil ? "open-statistics" : "open-project-statistics")
    }
    private func sidebar(width:CGFloat) -> some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:11) { Mark(); Text("AI - Command\nCenter").font(.system(size:width < 180 ? 15 : 18,weight:.semibold)).lineLimit(2).minimumScaleFactor(0.82).lineSpacing(-2).fixedSize(horizontal:false,vertical:true) }.padding(.bottom,16)
            coordinatorButton.foregroundStyle(Color.pine).padding(.bottom,10)
            statisticsButton().foregroundStyle(Color.pine).padding(.bottom,10)
            archiveButton.foregroundStyle(Color.pine).padding(.bottom,10)
            taskTools.padding(.bottom,12)
            HStack { Text(L("ПРОЕКТЫ")).font(.system(size:10,weight:.bold)).tracking(1.5); Spacer(); Button { panel = .project } label:{ Image(systemName:"plus") }.help(L("Добавить проект")) }.foregroundStyle(Color.faint).padding(.bottom,10)
            ViewThatFits(in:.vertical) {
                VStack(spacing:5) {
                    ForEach(store.board.projects) { p in
                        let status = projectStatus(for:p.id)
                        Button { reset(p.id) } label: { projectRow(p,status:status) }
                            .accessibilityValue(status?.title ?? "")
                            .accessibilityIdentifier("project-" + p.id.uuidString)
                            .contextMenu {
                                Button("Открыть проект") { reset(p.id) }
                                statisticsButton(project:p.id)
                                projectSettingsButton(p)
                            }
                    }
                }.fixedSize(horizontal:false,vertical:true)
                if let project {
                    let status = projectStatus(for:project.id)
                    Menu {
                        projectMenuItems
                    } label: {
                        HStack(spacing:6) { Text(project.name); projectStatusBadge(status) }
                    }.menuStyle(.borderlessButton).help(L("Выбрать проект"))
                        .contextMenu { projectSettingsButton(project) }
                        .accessibilityValue(status?.title ?? "")
                }
            }
            Divider().overlay(Color.rule).padding(.vertical,20)
            Text(L("В ПРОЕКТЕ")).font(.system(size:10,weight:.bold)).tracking(1.5).foregroundStyle(Color.faint).padding(.bottom,11)
            let index = taskIndex
            let total = project.map { index.totals[$0.id,default:0] } ?? 0
            let reviews = project.map { index.reviewIDs[$0.id,default:[]].count } ?? 0
            sideLink(L("Все задачи"),"square.grid.2x2",total) { attention = false; areaID = nil; query = "" }
            sideLink(L("На проверке"),"eye",reviews) { attention = true; areaID = nil; query = "" }
            Divider().overlay(Color.rule).padding(.vertical,15)
            Text(L("АГЕНТЫ")).font(.system(size:10,weight:.bold)).tracking(1.5)
                .foregroundStyle(Color.faint).padding(.bottom,8)
            if store.board.agentCatalogue.isEmpty {
                Text(L("Пока нет агентов")).font(.caption).foregroundStyle(Color.muted)
            } else {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:5) {
                        ForEach(store.board.agentCatalogue) { agent in catalogueRow(agent) }
                    }
                }
            }
            Spacer(minLength:12)
            if let p = project {
                Divider().overlay(Color.rule).padding(.bottom,12)
                UsageLimits()
                Divider().overlay(Color.rule).padding(.bottom,12)
                Text(L("Папка проекта")).font(.caption).foregroundStyle(Color.faint)
                Button { NSWorkspace.shared.open(URL(fileURLWithPath:p.folder)) } label: {
                    HStack { Image(systemName:"folder"); Text(URL(fileURLWithPath:p.folder).lastPathComponent).lineLimit(1); Spacer(); Image(systemName:"arrow.up.right") }
                }.padding(.top,6).help(p.folder)
            }
        }.buttonStyle(.plain).padding(width < 180 ? 12 : 20).frame(width:width).frame(maxHeight:.infinity).background(Color.sidebar).overlay(alignment:.trailing){ Rectangle().fill(Color.hairline).frame(width:1) }.foregroundStyle(Color.ink)
    }
    private func catalogueRow(_ agent: Area) -> some View {
        let assigned = project?.areas.contains { $0.catalogueID == agent.id } == true
        return HStack(spacing:8) {
            Portrait(key:agent.photo,size:25)
            VStack(alignment:.leading,spacing:2) {
                Text(agent.agent).font(.callout.weight(.medium)).lineLimit(1)
                Text(agent.name).font(.caption).foregroundStyle(Color.mutedOnTint).lineLimit(1)
            }
            Spacer(minLength:0)
            if assigned {
                Image(systemName:"checkmark").font(.caption).foregroundStyle(Color.pine)
                    .accessibilityLabel(L("В текущем проекте"))
            }
        }
        .padding(.vertical,5).padding(.trailing,6).padding(.leading,8)
        // Тот же градиент, что на плитке агента: по краю строки видно его цвет, подложка боковой панели остаётся фоном.
        .background(agent.gradient(0.5,base:Color.sidebar),in:RoundedRectangle(cornerRadius:8))
        .overlay(alignment:.leading) { Capsule().fill(agent.tint).frame(width:3).padding(.vertical,3) }
        .clipShape(RoundedRectangle(cornerRadius:8))
        .contentShape(Rectangle())
        .draggable(CatalogueAgentDrag(id:agent.id))
        .help(assigned ? L("В текущем проекте") : L("Перетащи на доску текущего проекта"))
        .contextMenu {
            Button(L("Настройки агента…")) { panel = .catalogueAgent(agent.id) }
            if let p = project, !assigned {
                Button(L("Добавить в текущий проект")) { store.addAgent(agent.id,to:p.id) }
            }
            Button(L("Экспортировать…")) { exportAgent(agent) }
        }
    }
    private func projectRow(_ p: Project, status: ProjectStatus?) -> some View {
        HStack(spacing:8) {
            ProjectIcon(folder:p.folder)
            Text(p.name).fontWeight(.medium).lineLimit(2).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
            projectStatusBadge(status).frame(width:13)
        }
        .padding(.horizontal,10).padding(.vertical,8)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(p.id == project?.id ? Color.pine.opacity(0.14) : .clear,in:RoundedRectangle(cornerRadius:8))
        .contentShape(Rectangle())
    }
    @ViewBuilder private func projectStatusBadge(_ status: ProjectStatus?) -> some View {
        if let status {
            Image(systemName:status.symbol)
                .font(.system(size:status == .running ? 12 : 8,weight:.semibold))
                .foregroundStyle(Color.pine)
                .symbolEffect(.rotate.wholeSymbol,options:.repeating,isActive:status == .running && !reduceMotion)
                .help(status.title)
                .accessibilityHidden(true)
        }
    }
    private func projectStatus(for id: UUID) -> ProjectStatus? {
        taskIndex.statuses[id]
    }
    private var projectMenuItems: some View {
        ForEach(store.board.projects) { p in
            Button { reset(p.id) } label: {
                if let status = projectStatus(for:p.id) {
                    Label(p.name,systemImage:status.symbol).accessibilityLabel(p.name + " · " + status.title)
                } else {
                    Text(p.name)
                }
            }
        }
    }
    private func sideLink(_ label:String,_ icon:String,_ count:Int,_ action:@escaping ()->Void)->some View {
        Button(action:action) { HStack { Image(systemName:icon).frame(width:16); Text(label); Spacer(); Text("\(count)").font(.caption).monospacedDigit().foregroundStyle(Color.faint) }.padding(.vertical,8) }
    }
    private func projectMenu(_ p: Project) -> some View {
        let status = projectStatus(for:p.id)
        return Menu {
            projectMenuItems
            Button(L("Добавить проект…")) { panel = .project }
            Button(L("Папка проекта в Finder")) { NSWorkspace.shared.open(URL(fileURLWithPath:p.folder)) }
            Divider()
            statisticsButton(project:p.id)
            archiveButton
            projectSettingsButton(p)
            Button(L("Все задачи")) { attention = false; areaID = nil; query = "" }
            Button(L("На проверке")) { attention = true; areaID = nil; query = "" }
        } label: {
            HStack(spacing:5) {
                Text(p.name).font(.system(size:23,weight:.semibold)).lineLimit(1)
                projectStatusBadge(status)
                Image(systemName:"chevron.down").font(.caption)
            }
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(horizontal:false,vertical:true)
            .help(L("Проекты и фильтры доски"))
            .accessibilityValue(status?.title ?? "")
    }
    private static let agentTileSpacing: CGFloat = 12
    /// Сколько карточек агентов умещается в полосе без прокрутки.
    /// Узкое окно показывает до трёх тайлов, широкое добирает столько, сколько влезает в удобную ширину:
    /// при фиксированных трёх столбцах четвёртый агент уезжал за край, хотя места хватало.
    static func agentColumns(available: CGFloat, agents: Int) -> Int {
        let free = max(0,available), spacing = agentTileSpacing
        let dense = Int((free + spacing) / (176 + spacing))
        let comfortable = Int((free + spacing) / (300 + spacing))
        return max(2,min(max(agents,1),max(comfortable,min(dense,3))))
    }
    private func overview(_ p: Project, compact: Bool, width: CGFloat) -> some View {
        let padding: CGFloat = width < 720 ? 12 : 18
        let agentColumns = Self.agentColumns(available:width - padding*2,agents:p.areas.count)
        let index = taskIndex
        let scope = scope(in:p)
        let groups = query.isEmpty ? index.groups(scope) : index.groups(scope) {
            (query.isEmpty || ($0.title + " " + $0.reference + " " + $0.detail).localizedCaseInsensitiveContains(query))
        }
        return VStack(alignment:.leading,spacing:18) {
            overviewHeader(p,compact:compact,width:width,index:index)
            VStack(alignment:.leading,spacing:0) {
                agentStrip(p,tasks:index,columns:agentColumns)
            }
            HStack(spacing:12) {
                Text(boardTitle).font(.system(size:width < 645 ? 18 : 22,weight:.semibold)).lineLimit(1).help(boardTitle)
                if areaID != nil || attention { Button { areaID = nil; attention = false } label:{ Image(systemName:"xmark.circle.fill").foregroundStyle(Color.muted) }.buttonStyle(.plain).help(L("Сбросить фильтр")) }
                Spacer()
                starredTasksMenu(index)
                HStack { Image(systemName:"magnifyingglass"); TextField(L("Найти задачу"),text:$query).textFieldStyle(.plain) }.padding(7).frame(width:width < 645 ? 115 : 160).background(Color.panel,in:RoundedRectangle(cornerRadius:7))
            }
            let pending = agents.pending(in:p.id)
            if pending > 0 {
                HStack { ProgressView().controlSize(.small); Text(L("Ожидают разбора: %d",pending)); Spacer(); Button(L("Снять ожидающие")){ agents.clearQueue(in:p.id) } }
            }
            if !importMessage.isEmpty {
                HStack { Text(importMessage); Spacer(); Button { importMessage = "" } label:{ Image(systemName:"xmark") }.buttonStyle(.plain) }.font(.caption)
            }
            let waiting = groups[.awaitingAnswer,default:DeskLane()]
            if !attention && !waiting.isEmpty {
                VStack(alignment:.leading,spacing:8) {
                    Label(L("Ждут ответа · %d",waiting.count),systemImage:Stage.awaitingAnswer.icon)
                        .font(.callout.weight(.semibold)).foregroundStyle(Stage.awaitingAnswer.tint)
                    WaitingTaskStrip(rows:waiting.rows) { row in taskTile(index[row],p:p) }
                        .id(scope)
                }
            }
            boardLanes(p,groups:groups,index:index,serverBoard:false)
        }.padding(padding).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
    private func overviewHeader(_ p: Project, compact: Bool, width: CGFloat, index: DeskTaskIndex) -> some View {
        HStack(alignment:.center) {
            VStack(alignment:.leading,spacing:4) {
                if compact { projectMenu(p).contextMenu { projectSettingsButton(p) } }
                else {
                    Text(p.name).font(.system(size:28,weight:.semibold)).lineLimit(1)
                        .contextMenu { projectSettingsButton(p) }
                }
                Text(L("Агентов: %d   /   Задач: %d",p.areas.count,index.totals[p.id,default:0])).font(.system(size:11,weight:.medium,design:.monospaced)).foregroundStyle(Color.muted) }
            Spacer()
            let waitingAcrossProjects = index.waiting
            if !waitingAcrossProjects.isEmpty {
                Menu {
                    ForEach(waitingAcrossProjects,id:\.self) { row in
                        let card = index[row]
                        let projectName = store.board.projects.first { $0.id == card.project }?.name
                        Button([projectName,card.title].compactMap { $0 }.joined(separator:" · ")) {
                            reset(card.project)
                            openCard(card)
                        }
                    }
                } label: {
                    Label(L("Ждут ответа %d",waitingAcrossProjects.count),systemImage:Stage.awaitingAnswer.icon)
                        .foregroundStyle(Color.orange)
                }.menuStyle(.borderlessButton).fixedSize()
            }
            Menu {
                if compact { coordinatorButton; archiveButton; taskTools }
                statisticsButton()
                statisticsButton(project:p.id)
                projectSettingsButton(p)
                SettingsLink { Label(L("Настройки…"),systemImage:"gearshape") }
                Button(L("Фон проекта…")){ panel = .background }
                Toggle(L("Показывать колонку «Готово»"),isOn:$showCompletedColumn)
                    .accessibilityIdentifier("show-completed-column")
                Toggle(L("Сворачивать столбцы без задач"),isOn:$collapseEmptyColumns)
                    .accessibilityIdentifier("collapse-empty-columns")
                Divider()
                Button(L("Новая рабочая область")){ panel = .area(nil) }
                Button(L("Импортировать агента…")){ openAgentFile(in:p) }
                if compact {
                    let available = store.board.agentCatalogue.filter { agent in
                        !p.areas.contains { $0.catalogueID == agent.id }
                    }
                    Menu(L("Добавить из каталога")) {
                        ForEach(available) { agent in
                            Button(agent.agent + " · " + agent.name) { store.addAgent(agent.id,to:p.id) }
                        }
                    }.disabled(available.isEmpty)
                }
                Button(L("Доступ с телефона…")){ panel = .mobile }
                Button(L("Войти в Claude Code…")) { openClaudeLogin() }
            } label:{ Image(systemName:"ellipsis.circle").font(.title3) }.menuStyle(.borderlessButton).fixedSize()
            Button { panel = .area(nil) } label:{
                if width < 645 { Image(systemName:"person.badge.plus") }
                else { Label(L("Добавить агента"),systemImage:"person.badge.plus") }
            }.buttonStyle(SoftButton()).accessibilityLabel(L("Добавить агента")).help(L("Добавить агента"))
            Button { openAgentFile(in:p) } label:{
                if width < 790 { Image(systemName:"square.and.arrow.down.on.square") }
                else { Label(L("Импортировать агента"),systemImage:"square.and.arrow.down.on.square") }
            }.buttonStyle(SoftButton()).accessibilityLabel(L("Импортировать агента"))
                .help(L("Импортировать агента из файла .") + AgentTransfer.fileExtension)
            Button { panel = .newCard(.inbox) } label:{ Label(L("Новая задача"),systemImage:"plus") }.buttonStyle(SolidButton()).disabled(p.areas.isEmpty)
        }
    }
    private func chooseArea(_ area: Area) {
        areaID = areaID == area.id ? nil : area.id
        attention = false
    }

    private func agentStrip(_ project: Project, tasks: DeskTaskIndex, columns: Int) -> some View {
        let ordered = project.orderedAreas
        return ScrollView(.horizontal,showsIndicators:ordered.count > columns) {
            HStack(spacing:Self.agentTileSpacing) {
                ForEach(Array(ordered.enumerated()),id:\.element.id) { slot,area in
                    agentTile(area,project:project,load:tasks.agentLoads[area.id,default:AgentLoad()],
                              previous:slot > 0 ? ordered[slot-1].id : nil,
                              next:slot+1 < ordered.count ? ordered[slot+1].id : nil)
                        .containerRelativeFrame(.horizontal,count:columns,span:1,spacing:Self.agentTileSpacing)
                }
            }
        }
    }

    private func agentTile(_ area: Area, project: Project, load: AgentLoad, previous: UUID?, next: UUID?) -> some View {
        let moveLeft: (() -> Void)? = previous.map { id in { _ = store.moveAgent(area.id,to:id,in:project.id) } }
        let moveRight: (() -> Void)? = next.map { id in { _ = store.moveAgent(area.id,to:id,in:project.id) } }
        return AreaTile(area:area,load:load,active:areaID == area.id,left:moveLeft,right:moveRight) {
            chooseArea(area)
        } settings:{ panel = .area(area.id) } prompts:{ panel = .prompts(area.id) } export:{ exportAgent(area) } remove:{ panel = .remove(area.id) }
            .draggable(AgentDrag(project:project.id,area:area.id))
            .dropDestination(for:AgentDrag.self) { items,_ in
                guard let item = items.first, item.project == project.id else { return false }
                return store.moveAgent(item.area,to:area.id,in:project.id)
            }
            .dropDestination(for:String.self) { values,_ in
                guard let id = values.first.flatMap(UUID.init(uuidString:)), let card = store.workingCard(id),
                      card.project == project.id, card.onWorkingBoard, card.area != area.id,
                      !agents.scheduled(id) else { return false }
                return store.edit(id) { $0.assign(to:area) }
            }
    }
    private func boardLanes(_ p: Project, groups: [Stage:DeskLane], index: DeskTaskIndex, serverBoard: Bool) -> some View {
        let columns = visibleColumns
        let overrides = collapseOverrides
        let folded = Set(columns.filter { stage in
            let group = groups[stage,default:DeskLane()]
            return !group.working && (overrides[stage.rawValue] ?? (collapseEmptyColumns && group.isEmpty))
        })
        return GeometryReader { geo in
            let available = geo.size.width
            let rows = serverBoard ? [columns] : laneRows(columns,folded:folded,available:available)
            let rowSpacing: CGFloat = 12
            let cardCounts = rows.map { row in
                row.filter { !folded.contains($0) }.map { groups[$0]?.count ?? 0 }.max() ?? 0
            }
            let rowHeights = cardCounts.map { count -> CGFloat in
                if serverBoard { return max(120,geo.size.height-rowSpacing) }
                return min(max(174,geo.size.height),max(140,52 + 155 * CGFloat(min(count,6))))
            }
            let contentHeight = rowHeights.reduce(0,+) + rowSpacing*CGFloat(rows.count-1)
            let populatedRows = cardCounts.filter { $0 > 0 }.count
            // Свободное место нужно прокручиваемым карточкам. Пустые ряды остаются компактными.
            let extraHeight = serverBoard || populatedRows == 0 ? 0 : max(0,geo.size.height-contentHeight)/CGFloat(populatedRows)
            ScrollView(serverBoard ? .horizontal : .vertical) {
                VStack(alignment:.leading,spacing:rowSpacing) {
                    ForEach(Array(rows.enumerated()),id:\.offset) { indexInBoard,row in
                        let height = rowHeights[indexInBoard] + (cardCounts[indexInBoard] > 0 ? extraHeight : 0)
                        laneRow(row,p:p,groups:groups,index:index,folded:folded,available:available,
                                height:height,serverBoard:serverBoard)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
        }
    }
    private func laneRow(_ row: [Stage], p: Project, groups: [Stage:DeskLane], index: DeskTaskIndex,
                         folded: Set<Stage>, available: CGFloat, height: CGFloat, serverBoard: Bool) -> some View {
        let width = laneWidth(row,folded:folded,available:available,minimum:serverBoard ? 168 : 136)
        return HStack(alignment:.top,spacing:Self.laneSpacing) {
            ForEach(row) { stage in
                let isFolded = folded.contains(stage)
                let group = groups[stage,default:DeskLane()]
                lane(stage,p:p,group:group,index:index,folded:isFolded,serverBoard:serverBoard,
                     height:serverBoard && group.isEmpty && !isFolded ? 58 : height)
                    .frame(width:isFolded ? Self.foldedLaneWidth : width)
            }
        }
    }
    private func starredTasksMenu(_ index: DeskTaskIndex) -> some View {
        let starred = index.starred
        return Menu {
            if starred.isEmpty { Text(L("Нет отмеченных задач")) }
            ForEach(starred,id:\.self) { row in
                let card = index[row]
                let projectName = store.board.projects.first { $0.id == card.project }?.name
                Button([projectName,card.title].compactMap { $0 }.joined(separator:" · ")) {
                    reset(card.project)
                    openCard(card)
                }
            }
        } label: {
            Label(L("Отмеченные задачи"),systemImage:starred.isEmpty ? "star" : "star.fill")
                .labelStyle(.iconOnly)
                .foregroundStyle(starred.isEmpty ? Color.muted : Color.questionEdge)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help(L("Отмеченные задачи"))
            .accessibilityValue(String(starred.count))
    }
    private static let foldedLaneWidth: CGFloat = 54
    private static let laneSpacing: CGFloat = 8
    private func laneRows(_ columns:[Stage],folded:Set<Stage>,available:CGFloat)->[[Stage]] {
        // Если открыт один столбец, оставляем ему хотя бы половину ширины доски.
        let singleOpen = columns.count - folded.count == 1
        let minimumOpenWidth = singleOpen ? max(174,available / 2) : 174
        var rows:[[Stage]] = []
        var row:[Stage] = []
        var used: CGFloat = 0
        for stage in columns {
            let need = folded.contains(stage) ? Self.foldedLaneWidth : minimumOpenWidth
            if row.count >= 2 && used + need + Self.laneSpacing > available { rows.append(row); row = [stage]; used = need }
            else { used += need + (row.isEmpty ? 0 : Self.laneSpacing); row.append(stage) }
        }
        if !row.isEmpty { rows.append(row) }
        return rows
    }
    /// Ширина развёрнутого столбца в строке: свободное место за вычетом свёрнутых полос.
    private func laneWidth(_ row:[Stage],folded:Set<Stage>,available:CGFloat,minimum:CGFloat)->CGFloat {
        let open = row.filter { !folded.contains($0) }.count
        guard open > 0 else { return minimum }
        let free = available - Self.laneSpacing*CGFloat(row.count - 1) - Self.foldedLaneWidth*CGFloat(row.count - open)
        return max(minimum,free/CGFloat(open))
    }
    private func lane(_ stage:Stage,p:Project,group:DeskLane,index:DeskTaskIndex,folded:Bool,serverBoard:Bool,height:CGFloat)->some View {
        let unreadCount = group.unread
        return VStack(alignment:.leading,spacing:8) {
            if folded { foldedLane(stage,group:group,index:index,p:p,serverBoard:serverBoard) } else {
                HStack(spacing:5) {
                    Button { toggleFold(stage,group:group) } label:{
                        HStack(spacing:5) {
                            Image(systemName:stage.icon).foregroundStyle(stage.tint)
                            Text(stage.title).font(.system(size:12,weight:.semibold))
                            Text("\(group.count)").font(.caption).foregroundStyle(Color.muted)
                            if unreadCount > 0 {
                                Label("\(unreadCount)",systemImage:"circle.fill")
                                    .font(.caption2.monospacedDigit().weight(.bold)).foregroundStyle(Color.paper)
                                    .padding(.horizontal,6).padding(.vertical,2).background(Color.unreadResult,in:Capsule())
                            }
                            Spacer(minLength:0)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .help(group.working ? L("Этап работы агента в AI - Command Center") : L("Свернуть столбец «%@»",stage.title))
                        .accessibilityLabel(stage.title + L(", задач: %d",group.count) +
                                            (unreadCount > 0 ? L(", непросмотренных результатов: %d",unreadCount) : "") + L(". Свернуть столбец"))
                    if stage.manuallyAssignable && !serverBoard {
                        Button { panel = .newCard(stage) } label:{ Image(systemName:"plus") }.buttonStyle(.plain).help(L("Добавить задачу")).disabled(p.areas.isEmpty)
                    }
                }
                Rectangle().fill(stage.tint.opacity(0.55)).frame(height:2)
                if group.isEmpty {
                    if !serverBoard { Text(L("Нет задач")).font(.caption).foregroundStyle(Color.muted).padding(.vertical,8) }
                } else {
                    TaskLaneCards(group:group,index:index,scope:scope(in:p)) { card in taskTile(card,p:p) }
                }
            }
        }.padding(9).frame(maxWidth:.infinity,alignment:.topLeading).frame(height:height,alignment:.top)
        .background(Color.sidebar.opacity(0.94),in:RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(Color.hairline))
        .dropDestination(for:String.self) { values,_ in
            guard stage.manuallyAssignable, let id = values.first.flatMap(UUID.init(uuidString:)),
                  let card = store.workingCard(id), card.project == p.id, card.onWorkingBoard, !agents.scheduled(id) else { return false }
            store.edit(id){ $0.stage = stage }; return true
        }
    }
    /// Свёрнутый столбец: иконка этапа, число задач, кнопка добавления и по точке на каждую скрытую задачу.
    private func foldedLane(_ stage:Stage,group:DeskLane,index:DeskTaskIndex,p:Project,serverBoard:Bool)->some View {
        let unreadCount = group.unread
        let summary = stage.title + L(", задач: %d",group.count) + (unreadCount > 0 ? L(", непросмотренных результатов: %d",unreadCount) : "")
        return VStack(spacing:6) {
            Button { toggleFold(stage,group:group) } label:{
                VStack(spacing:6) {
                    Image(systemName:stage.icon).foregroundStyle(stage.tint)
                    Text("\(group.count)").font(.system(size:12,weight:.semibold))
                    if unreadCount > 0 {
                        Label("\(unreadCount)",systemImage:"circle.fill")
                            .font(.caption2.monospacedDigit().weight(.semibold)).foregroundStyle(Color.unreadResult)
                    }
                    Capsule().fill(stage.tint.opacity(0.55)).frame(width:16,height:2)
                    ForEach(group.rows.prefix(8),id:\.self) { row in
                        let card = index[row]
                        Circle().fill(stage.tint.opacity(selection == card.id ? 0.95 : 0.45)).frame(width:5,height:5)
                    }
                    if group.count > 8 { Text("…").font(.caption2).foregroundStyle(Color.muted) }
                }.frame(maxWidth:.infinity).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .help(summary + L(". Развернуть столбец"))
                .accessibilityLabel(summary + L(". Столбец свёрнут. Развернуть"))
            if stage.manuallyAssignable && !serverBoard {
                Button { panel = .newCard(stage) } label:{ Image(systemName:"plus").font(.caption) }.buttonStyle(.plain).help(L("Добавить задачу")).disabled(p.areas.isEmpty)
            }
            Spacer(minLength:0)
        }.frame(maxWidth:.infinity)
    }
    private func taskTile(_ card:Card, p:Project) -> some View {
        WorkTile(card:card,area:p.areas.first{$0.id == card.area},stage:agents.stage(for:card),
                 running:agents.progress[card.id],started:agents.started[card.id],run:agents.runID(for:card.id),
                 selected:selection == card.id,
                 open:{ openCard(card) },toggleStar:{ store.toggleStar(card.id) })
            .draggable(card.id.uuidString)
            .contextMenu {
                Button("Открыть задачу") { openCard(card) }
                Button("Переименовать…") { store.askToRename(card.id) }
                Button(card.starredAt == nil ? "В избранное" : "Убрать из избранного") { store.toggleStar(card.id) }
                Divider()
                ForEach(Stage.manual) { stage in
                    Button(stage.title) { store.edit(card.id) { $0.stage = stage } }.disabled(agents.scheduled(card.id))
                }
                Divider()
                Button(L("В архив")) { store.archiveCard(card.id) }
                    .disabled(agents.scheduled(card.id) || !store.canArchive(card) || (selection == card.id && voice.busy))
                Button("Удалить задачу…",role:.destructive) {
                    store.confirmRemoval(card.id) { agents.scheduled($0) || (selection == $0 && voice.busy) }
                }
            }
    }
    /// Экспорт берёт актуальную запись каталога: назначение проекта — её копия.
    private func exportAgent(_ area: Area) {
        let agent = store.board.agentCatalogue.first { $0.id == (area.catalogueID ?? area.id) } ?? area
        do {
            if try AgentFile.save(agent) {
                importMessage = L("Настройки агента «%@ · %@» выгружены в файл.",agent.agent,agent.name)
            }
        } catch { store.error = L("Не удалось выгрузить агента. ") + error.localizedDescription }
    }
    /// Чтение файла до любого изменения доски: ошибки формата видны сразу, предпросмотр открывается после проверки.
    private func openAgentFile(in project: Project) {
        guard let url = AgentFile.choose() else { return }
        do {
            pendingAgent = try AgentTransfer.read(contentsOf:url)
            importMessage = ""
            panel = .importAgent
        } catch {
            pendingAgent = nil
            store.error = L("Файл агента не прочитан. ") + error.localizedDescription
        }
    }
}
private struct WaitingTaskStrip<Tile:View>: View {
    let rows: [Int]
    @ViewBuilder let tile: (Int) -> Tile
    @ViewState private var heights: [Int:CGFloat] = [:]
    private let inset: CGFloat = 2

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment:.top,spacing:8) {
                ForEach(rows,id:\.self) { row in
                    tile(row).frame(width:190).fixedSize(horizontal:false,vertical:true)
                        .onGeometryChange(for:CGFloat.self,of:{ $0.size.height }) { heights[row] = $0 }
                        .onDisappear { heights[row] = nil }
                }
            }.padding(inset)
        }
        // The lazy stack's ideal height can come from its first card. Allow taller cards once they are laid out.
        .frame(height:heights.values.max().map { $0 + 2 * inset })
        .fixedSize(horizontal:false,vertical:true)
    }
}

private struct TaskLaneCards<Tile:View>: View {
    let group: DeskLane
    let index: DeskTaskIndex
    let scope: DeskTaskScope
    @ViewBuilder let tile: (Card) -> Tile
    @ViewState private var page = 0
    @ViewState private var scroll = ScrollPosition(edge:.top)
    private let pageSize = 48

    var body: some View {
        let last = max(0,(group.count-1) / pageSize)
        let current = min(page,last)
        let cards = group.rows.dropFirst(current * pageSize).prefix(pageSize).map { index[$0] }
        ScrollView {
            LazyVStack(alignment:.leading,spacing:8) {
                ForEach(cards) { card in tile(card) }
            }
        }.scrollPosition($scroll)
        .onChange(of:scope) { _,_ in page = 0; scroll.scrollTo(edge:.top) }
        .onChange(of:current) { _,_ in scroll.scrollTo(edge:.top) }
        if last > 0 {
            HStack {
                Button { page = current-1 } label: { Image(systemName:"chevron.backward") }
                    .disabled(current == 0).accessibilityLabel(L("Предыдущая страница"))
                Spacer()
                Text("\(current+1) / \(last+1)").monospacedDigit()
                Spacer()
                Button { page = current+1 } label: { Image(systemName:"chevron.forward") }
                    .disabled(current == last).accessibilityLabel(L("Следующая страница"))
            }.buttonStyle(.borderless).font(.caption)
        }
    }
}
extension Agents {
    /// Кнопка «Создать и в работу» отдаёт новую карточку исполнителю с поручением по умолчанию для его области.
    func launchNewCard(_ card: Card, store: Workspace) {
        guard let saved = store.workingCard(card.id), let area = store.area(for:saved) else { return }
        let mode = (saved.team ?? area.team ?? .single).resolved(writing:saved.allowsFileEdits(in:area))
        launch(saved,command:area.prompt(mode.isSingle ? .single : .team),store:store)
    }
}
