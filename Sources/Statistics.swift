import SwiftUI
import Charts

/// Что показывает раздел: расход токенов или отработанное время.
enum UsageMetric: String, CaseIterable, Identifiable {
    case tokens = "Токены", time = "Время"
    var id: Self { self }
    /// Подпись для интерфейса: rawValue остаётся ключом перевода.
    var label: String { L(rawValue) }
    /// Подпись оси графиков: время удобнее читать в минутах.
    var axis: String { self == .tokens ? L("токены") : L("минуты") }
    var title: String { self == .tokens ? L("расход токенов") : L("отработанное время") }
    func text(tokens: Int, seconds: TimeInterval) -> String {
        self == .tokens ? TokenCount.exact(tokens) : RunDuration.brief(seconds)
    }
    func value(tokens: Int, seconds: TimeInterval) -> Double {
        self == .tokens ? Double(max(0,tokens)) : RunDuration.minutes(seconds)
    }
}

/// Один замер: ответ агента внутри карточки с расходом токенов и отрезком отработанного времени.
struct UsageRecord {
    let id: UUID
    let card: UUID
    let title: String
    let project: UUID
    let projectName: String
    let agent: String?
    let engine: Engine?
    let model: String?
    let run: UUID?
    let date: Date
    let usage: TokenUsage
    let seconds: TimeInterval
}

/// Расход по одной задаче: сумма её замеров.
struct TaskUsage: Identifiable {
    let id: UUID
    let title: String
    let project: UUID
    let projectName: String
    let agent: String?
    let engines: [Engine]
    let models: [String]
    /// Сеансы с замерами: один запуск может дать несколько ответов.
    let sessions: Int
    let answers: Int
    let last: Date
    let usage: TokenUsage
    let seconds: TimeInterval

    func value(_ metric: UsageMetric) -> Double { metric.value(tokens:usage.total,seconds:seconds) }
    func text(_ metric: UsageMetric) -> String { metric.text(tokens:usage.total,seconds:seconds) }
}

/// Итоги одного проекта: срез всей программы по проектам.
struct ProjectUsage: Identifiable {
    let id: UUID
    let name: String
    let tasks: Int
    let sessions: Int
    let usage: TokenUsage
    let seconds: TimeInterval

    func value(_ metric: UsageMetric) -> Double { metric.value(tokens:usage.total,seconds:seconds) }
    func text(_ metric: UsageMetric) -> String { metric.text(tokens:usage.total,seconds:seconds) }
}

/// Столбец графика: сутки или час.
struct UsageBucket: Identifiable {
    let id: Int
    let date: Date
    let hour: Int
    let usage: TokenUsage
    let seconds: TimeInterval

    var isEmpty: Bool { usage.isEmpty && seconds <= 0 }
    func value(_ metric: UsageMetric) -> Double { metric.value(tokens:usage.total,seconds:seconds) }
}

/// Фильтры раздела статистики: диапазон дат, проект, сервис и модель.
struct UsageFilter: Equatable {
    enum Period: String, CaseIterable, Identifiable {
        case week = "7 дней", month = "30 дней", quarter = "90 дней", all = "Всё время", custom = "Диапазон"
        var id: Self { self }
        var label: String { L(rawValue) }
        var days: Int? {
            switch self {
            case .week: return 7
            case .month: return 30
            case .quarter: return 90
            case .all, .custom: return nil
            }
        }
    }
    var period = Period.month
    var from = Date().addingTimeInterval(-30*24*3600)
    var to = Date()
    var project: UUID?
    var engine: Engine?
    var model: String?

