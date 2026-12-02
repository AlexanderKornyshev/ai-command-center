import Darwin
import SwiftUI

struct UsageLimitWindow {
    let usedPercent: Double
    let label: String?
    let resetsAt: Date?
    var resetDescription: String? = nil
    var claudePeriod: ClaudeUsagePeriod? = nil

    var remaining: Double { 100 - min(100, max(0, usedPercent)) }

    var remainingText: String {
        (remaining / 100).formatted(.percent.precision(.fractionLength(0)))
    }

    var details: String {
        let reset = resetsAt.map { L("Сброс ") + $0.formatted(date: .abbreviated, time: .shortened) } ?? resetDescription
        return [remainingText, label, reset].compactMap { $0 }.joined(separator: " · ")
    }

    func countdown(at date: Date) -> String {
        guard let resetsAt else { return L("Время сброса недоступно") }
        let seconds = resetsAt.timeIntervalSince(date)
        guard seconds > 0 else { return L("Сброс наступил") }
        let minutes = Int(seconds / 60)
        let days = minutes / 1440
        let hours = minutes / 60 % 24
        if days > 0 { return L("До сброса %d д %d ч",days,hours) }
        if hours > 0 { return L("До сброса %d ч %d мин",hours,minutes % 60) }
        if minutes > 0 { return L("До сброса %d мин",minutes) }
        return L("До сброса < 1 мин")
    }
}

struct CodexUsageLimits: Decodable {
    struct Window: Decodable {
        let usedPercent: Double
        let windowDurationMins: Int?
        let resetsAt: TimeInterval?

        var display: UsageLimitWindow {
            let duration = windowDurationMins.map {
                DateComponentsFormatter.localizedString(from: DateComponents(minute: $0), unitsStyle: .full) ?? ""
            }
            return UsageLimitWindow(usedPercent: usedPercent, label: duration, resetsAt: resetsAt.map(Date.init(timeIntervalSince1970:)))
        }
    }

    struct Bucket: Decodable {
        let primary: Window?
        let secondary: Window?
        var windows: [Window] { [primary, secondary].compactMap { $0 } }
    }

    private struct Response: Decodable {
        let id: Int
        let result: CodexUsageLimits?
    }

    let rateLimits: Bucket
    let rateLimitsByLimitId: [String: Bucket]?

    var codex: [Window] { (rateLimitsByLimitId?["codex"] ?? rateLimits).windows }

    static func read() async -> Self? {
        await Task.detached(priority: .utility) { try? fetch() }.value
    }

    private static func fetch() throws -> Self? {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = try LocalCLI.path(.codex)
        process.arguments = ["app-server", "--listen", "stdio://"]
        process.environment = LocalCLI.environment()
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let writer = input.fileHandleForWriting
        guard fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else { return nil }
        try process.run()
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: timeout)
        defer {
            timeout.cancel()
            if process.isRunning { process.terminate() }
        }

        let requests = """
        {"id":1,"method":"initialize","params":{"clientInfo":{"name":"buro","version":"1.0"}}}
        {"method":"initialized"}
        {"id":2,"method":"account/rateLimits/read"}

        """
        try writer.write(contentsOf: Data(requests.utf8))
        let decoder = JSONDecoder()
        var buffer = Data()
        while true {
            let data = output.fileHandleForReading.availableData
            if data.isEmpty { return nil }
            buffer.append(data)
            while let newline = buffer.firstIndex(of: 10) {
                let response = try? decoder.decode(Response.self, from: buffer.prefix(upTo: newline))
                if response?.id == 2 { return response?.result }
                buffer.removeSubrange(...newline)
            }
        }
    }
}

struct UsageLimitSnapshot {
    let codex: [UsageLimitWindow]
    let claude: [UsageLimitWindow]

    static func read() async -> Self {
        async let codex = CodexUsageLimits.read()
        async let claude = ClaudeUsageLimits.read()
        return await Self(codex: codex?.codex.map(\.display) ?? [], claude: claude)
    }

