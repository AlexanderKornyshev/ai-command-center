import Foundation

struct AgentQuotaExceeded: LocalizedError {
    let detail: String
    var resetsAt: Date? = nil
    var errorDescription: String? { detail }

    static func detect(_ message: String, engine: Engine, metadata: Any? = nil, resetsAt: Date? = nil) -> Self? {
        let detail = message.trim
        let lower = detail.lowercased().replacingOccurrences(of:"’",with:"'")
        let code = (metadata as? String) ?? (metadata as? [String:Any])?.keys.first ?? ""
        let confirmed: Bool
        switch engine {
        case .claude:
            confirmed = ["you've hit your session limit", "you've hit your weekly limit", "you've hit your usage limit",
                         "you've hit your limit", "you have reached your usage limit"].contains(where:lower.hasPrefix)
                || lower.hasPrefix("api error: 429")
        case .codex:
            confirmed = ["usageLimitExceeded","usage_limit_reached","usage_limit_exceeded","rate_limit_exceeded",
                         "subscription_sharing_usage_limit_exceeded"].contains(code)
                || ["you've hit your usage limit","you've reached your usage limit","you have reached your usage limit",
                    "usage limit exceeded","usage limit has been reached"].contains(where:lower.hasPrefix)
        }
        guard confirmed || resetsAt != nil else { return nil }
        return Self(detail:detail.isEmpty ? L("Исчерпан лимит %@.",engine.rawValue) : detail,resetsAt:resetsAt)
    }

    static func codexError(_ error: [String:Any]?, fallback: String) -> Error {
        let message = error?["message"] as? String ?? fallback
        if let quota = detect(message,engine:.codex,metadata:error?["codexErrorInfo"] ?? error?["code"]) { return quota }
        return BuroError(message)
    }
}

/// Храним только команды и статус. Вывод команд и содержимое файлов остаются в рабочей папке.
struct AgentCommandProgress {
    struct Completed {
        let command: String
        let succeeded: Bool
    }
    private(set) var startedCommand = false
    private(set) var completed: [Completed] = []
    private var running: [String:String] = [:]
    var hasUnfinishedCommand: Bool { !running.isEmpty }

    mutating func begin(id: String?, command: String?) {
        startedCommand = true
        if let id { running[id] = command ?? "" }
    }

    mutating func finish(id: String?, command: String? = nil, succeeded: Bool?) {
        guard let succeeded else { return }
        let started = id.flatMap { running.removeValue(forKey:$0) }
        guard let text = (command ?? started)?.trim,
              !text.isEmpty, text.count <= 4_000 else { return }
        startedCommand = true
        completed.append(Completed(command:text,succeeded:succeeded))
        if completed.count > 40 { completed.removeFirst() }
    }

    static func plannedCommand(_ command: String, in checks: String) -> String? {
        let wrappers = ["/bin/zsh -lc ", "/bin/bash -lc ", "/bin/sh -c ", "zsh -lc ", "bash -lc ", "sh -c "]
        var command = command
        if let wrapper = wrappers.first(where:command.hasPrefix) {
            command = String(command.dropFirst(wrapper.count)).trim
            if command.count > 1, let quote = command.first, ["'", "\""].contains(quote), command.last == quote {
                command = String(command.dropFirst().dropLast())
            }
        }
        return command.isEmpty || !checks.contains(command) ? nil : command
    }
}