    /// Границы выбранного диапазона. Пусто, когда ограничения по датам нет.
    func range(now: Date = Date(), calendar: Calendar = .current) -> ClosedRange<Date>? {
        switch period {
        case .all: return nil
        case .custom:
            let start = calendar.startOfDay(for:min(from,to))
            let last = calendar.startOfDay(for:max(from,to))
            let end = calendar.date(byAdding:.day,value:1,to:last) ?? max(from,to)
            return start...end
        default:
            guard let days = period.days,
                  let start = calendar.date(byAdding:.day,value:-(days-1),to:calendar.startOfDay(for:now)) else { return nil }
            return start...Date.distantFuture
        }
    }
    func includes(_ record: UsageRecord, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        if let project, record.project != project { return false }
        if let engine, record.engine != engine { return false }
        if let model, record.model != model { return false }
        guard let range = range(now:now,calendar:calendar) else { return true }
        return range.contains(record.date)
    }
    /// Короткое описание среза. Имя проекта знает только доска, поэтому приходит отдельно.
    func summary(project name: String? = nil) -> String {
        let dates = period == .custom
            ? min(from,to).formatted(date:.abbreviated,time:.omitted) + " — " + max(from,to).formatted(date:.abbreviated,time:.omitted)
            : period.label
        let scope = project == nil ? L("все проекты") : (name ?? L("проект"))
        return [dates,scope,engine?.rawValue,model].compactMap { $0 }.joined(separator:" · ")
    }
}

/// Замеры всей доски: графики по дням и часам, срез по проектам, самые дорогие задачи.
struct UsageStatistics {
    let records: [UsageRecord]

    init(records: [UsageRecord]) { self.records = records.sorted { $0.date < $1.date } }
    init(board: Board) {
        var rows: [UsageRecord] = []
        var projects: [UUID:Project] = [:]
        for project in board.projects { projects[project.id] = project }
        for card in board.cards {
            let project = projects[card.project]
            let agent = project?.areas.first { $0.id == card.area }?.agent ?? card.archivedAgent
            for entry in card.measurements {
                func append(_ usage: TokenUsage, engine: Engine?, model: String?, seconds: Double) {
                    rows.append(UsageRecord(id:entry.id,card:card.id,title:card.title,project:card.project,
                                            projectName:project?.name ?? L("Без проекта"),agent:agent,
                                            engine:engine,model:model,run:entry.run,date:entry.date,usage:usage,seconds:seconds))
                }
                if let measurements = entry.tokenMeasurements {
                    let timed = measurements.firstIndex { $0.engine == entry.engine && $0.model == entry.model }
                    for (index,measurement) in measurements.enumerated() {
                        append(measurement.usage,engine:measurement.engine,model:measurement.model,
                               seconds:index == timed ? entry.seconds : 0)
                    }
                    if timed == nil, entry.seconds > 0 {
                        append(TokenUsage(),engine:entry.engine,model:entry.model,seconds:entry.seconds)
                    }
                } else if entry.unattributedTokens == true, !entry.usage.isEmpty {
                    append(entry.usage,engine:nil,model:nil,seconds:entry.seconds)
                } else {
                    append(entry.usage,engine:entry.engine,model:entry.model,seconds:entry.seconds)
                }
            }
        }
        self.init(records:rows)
    }
    func filtered(by filter: UsageFilter, now: Date = Date(), calendar: Calendar = .current) -> UsageStatistics {
        UsageStatistics(records:records.filter { filter.includes($0,now:now,calendar:calendar) })
    }
    var total: TokenUsage { TokenUsage.sum(records.map(\.usage)) }
    var tokensByEngine: TokenBreakdown {
        var breakdown = TokenBreakdown()
        for record in records where !record.usage.isEmpty { breakdown.add(record.usage,engine:record.engine) }
        return breakdown
    }
    var totalSeconds: TimeInterval { records.map(\.seconds).reduce(0,+) }
    var sessions: Int { Set(records.compactMap(\.run)).count }
    /// Модели всех замеров: список для фильтра остаётся полным при любом выборе.
    var models: [String] { Array(Set(records.compactMap(\.model))).sorted() }