    func exhaustedWindows(for engine: Engine, at date: Date) -> [UsageLimitWindow] {
        let windows = engine == .codex ? codex : claude.filter { $0.claudePeriod != nil }
        return windows.filter { $0.usedPercent.isFinite && $0.remaining == 0 && ($0.resetsAt.map { $0 > date } ?? true) }
    }

    func preferredEngine(at date: Date, fallback: Engine) -> Engine? {
        func capacity(_ windows: [UsageLimitWindow]) -> (remaining: Double?, perHour: Double?) {
            let active = windows.filter { $0.usedPercent.isFinite && ($0.resetsAt.map { $0 > date } ?? true) }
            let perHour = active.compactMap { window in
                window.resetsAt.map { window.remaining * 3600 / $0.timeIntervalSince(date) }
            }.min()
            return (active.map(\.remaining).min(), perHour)
        }
        // Every active account-wide window can block a request, regardless of the other windows.
        let codex = capacity(self.codex)
        let claude = capacity(self.claude.filter { $0.claudePeriod != nil })
        if codex.remaining == 0 { return claude.remaining == 0 ? nil : .claude }
        if claude.remaining == 0 { return .codex }
        // An imminent reset can inflate the hourly rate despite very little quota for the next turn.
        if let codex = codex.remaining, let claude = claude.remaining, codex != claude, min(codex, claude) < 5 {
            return codex > claude ? .codex : .claude
        }
        switch (codex.perHour, claude.perHour) {
        case let (codex?, claude?) where codex != claude: return codex > claude ? .codex : .claude
        case (_?, nil): return .codex
        case (nil, _?): return .claude
        case (nil, nil) where (codex.remaining != nil) != (claude.remaining != nil):
            return codex.remaining != nil ? .codex : .claude
        default: return fallback
        }
    }
}

struct UsageLimits: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            UsageLimitIndicator(engine: .codex) {
                await CodexUsageLimits.read()?.codex.map(\.display) ?? []
            }
            UsageLimitIndicator(engine: .claude, load: ClaudeUsageLimits.read)
        }
        .padding(.bottom, 12)
    }
}

private struct UsageLimitIndicator: View {
    let engine: Engine
    let load: () async -> [UsageLimitWindow]
    @ViewState private var windows: [UsageLimitWindow] = []
    @ViewState private var loading = true

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            switch engine {
            case .codex:
                let window = windows.min { $0.remaining < $1.remaining }
                row(engine.rawValue, window: window, at: context.date)
            case .claude:
                VStack(alignment: .leading, spacing: 6) {
                    Text(engine.rawValue).fontWeight(.medium)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(ClaudeUsagePeriod.allCases) { period in
                        row(period.title, window: windows.first { $0.claudePeriod == period }, at: context.date)
                    }
                }
            }
        }
        .font(.caption)
        .foregroundStyle(Color.faint)
        .task {
            while !Task.isCancelled {
                let snapshot = await load()
                guard !Task.isCancelled else { return }
                windows = snapshot
                loading = false
                try? await Task.sleep(for: .seconds(120))
            }
        }
    }

    private func row(_ title: String, window: UsageLimitWindow?, at date: Date) -> some View {
        let value = window?.remainingText ?? (loading ? L("Загрузка…") : L("Нет данных"))
        let countdown = window?.countdown(at: date)
        let details = windows.map(\.details).joined(separator: "\n")
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(title)
                Spacer(minLength: 4)
                Text(value).monospacedDigit()
            }
            if let window {
                ProgressView(value: window.remaining, total: 100)
                    .progressViewStyle(.linear)
                    .accessibilityHidden(true)
            }
            if let countdown {
                Text(countdown).font(.caption2).monospacedDigit().foregroundStyle(Color.faint)
            }
        }
        .help(windows.isEmpty ? value : details)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([value, countdown].compactMap { $0 }.joined(separator: ", "))
    }
}
