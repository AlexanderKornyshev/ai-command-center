// Modified in the fork: accept both reset timestamp formats returned by Claude Code.
import Foundation

enum ClaudeUsagePeriod: CaseIterable, Identifiable {
    case session, week

    var id: Self { self }
    var title: String { self == .session ? L("Сессия") : L("Неделя") }
}

enum ClaudeUsageLimits {
    private struct Result: Decodable {
        let type: String
        let subtype: String?
        let result: String?
        let usage: Usage?

        struct Usage: Decodable {
            let input_tokens: Int
            let output_tokens: Int
            let cache_creation_input_tokens: Int?
            let cache_read_input_tokens: Int?

            var usedModel: Bool {
                input_tokens != 0 || output_tokens != 0
                    || (cache_creation_input_tokens ?? 0) != 0 || (cache_read_input_tokens ?? 0) != 0
            }
        }
    }

    static func read() async -> [UsageLimitWindow] {
        await Task.detached(priority: .utility) { (try? fetch()) ?? [] }.value
    }

    private static func fetch() throws -> [UsageLimitWindow] {
        let process = Process()
        let output = Pipe()
        process.executableURL = try LocalCLI.path(.claude)
        process.arguments = ["-p", "--safe-mode", "--setting-sources", "", "--no-session-persistence",
                             "--tools", "", "--verbose", "--output-format", "stream-json", "/usage"]
        var environment = LocalCLI.environment()
        environment["CLAUDE_CODE_SKIP_PROMPT_HISTORY"] = "1"
        environment["DISABLE_AUTOUPDATER"] = "1"
        environment["TZ"] = "UTC"
        environment["LC_ALL"] = "en_US.UTF-8"
        process.environment = environment
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()

        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 15, execute: timeout)
        defer { timeout.cancel() }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return [] }
        return parse(data)
    }

    static func parse(_ data: Data, asOf date: Date = .now) -> [UsageLimitWindow] {
        let decoder = JSONDecoder()
        for line in data.split(separator: 10).reversed() {
            guard let event = try? decoder.decode(Result.self, from: line), event.type == "result" else { continue }
            guard event.subtype == "success", event.usage?.usedModel == false, let report = event.result else { return [] }
            return report.split(whereSeparator: \.isNewline).compactMap { parseWindow($0, asOf: date) }
        }
        return []
    }

    private static func parseWindow(_ line: Substring, asOf date: Date) -> UsageLimitWindow? {
        let pattern = /^(Current session|Current week)(?: \(([^)]+)\))?:\s*(\d+(?:\.\d+)?)\s*%\s+used(?:\s*[·•]\s*resets (.+))?\s*$/
        guard let match = String(line).trim.firstMatch(of: pattern),
              let percent = Double(match.3), (0...100).contains(percent) else { return nil }
        let model = match.2.map(String.init)
        let period: ClaudeUsagePeriod = match.1 == "Current session" ? .session : .week
        let modelLimit = model.flatMap { $0.lowercased() == "all models" ? nil : $0 }
        let label = modelLimit.map { "\(period.title) (\($0))" } ?? period.title
        let resetsAt = match.4.flatMap { resetDate($0, asOf: date) }
        let resetDescription = match.4.map { L("Сброс ") + $0 }
        return UsageLimitWindow(usedPercent: percent, label: label, resetsAt: resetsAt,
                                resetDescription: resetDescription, claudePeriod: modelLimit == nil ? period : nil)
    }

    private static func resetDate(_ text: Substring, asOf date: Date) -> Date? {
        let pattern = /^(?<month>[A-Za-z]{3,9}) (?<day>\d{1,2})(?:,? (?<year>\d{4}))?(?: at |, )(?<hour>\d{1,2})(?::(?<minute>\d{2}))?\s*(?<meridiem>[ap]m)(?: \((?<zone>[^)]+)\))?$/.ignoresCase()
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        guard let match = text.wholeMatch(of: pattern),
              let monthIndex = months.firstIndex(of: match.month.prefix(3).lowercased()),
              let day = Int(match.day), (1...31).contains(day),
              let hour = Int(match.hour), (1...12).contains(hour),
              let zone = TimeZone(identifier: match.zone.map(String.init) ?? "UTC") else { return nil }
        let minute = match.minute.flatMap { Int($0) } ?? 0
        guard minute < 60 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let year = calendar.component(.year, from: date)
        let years = match.year.flatMap { Int($0) }.map { [$0] } ?? [year - 1, year, year + 1]
        let month = monthIndex + 1
        let hourOfDay = hour % 12 + (match.meridiem.lowercased() == "pm" ? 12 : 0)
        return years.compactMap { year -> Date? in
            let components = DateComponents(year: year, month: month, day: day, hour: hourOfDay, minute: minute)
            guard let reset = calendar.date(from: components), calendar.component(.month, from: reset) == month else { return nil }
            return reset
        }.min { abs($0.timeIntervalSince(date)) < abs($1.timeIntervalSince(date)) }
    }
}
