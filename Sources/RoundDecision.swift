import Foundation

struct RoundDecision: Decodable {
    let agreement: Bool
    let answer: String
    let difference: String

    static let schema = """
    {"type":"object","additionalProperties":false,"required":["agreement","answer","difference"],"properties":{"agreement":{"type":"boolean"},"answer":{"type":"string"},"difference":{"type":"string"}}}
    """

    init(response: String) throws {
        guard let decision = try? JSONDecoder().decode(Self.self,from:Data(response.utf8)),
              !decision.answer.trim.isEmpty,
              decision.agreement == decision.difference.trim.isEmpty else {
            throw BuroError(L("Агент не вернул однозначный результат проверки. Можно повторить поручение."))
        }
        agreement = decision.agreement
        answer = decision.answer.trim
        difference = decision.difference.trim
    }

    var conclusion: String {
        agreement ? answer : answer + "\n\n**" + L("Осталось уточнить") + "**\n\n" + difference
    }
}

extension Card {
    // Older builds saved a CLI request followed by a reply for each half-round.
    // Keep the original records on disk and expose only a completed final turn.
    var visibleActivity: [Activity] {
        var halfTurns = 0
        var expected: (label:String, final:Bool)?
        return activity.compactMap { entry in
            if entry.label == "Запуск" || entry.label == "Поручение" {
                halfTurns = 0
                expected = nil
            }
            if entry.label == "Передано в CLI",
               let match = entry.text.wholeMatch(of:/Раунд (\d+)\/(\d+) · (Codex|Claude Code)/),
               let cap = Int(match.2), TeamMode.limits.contains(cap) {
                halfTurns += 1
                expected = (String(match.3),Int(match.1) == cap && halfTurns == cap * 2)
                return nil
            }
            if let step = expected, entry.label == step.label {
                expected = nil
                return step.final ? entry : nil
            }
            return entry
        }
    }
}