    /// Расход по суткам. Пустые дни внутри диапазона остаются в наборе, чтобы провалы были видны.
    func byDay(calendar: Calendar = .current) -> [UsageBucket] {
        var tokens: [Date:TokenUsage] = [:]
        var seconds: [Date:TimeInterval] = [:]
        for record in records {
            let day = calendar.startOfDay(for:record.date)
            tokens[day] = (tokens[day] ?? TokenUsage()) + record.usage
            seconds[day] = (seconds[day] ?? 0) + record.seconds
        }
        guard let first = tokens.keys.min(), let last = tokens.keys.max() else { return [] }
        var buckets: [UsageBucket] = []
        var day = first
        while day <= last && buckets.count < 400 {
            buckets.append(UsageBucket(id:buckets.count,date:day,hour:calendar.component(.hour,from:day),
                                       usage:tokens[day] ?? TokenUsage(),seconds:seconds[day] ?? 0))
            guard let next = calendar.date(byAdding:.day,value:1,to:day) else { break }
            day = next
        }
        return buckets
    }
    /// Расход по часам суток: все 24 часа, чтобы было видно рабочее окно.
    func byHour(calendar: Calendar = .current) -> [UsageBucket] {
        var tokens = Array(repeating:TokenUsage(),count:24)
        var seconds = Array(repeating:TimeInterval(0),count:24)
        for record in records {
            let hour = calendar.component(.hour,from:record.date)
            guard tokens.indices.contains(hour) else { continue }
            tokens[hour] = tokens[hour] + record.usage
            seconds[hour] += record.seconds
        }
        return (0..<24).map { UsageBucket(id:$0,date:Date(),hour:$0,usage:tokens[$0],seconds:seconds[$0]) }
    }
    /// Задачи по убыванию расхода токенов.
    var tasks: [TaskUsage] { tasks(by:.tokens) }
    /// Задачи по убыванию выбранной меры: токенов или времени.
    func tasks(by metric: UsageMetric) -> [TaskUsage] {
        var order: [UUID] = []
        var grouped: [UUID:[UsageRecord]] = [:]
        for record in records {
            if grouped[record.card] == nil { order.append(record.card) }
            grouped[record.card, default:[]].append(record)
        }
        return order.compactMap { id -> TaskUsage? in
            guard let rows = grouped[id], let newest = rows.map(\.date).max() else { return nil }
            let engines = Engine.allCases.filter { engine in rows.contains { $0.engine == engine } }
            return TaskUsage(id:id,title:rows[0].title,project:rows[0].project,projectName:rows[0].projectName,
                             agent:rows[0].agent,engines:engines,models:Array(Set(rows.compactMap(\.model))).sorted(),
                             sessions:Set(rows.compactMap(\.run)).count,answers:Set(rows.map(\.id)).count,last:newest,
                             usage:TokenUsage.sum(rows.map(\.usage)),seconds:rows.map(\.seconds).reduce(0,+))
        }.sorted { $0.value(metric) > $1.value(metric) }
    }
    /// Срез всей программы по проектам: по убыванию выбранной меры.
    func byProject(by metric: UsageMetric = .tokens) -> [ProjectUsage] {
        var order: [UUID] = []
        var grouped: [UUID:[UsageRecord]] = [:]
        for record in records {
            if grouped[record.project] == nil { order.append(record.project) }
            grouped[record.project, default:[]].append(record)
        }
        return order.compactMap { id -> ProjectUsage? in
            guard let rows = grouped[id] else { return nil }
            return ProjectUsage(id:id,name:rows[0].projectName,tasks:Set(rows.map(\.card)).count,
                                sessions:Set(rows.compactMap(\.run)).count,
                                usage:TokenUsage.sum(rows.map(\.usage)),seconds:rows.map(\.seconds).reduce(0,+))
        }.sorted { $0.value(metric) > $1.value(metric) }
    }
}

/// Раздел статистики: графики расхода токенов и времени, срез по проектам и список задач с фильтрами.
struct StatisticsView: View {
    @ObservedObject var store: Workspace
    var openCard: (Card) -> Void
    @Environment(\.dismiss) private var dismiss
    @ViewState private var filter: UsageFilter
    @ViewState private var metric = UsageMetric.tokens

    /// Раздел открывается либо по всей программе, либо сразу по выбранному проекту.
    init(store: Workspace, project: UUID? = nil, openCard: @escaping (Card) -> Void) {
        self.store = store
        self.openCard = openCard
        var initial = UsageFilter()
        initial.project = project
        _filter = State(initialValue:initial)
    }

