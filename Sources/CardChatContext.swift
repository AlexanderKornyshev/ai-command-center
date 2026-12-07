import Foundation

enum CardChatRoute: String, Codable, CaseIterable {
    case native, chatGPT, claudeWeb, openCode

    var title: String {
        switch self {
        case .native: return "Локальный исполнитель"
        case .chatGPT: return "ChatGPT · сайт"
        case .claudeWeb: return "Claude · сайт"
        case .openCode: return "OpenCode · Ubuntu"
        }
    }

    var website: URL? {
        switch self {
        case .chatGPT: return URL(string:"https://chatgpt.com/")
        case .claudeWeb: return URL(string:"https://claude.ai/")
        default: return nil
        }
    }
}

extension Card {
    /// Retain the initial request and the most recent contribution of each participant.
    /// Two successive answers by the same participant may be the draft and its review.
    var continuationEntries: [Activity] {
        let pending = Set((queuedMessages ?? []).map(\.id))
        let entries = visibleActivity.filter { !pending.contains($0.id) && ($0.label == "Поручение" || $0.isAgentReply) }
        let answers = entries.filter(\.isAgentReply)
        var ids = Set(answers.suffix(2).map(\.id))
        var authors = Set<String>()
        for item in answers.reversed() where authors.insert(item.label).inserted { ids.insert(item.id) }
        if let first = entries.first(where:{ $0.label == "Поручение" }) { ids.insert(first.id) }
        if let latest = entries.last(where:{ $0.label == "Поручение" }) { ids.insert(latest.id) }
        return entries.filter { ids.contains($0.id) }
    }
}

struct CardChatRequest {
    let text: String
    let hasContext: Bool
    let shortened: Bool

    init(card: Card, message: String, limit: Int) {
        let entries = card.continuationEntries
        var pieces: [(String,String)] = []
        func add(_ label: String, _ value: String?) {
            guard let body = value?.trim, !body.isEmpty, body != message.trim,
                  !pieces.contains(where:{ $0.1 == body }) else { return }
            pieces.append((label,body))
        }
        add("Постановка",card.detail)
        for entry in entries { add(entry.label,entry.text) }
        if !entries.contains(where: \.isAgentReply) { add("Ответ Ubuntu",card.sharedUbuntuAnswer) }
        let message = message.trim
        hasContext = !pieces.isEmpty
        guard hasContext else { text = message; shortened = false; return }
        let suffix = "Новое поручение\n" + message
        let fixed = pieces.reduce(suffix.utf8.count) { $0 + $1.0.utf8.count + 3 }
        let fullSize = fixed + pieces.reduce(0) { $0 + $1.1.utf8.count }
        let mark = "\n[…]\n"
        // Reserve space for every section. If the new message fills the limit, let the UI ask for a shorter message.
        let budget = max(mark.utf8.count + 12,(limit - fixed) / pieces.count)
        var clipped = false
        let sections = pieces.map { label,body -> String in
            var value = body
            if fullSize > limit && body.utf8.count > budget {
                let room = budget - mark.utf8.count
                func part(_ bytes: ArraySlice<UInt8>) -> String {
                    String(decoding:bytes,as:UTF8.self).trimmingCharacters(in:CharacterSet(charactersIn:"\u{FFFD}"))
                }
                let bytes = Array(body.utf8)
                value = part(bytes.prefix(room*2/3)) + mark + part(bytes.suffix(room-room*2/3))
                clipped = true
            }
            return label + "\n" + value + "\n\n"
        }
        text = sections.joined() + suffix
        shortened = clipped
    }
}
