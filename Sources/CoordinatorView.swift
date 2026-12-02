import AppKit
import SwiftUI

struct CoordinatorView: View {
    @ObservedObject var store: Workspace
    @ObservedObject var agents: Agents
    @ObservedObject var coordinator: Coordinator
    var openCard: (Card) -> Void
    @Environment(\.dismiss) private var dismiss
    @ViewState private var projectID: UUID?
    @ViewState private var showsHistory = false
    @ViewState private var stopping: CoordinatorRun?

    private var runs: [CoordinatorRun] { agents.coordinatorRuns(in:store) }
    private var selectedProject: Project? { store.board.projects.first { $0.id == projectID } }
    private var selectedRuns: [CoordinatorRun] {
        runs.filter { projectID == nil || $0.card.project == projectID }
            .sorted { ($0.wait?.since ?? $0.started ?? $0.card.updated) < ($1.wait?.since ?? $1.started ?? $1.card.updated) }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:12) {
                Label(L("Координатор"),systemImage:"list.bullet.clipboard").font(.title2.weight(.semibold))
                Spacer()
                if let checkedAt = coordinator.snapshot.checkedAt {
                    Text(L("Сверка %@",checkedAt.formatted(date:.omitted,time:.standard))).font(.caption).foregroundStyle(Color.muted)
                }
                Button { refresh() } label: { Label(L("Перепроверить"),systemImage:"arrow.clockwise") }
                    .buttonStyle(SoftButton()).disabled(coordinator.checking)
                Button(L("Закрыть")) { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(.horizontal,22).padding(.vertical,16)
            Divider().overlay(Color.rule)
            HStack {
                Picker(L("Проект"),selection:$projectID) {
                    Text(L("Все проекты")).tag(nil as UUID?)
                    ForEach(store.board.projects) { project in Text(project.name).tag(Optional(project.id)) }
                }.labelsHidden().frame(width:200)
                Spacer()
            }.padding(.horizontal,22).padding(.vertical,12)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:14) {
                    current
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,22).padding(.bottom,20)
            }
        }
        .frame(minWidth:730,idealWidth:940,minHeight:480,idealHeight:640)
        .foregroundStyle(Color.ink).background(Color.paper)
        .alert(L("Остановить запуск?"),isPresented:Binding(get:{ stopping != nil },set:{ if !$0 { stopping = nil } }),presenting:stopping) { run in
            Button(L("Продолжить работу"),role:.cancel) {}
            Button(L("Остановить"),role:.destructive) { agents.coordinatorCancel(run,store:store) }
        } message: { run in
            Text(L("«%@». Поручение будет сохранено в черновике, запись освободится после остановки процесса.",run.card.title))
        }
    }

    @ViewBuilder private var current: some View {
        let active = selectedRuns.filter { $0.stage == .active }
        let waiting = selectedRuns.filter { $0.stage == .queued }
        let questions = selectedRuns.filter { $0.stage == .awaitingAnswer }
        let previous = coordinator.snapshot.previousProcesses
        let hasIssues = coordinator.snapshot.processIssue != nil
        if active.isEmpty && waiting.isEmpty && questions.isEmpty && previous.isEmpty && !hasIssues {
            if coordinator.snapshot.checkedAt == nil { ProgressView(L("Проверяю запуски и назначения…")).frame(maxWidth:.infinity).padding(24) }
            else { ContentUnavailableView(L("Запусков и блокировок нет"),systemImage:"checkmark.circle").frame(minHeight:260) }
        }
        if !waiting.isEmpty { runGroup(L("Ожидают запуска"),rows:waiting) }
        if !active.isEmpty { runGroup(L("В работе"),rows:active) }
        if !questions.isEmpty { runGroup(L("Ждут ответа"),rows:questions) }
        if !previous.isEmpty || coordinator.snapshot.processIssue != nil {
            groupTitle(L("Процессы предыдущих запусков"),count:previous.count)
            ForEach(previous,id:\.self) { pid in issueRow(L("Группа процессов %d",pid),detail:L("Ожидается завершение процесса, который ещё удерживает запись.")) }
            if let issue = coordinator.snapshot.processIssue { issueRow(L("Статус не подтверждён"),detail:issue) }
        }
    }

    private func runGroup(_ title: String, rows: [CoordinatorRun]) -> some View {
        VStack(alignment:.leading,spacing:7) {
            groupTitle(title,count:rows.count)
            ForEach(rows) { run in runRow(run) }
        }
    }

    private func runRow(_ run: CoordinatorRun) -> some View {
        let card = run.card
        let project = store.board.projects.first { $0.id == card.project }
        let area = store.area(for:card)
        let detail = run.wait?.detail ?? run.detail
        let blocked = waitingTitles(for:.card(card.id))
        return HStack(alignment:.top,spacing:14) {
            VStack(alignment:.leading,spacing:5) {
                Text([card.reference,card.title].filter { !$0.isEmpty }.joined(separator:" · ")).font(.headline)
                Text([project?.name,area?.agent].compactMap { $0 }.joined(separator:" · ")).font(.caption).foregroundStyle(Color.muted)
                if let detail, !detail.trim.isEmpty { Text(detail).font(.callout).foregroundStyle(Color.muted) }
                else if run.stage == .queued && !run.scheduled { Text(L("Карточка в очереди без запланированного запуска")).font(.callout).foregroundStyle(Color.muted) }
                if let resources = run.resources { resourceList(resources,root:project?.folder) }
                if !blocked.isEmpty { blockedTasks(blocked) }
            }
            Spacer(minLength:8)
            VStack(alignment:.trailing,spacing:7) {
                HStack {
                    Button(L("Открыть")) { openCard(card) }.buttonStyle(SoftButton())
                    if run.stopping {
                        Text(L("Останавливается…")).font(.caption).foregroundStyle(Color.muted)
                    } else if run.stage == .queued && (run.scheduled || (card.running != true && card.interruptedCommand == nil)) {
                        Button(L("Снять с очереди")) { agents.coordinatorCancel(run,store:store) }.buttonStyle(SoftButton())
                    } else if run.scheduled {
                        Button(L("Остановить…")) { stopping = run }.buttonStyle(SoftButton())
                    }
                }
                if let since = run.wait?.since ?? run.started {
                    Text(since,style:.timer).font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
                        .accessibilityLabel(run.wait == nil ? L("Время запуска") : L("Время ожидания"))
                }
            }
        }.modifier(CoordinatorRowStyle())
    }


    @ViewBuilder private func resourceList(_ resources: RunResources, root: String?) -> some View {
        let paths = resources.paths.map { scope in
            if scope.root == "/" { return L("Полный доступ") }
            if let root {
                if scope.root == root { return L("Рабочая папка") }
                if scope.root.hasPrefix(root + "/") { return String(scope.root.dropFirst(root.count + 1)) }
            }
            return scope.root
        } + resources.shared
        if !paths.isEmpty {
            DisclosureGroup(paths.count == 1 ? paths[0] : L("Ресурсы записи (%d)",paths.count)) {
                Text(paths.joined(separator:"\n")).textSelection(.enabled)
                    .font(.caption.monospaced()).frame(maxWidth:.infinity,alignment:.leading).padding(.top,4)
            }.lineLimit(1).font(.caption).foregroundStyle(Color.muted)
        }
    }


    private func issueRow(_ title: String, detail: String) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Label(title,systemImage:"exclamationmark.circle").font(.headline)
            Text(detail).font(.callout).foregroundStyle(Color.muted)
        }.modifier(CoordinatorRowStyle())
    }

    private func groupTitle(_ title: String, count: Int) -> some View {
        HStack(spacing:8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
        }.padding(.top,5)
    }

    private func waitingTitles(for blocker: CoordinatorBlocker) -> [String] {
        runs.filter { $0.wait?.blocker == blocker }.map { $0.card.reference.isEmpty ? $0.card.title : $0.card.reference }
    }

    private func blockedTasks(_ titles: [String]) -> some View {
        Text(L("Ждут записи · ") + titles.joined(separator:", ")).font(.caption).foregroundStyle(Color.orange)
    }

    private func refresh(release: URL? = nil) {
        Task { await coordinator.refresh(store:store,agents:agents,release:release) }
    }
}

private struct CoordinatorRowStyle: ViewModifier {
    func body(content: Content) -> some View {
        content.frame(maxWidth:.infinity,alignment:.leading).padding(12)
            .background(Color.sidebar,in:RoundedRectangle(cornerRadius:10))
            .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Color.hairline))
    }
}
