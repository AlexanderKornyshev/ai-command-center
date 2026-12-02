import SwiftUI

enum RunDuration {
    static func text(_ interval: TimeInterval) -> String {
        let total = max(0,Int(interval.rounded()))
        let (hours,minutes,seconds) = (total/3600,(total%3600)/60,total%60)
        return hours > 0 ? String(format:"%d:%02d:%02d",hours,minutes,seconds) : String(format:"%d:%02d",minutes,seconds)
    }
    static func pair(current: TimeInterval, total: TimeInterval) -> String {
        text(current) + " / " + text(total)
    }
    static func spoken(current: TimeInterval, total: TimeInterval, paused: Bool = false) -> String {
        (paused ? L("Таймер остановлен на ") : L("Текущий запуск: ")) + text(current) + L(" · всего по задаче: ") + text(total)
    }
    /// Озвучивание завершённого замера: «идёт» здесь уже не к месту.
    static func spent(session: TimeInterval, total: TimeInterval) -> String {
        L("Время последнего решения: ") + text(session) + L(" · всего по задаче: ") + text(total)
    }
    /// Длительность для статистики: часы и минуты читаются лучше, чем счётчик секунд.
    static func brief(_ interval: TimeInterval) -> String {
        let total = max(0,Int(interval.rounded()))
        if total < 60 { return L("%d с",total) }
        let (hours,minutes) = (total/3600,(total%3600)/60)
        if hours == 0 { return L("%d мин",minutes) }
        return minutes == 0 ? L("%d ч",hours) : L("%d ч %d мин",hours,minutes)
    }
    /// Минуты для графиков: по ним столбцы сравнимы и подписи оси остаются короткими.
    static func minutes(_ interval: TimeInterval) -> Double { max(0,interval)/60 }
}

/// Счётчик токенов рядом с таймером: формат тот же, сначала сеанс, затем вся задача.
enum TokenCount {
    static func text(_ tokens: Int) -> String {
        let count = max(0,tokens)
        if count < 1000 { return String(count) }
        if count < 1_000_000 { return short(Double(count)/1000,unit:"k") }
        return short(Double(count)/1_000_000,unit:"M")
    }
    private static func short(_ value: Double, unit: String) -> String {
        let digits = value < 10 ? 1 : 0
        return String(format:"%.\(digits)f",value).replacingOccurrences(of:".",with:",") + unit
    }
    static func exact(_ tokens: Int) -> String { max(0,tokens).formatted(.number) }
    static func pair(session: Int, total: Int) -> String { text(session) + " / " + text(total) }
    static func spoken(session: Int, total: Int) -> String {
        L("Токены в этом сеансе: ") + exact(session) + L(" · всего по задаче: ") + exact(total)
    }
}

/// Расход токенов задачи сразу после времени выполнения: текущий сеанс и сумма по задаче.
struct RunTokens: View {
    let session: TokenBreakdown
    let total: TokenBreakdown
    var compact = false

    var body: some View {
        Grid(alignment:.leading, horizontalSpacing:10, verticalSpacing:compact ? 2 : 4) {
            if !compact {
                GridRow {
                    Text(L("Токены")).fontWeight(.semibold)
                    Text(L("Сеанс / вся задача")).gridColumnAlignment(.trailing)
                }
            }
            readout("Codex",session[.codex],total[.codex])
            readout("Claude",session[.claude],total[.claude])
            readout(L("Итого"),session.total,total.total)
                .fontWeight(.semibold)
            if !total.unattributed.isEmpty, !compact {
                readout(L("Без атрибуции"),session.unattributed,total.unattributed)
                    .font(.caption)
            }
        }
        .accessibilityElement(children:.contain).accessibilityIdentifier("task-token-count")
    }

    private func readout(_ title: String, _ session: TokenUsage, _ total: TokenUsage) -> some View {
        let detail = TokenCount.spoken(session:session.total,total:total.total) + "\n" +
            L("Из кеша %@ · вывод %@",TokenCount.pair(session:session.cachedInput,total:total.cachedInput),
              TokenCount.pair(session:session.output,total:total.output))
        let unknown = title == L("Итого") && !self.total.unattributed.isEmpty
            ? "\n" + L("Без атрибуции") + " · " + TokenCount.pair(session:self.session.unattributed.total,total:self.total.unattributed.total) : ""
        return GridRow {
            Text(title).lineLimit(1)
            Text(TokenCount.pair(session:session.total,total:total.total))
                .monospacedDigit().lineLimit(1).gridColumnAlignment(.trailing)
        }.help(detail + unknown)
            .accessibilityElement(children:.ignore).accessibilityLabel(title + " · " + detail + unknown)
    }
}

