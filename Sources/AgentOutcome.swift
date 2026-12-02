import Foundation

/// Control records apply only at the beginning of a final agent reply.
struct AgentOutcome {
    let blocked: Bool
    let handoff: Bool
    let body: String

    init(_ text: String) {
        let lines = text.trim.split(separator:"\n",maxSplits:1,omittingEmptySubsequences:false)
        let first = String(lines.first ?? "").trim
        handoff = first == "[HANDOFF:DEVELOPMENT]"
        let marked = first == "[BLOCKED]"
        let heading = first.replacingOccurrences(of:"’",with:"'").replacingOccurrences(of:"**",with:"").lowercased()
        blocked = marked || heading.firstMatch(of:/^(?:(?:я |сам |самостоятельно )?(?:сделать |выполнить )?не могу (?:выполнить|сделать|опубликовать|продолжить|отправить)|сам сделать не могу|публикация в этом запуске не выполнена|(?:я )?не можу (?:виконати|зробити|опублікувати|продовжити|надіслати)\b|i (?:cannot|can't|am unable to) (?:complete|perform|publish|push|proceed|execute)\b)/) != nil
        body = handoff || marked ? (lines.count == 2 ? String(lines[1]).trim : "") : text.trim
    }
}