    private var all: UsageStatistics { UsageStatistics(board:store.statisticsBoard()) }
    private var projectName: String? { store.board.projects.first { $0.id == filter.project }?.name }

    var body: some View {
        let everything = all
        let selected = everything.filtered(by:filter)
        VStack(alignment:.leading,spacing:0) {
            header(selected)
            Divider().overlay(Color.rule)
            filters(models:everything.models)
            Divider().overlay(Color.rule)
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    if everything.records.isEmpty {
                        ContentUnavailableView(L("Пока нет замеров"),systemImage:"chart.bar",
                                               description:Text(L("Расход токенов и время появятся после запусков: Codex и Claude Code сообщают токены в конце работы, время считает таймер задачи.")))
                            .frame(minHeight:300)
                    } else if selected.records.isEmpty {
                        ContentUnavailableView(L("Под фильтры ничего не попало"),systemImage:"line.3.horizontal.decrease.circle",
                                               description:Text(L("Расширь диапазон дат или сними фильтр по проекту, сервису и модели.")))
                            .frame(minHeight:300)
                    } else {
                        totals(selected)
                        daily(selected)
                        hourly(selected)
                        projects(selected)
                        leaders(selected)
                        list(selected)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,22).padding(.vertical,18)
            }
        }
        .frame(minWidth:760,idealWidth:980,minHeight:520,idealHeight:700)
        .foregroundStyle(Color.ink).background(Color.paper)
    }

    private func header(_ selected: UsageStatistics) -> some View {
        HStack(spacing:12) {
            Label(filter.project == nil ? L("Статистика по всем проектам") : L("Статистика проекта"),systemImage:"chart.bar.xaxis")
                .font(.title2.weight(.semibold)).lineLimit(1)
            Picker(L("Мера"),selection:$metric) {
                ForEach(UsageMetric.allCases) { item in Text(item.label).tag(item) }
            }.pickerStyle(.segmented).labelsHidden().fixedSize().accessibilityIdentifier("usage-metric")
            Spacer()
            Text(filter.summary(project:projectName)).font(.caption).foregroundStyle(Color.muted).lineLimit(1)
            Button(L("Закрыть")) { dismiss() }.keyboardShortcut(.cancelAction)
        }.padding(.horizontal,22).padding(.vertical,16)
    }

    @ViewBuilder private func filters(models: [String]) -> some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:12) {
                Picker(L("Проект"),selection:$filter.project) {
                    Text(L("Все проекты")).tag(nil as UUID?)
                    ForEach(store.board.projects) { project in Text(project.name).tag(Optional(project.id)) }
                }.frame(maxWidth:230).accessibilityIdentifier("usage-project-filter")
                Picker(L("Сервис"),selection:$filter.engine) {
                    Text(L("Codex и Claude")).tag(nil as Engine?)
                    ForEach(Engine.allCases) { engine in Text(engine.rawValue).tag(Optional(engine)) }
                }.frame(maxWidth:220)
                Picker(L("Модель"),selection:$filter.model) {
                    Text(L("Все модели")).tag(nil as String?)
                    ForEach(models,id:\.self) { model in Text(model).tag(Optional(model)) }
                }.frame(maxWidth:230).disabled(models.isEmpty)
                Spacer(minLength:0)
            }
            HStack(spacing:12) {
                Picker(L("Период"),selection:$filter.period) {
                    ForEach(UsageFilter.Period.allCases) { period in Text(period.label).tag(period) }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                if filter.period == .custom {
                    DatePicker(L("С"),selection:$filter.from,displayedComponents:.date).fixedSize()
                    DatePicker(L("по"),selection:$filter.to,displayedComponents:.date).fixedSize()
                }
                Spacer(minLength:0)
                Button(L("Сбросить фильтры")) { filter = UsageFilter() }
                    .buttonStyle(SoftButton()).accessibilityIdentifier("reset-token-filters")
            }
        }.padding(.horizontal,22).padding(.vertical,12)
    }

    @ViewBuilder private func totals(_ selected: UsageStatistics) -> some View {
        let usage = selected.total
        let seconds = selected.totalSeconds
        let tasks = max(1,selected.tasks.count)
        let sessions = max(1,selected.sessions)
        HStack(alignment:.top,spacing:10) {
            if metric == .tokens {
                summaryTile(L("Всего токенов"),TokenCount.exact(usage.total),hint:L("время ") + RunDuration.brief(seconds))
                summaryTile(L("Ввод"),TokenCount.exact(usage.input),hint:L("из них из кеша ") + TokenCount.exact(usage.cachedInput))
                summaryTile(L("Вывод"),TokenCount.exact(usage.output),hint:L("на задачу ") + TokenCount.text(usage.total/tasks))
            } else {
                summaryTile(L("Всего времени"),RunDuration.brief(seconds),hint:L("токенов ") + TokenCount.exact(usage.total))
                summaryTile(L("Среднее на задачу"),RunDuration.brief(seconds/Double(tasks)),hint:nil)
                summaryTile(L("Среднее на сеанс"),RunDuration.brief(seconds/Double(sessions)),hint:nil)
            }
            summaryTile(L("Задач"),String(selected.tasks.count),hint:L("сеансов %d",selected.sessions))
        }
        if metric == .tokens {
            let breakdown = selected.tokensByEngine
            let amounts = ["Codex · " + TokenCount.exact(breakdown[.codex].total),
                           "Claude · " + TokenCount.exact(breakdown[.claude].total)]
                + (breakdown.unattributed.isEmpty ? [] : [L("Без атрибуции") + " · " + TokenCount.exact(breakdown.unattributed.total)])
            Text(amounts.joined(separator:"   |   ")).font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
                .frame(maxWidth:.infinity,alignment:.leading)
        }
    }
    private func summaryTile(_ title: String, _ value: String, hint: String?) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).font(.caption).foregroundStyle(Color.muted)
            Text(value).font(.system(size:19,weight:.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            if let hint { Text(hint).font(.caption2).foregroundStyle(Color.faint).lineLimit(1) }
        }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color.panel,in:RoundedRectangle(cornerRadius:10))
    }

    @ViewBuilder private func daily(_ selected: UsageStatistics) -> some View {
        let buckets = selected.byDay()
        section(metric == .tokens ? L("Расход по дням") : L("Время по дням"),L("%d дн.",buckets.count)) {
            Chart(buckets) { bucket in
                BarMark(x:.value(L("День"),bucket.date,unit:.day),y:.value(metric.label,bucket.value(metric)))
                    .foregroundStyle(Color.pine)
            }
            .chartYAxisLabel(metric.axis)
            .frame(height:180)
            .accessibilityIdentifier("tokens-by-day")
        }
    }

    @ViewBuilder private func hourly(_ selected: UsageStatistics) -> some View {
        let buckets = selected.byHour()
        section(metric == .tokens ? L("Расход по часам") : L("Время по часам"),L("часы работы агентов")) {
            Chart(buckets) { bucket in
                BarMark(x:.value(L("Час"),bucket.hour),y:.value(metric.label,bucket.value(metric)))
                    .foregroundStyle(Color.violet)
            }
            .chartXAxis { AxisMarks(values:[0,3,6,9,12,15,18,21]) }
            .chartYAxisLabel(metric.axis)
            .frame(height:180)
            .accessibilityIdentifier("tokens-by-hour")
        }
    }

    /// Срез по проектам: нужен, когда открыт весь срез программы. Для одного проекта он совпадает с итогами.
    @ViewBuilder private func projects(_ selected: UsageStatistics) -> some View {
        let rows = filter.project == nil ? selected.byProject(by:metric) : []
        if rows.count > 1 {
            let peak = max(1,rows.map { $0.value(metric) }.max() ?? 1)
            section(L("По проектам"),"\(rows.count)") {
                VStack(alignment:.leading,spacing:8) {
                    ForEach(rows) { project in
                        Button { filter.project = project.id } label: {
                            bar(title:project.name,
                                detail:L("задач %d · сеансов %d · ",project.tasks,project.sessions) +
                                    (metric == .tokens ? L("время ") + RunDuration.brief(project.seconds)
                                                       : L("токенов ") + TokenCount.text(project.usage.total)),
                                value:project.text(metric),share:project.value(metric)/peak,tint:Color.pine)
                        }.buttonStyle(.plain).help(L("Показать только проект «%@»",project.name))
                            .accessibilityIdentifier("usage-project-" + project.id.uuidString)
                    }
                }
            }
        }
    }

    @ViewBuilder private func leaders(_ selected: UsageStatistics) -> some View {
        let top = Array(selected.tasks(by:metric).prefix(8))
        let peak = max(1,top.first?.value(metric) ?? 1)
        section(metric == .tokens ? L("Самые дорогие задачи") : L("Самые долгие задачи"),L("первые %d",top.count)) {
            VStack(alignment:.leading,spacing:8) {
                ForEach(top) { task in
                    bar(title:task.title,detail:nil,value:task.text(metric),share:task.value(metric)/peak,tint:Color.pine)
                        .help(task.title + L(" · токенов ") + TokenCount.exact(task.usage.total) + L(" · время ") + RunDuration.brief(task.seconds))
                }
            }
        }
    }

    private func bar(title: String, detail: String?, value: String, share: Double, tint: Color) -> some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:8) {
                Text(title).font(.callout.weight(.medium)).lineLimit(1)
                Spacer(minLength:8)
                Text(value).font(.callout).monospacedDigit().foregroundStyle(Color.muted)
            }
            GeometryReader { frame in
                ZStack(alignment:.leading) {
                    Capsule().fill(Color.hairline)
                    Capsule().fill(tint).frame(width:max(3,frame.size.width*min(1,max(0,share))))
                }
            }.frame(height:7)
            if let detail { Text(detail).font(.caption2).foregroundStyle(Color.faint).lineLimit(1) }
        }.contentShape(Rectangle())
    }

    @ViewBuilder private func list(_ selected: UsageStatistics) -> some View {
        let tasks = selected.tasks(by:metric)
        section(L("Задачи"),"\(tasks.count)") {
            VStack(spacing:0) {
                ForEach(tasks) { task in
                    Button { open(task) } label: { row(task) }
                        .buttonStyle(.plain).accessibilityIdentifier("token-task-" + task.id.uuidString)
                    Divider().overlay(Color.rule)
                }
            }
        }
    }
    private func row(_ task: TaskUsage) -> some View {
        HStack(alignment:.top,spacing:12) {
            VStack(alignment:.leading,spacing:3) {
                Text(task.title).font(.callout.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
                Text([task.projectName,task.agent,task.engines.map(\.rawValue).joined(separator:L(" и ")),
                      task.models.joined(separator:", ")].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator:" · "))
                    .font(.caption).foregroundStyle(Color.muted).lineLimit(1)
            }
            Spacer(minLength:8)
            VStack(alignment:.trailing,spacing:3) {
                Text(task.text(metric)).font(.callout.weight(.semibold)).monospacedDigit()
                Text((metric == .tokens ? L("время ") + RunDuration.brief(task.seconds)
                                        : L("токенов ") + TokenCount.text(task.usage.total))
                     + L(" · сеансов %d · ",max(task.sessions,1)) + task.last.formatted(date:.numeric,time:.shortened))
                    .font(.caption2).foregroundStyle(Color.faint)
            }
        }.padding(.vertical,9).contentShape(Rectangle())
            .help(L("Ввод ") + TokenCount.exact(task.usage.input) + L(" · вывод ") + TokenCount.exact(task.usage.output)
                  + L(" · время ") + RunDuration.brief(task.seconds))
    }

    private func section<Content: View>(_ title: String, _ detail: String?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:8) {
                Text(title).font(.headline)
                if let detail { Text(detail).font(.caption).foregroundStyle(Color.faint) }
                Spacer(minLength:0)
            }
            content()
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    private func open(_ task: TaskUsage) {
        guard let card = store.workingCard(task.id) ?? store.archivedCard(task.id) else { return }
        openCard(card)
    }
}