extension Card {
    /// Запуск с последним замером времени: по нему видно, сколько ушло на последнее решение.
    var lastTimedRun: UUID? { activity.last { $0.seconds != nil && $0.runID != nil }?.runID }
    /// Время указанного или последнего сеанса и сумма по задаче: читается так же, как расход токенов.
    func timeReadout(run: UUID? = nil) -> (session: TimeInterval, total: TimeInterval) {
        let session = (run ?? lastTimedRun).map { workedTime(in:$0) } ?? 0
        return (session,workedSeconds ?? measuredTime)
    }
}

/// Затраченное время задачи после запуска: последний сеанс и сумма по задаче.
/// Остаётся на карточке вместе с расходом токенов — счётчик RunClock живёт только во время работы.
struct RunTime: View {
    let session: TimeInterval
    let total: TimeInterval
    var compact = false

    var body: some View {
        let spoken = RunDuration.spent(session:session,total:total)
        return Group {
            if compact { readout(RunDuration.pair(current:session,total:total)) }
            else {
                ViewThatFits(in:.horizontal) {
                    readout(L("Время ") + RunDuration.text(session) + L(" · всего ") + RunDuration.text(total))
                    readout(RunDuration.pair(current:session,total:total))
                }
            }
        }
        .help(spoken).accessibilityLabel(spoken).accessibilityIdentifier("task-run-time")
    }
    private func readout(_ text: String) -> some View {
        Label { Text(text).monospacedDigit().lineLimit(1) } icon: { Image(systemName:"stopwatch") }
    }
}

/// Отрезки работы одного запуска: таймер идёт только пока агент работает.
/// Очередь и ожидание ответа владельца его останавливают, время паузы в учёт не попадает.
struct RunTimer: Equatable {
    /// Начало текущего отрезка работы. Пусто, пока запуск стоит на паузе.
    private(set) var resumed: Date?
    /// Время прошлых отрезков этого запуска.
    private(set) var counted: TimeInterval = 0

    init(started: Date = Date()) { resumed = started }
    var paused: Bool { resumed == nil }
    func elapsed(at moment: Date = Date()) -> TimeInterval {
        counted + (resumed.map { max(0,moment.timeIntervalSince($0)) } ?? 0)
    }
    mutating func pause(at moment: Date = Date()) {
        guard let resumed else { return }
        counted += max(0,moment.timeIntervalSince(resumed))
        self.resumed = nil
    }
    mutating func resume(at moment: Date = Date()) {
        guard resumed == nil else { return }
        resumed = moment
    }
}

/// Keeps the elapsed time of a running task visible: the current run and the total for the card.
struct RunClock: View {
    let timer: RunTimer
    let worked: TimeInterval
    var compact = false

    var body: some View {
        if let resumed = timer.resumed {
            TimelineView(.periodic(from:resumed,by:1)) { frame in
                readout(timer.elapsed(at:frame.date))
            }
        } else {
            // На паузе показания замирают: обновлять их по секундам незачем.
            readout(timer.elapsed())
        }
    }
    private func readout(_ current: TimeInterval) -> some View {
        let total = worked + current
        let spoken = RunDuration.spoken(current:current,total:total,paused:timer.paused)
        return Group {
            if compact { clock(RunDuration.pair(current:current,total:total)) }
            else {
                ViewThatFits(in:.horizontal) {
                    clock((timer.paused ? L("Пауза ") : L("Идёт ")) + RunDuration.text(current) + L(" · всего ") + RunDuration.text(total))
                    clock(RunDuration.pair(current:current,total:total))
                }
            }
        }
        .help(spoken).accessibilityLabel(spoken)
    }
    private func clock(_ text: String) -> some View {
        Label { Text(text).monospacedDigit().lineLimit(1) } icon: { Image(systemName:timer.paused ? "pause.circle" : "clock") }
    }
}
