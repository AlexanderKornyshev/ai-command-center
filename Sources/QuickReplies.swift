import SwiftUI

struct QuickReply: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var label: String? = nil

    // Кнопка подписывается своей подписью, иначе началом фразы.
    var title: String {
        if let label, !label.trim.isEmpty { return label.trim }
        let line = text.split(whereSeparator:\.isNewline).first.map(String.init)?.trim ?? ""
        return line.count > 30 ? String(line.prefix(29)).trim + "…" : line
    }
}

final class QuickReplies: ObservableObject {
    static let shared = QuickReplies()
    static let limit = 40
    // Первый запуск получает примеры, дальше справочник живёт так, как его правит владелец.
    /// Вычисляемое свойство, а не константа: заготовки зависят от выбранного языка.
    static var starters: [String] { [L("Исполняй"),L("Сделай деплой"),L("Покажи результат")] }
    @Published private(set) var items: [QuickReply] = []
    private var file: URL?

    func open(directory: URL) {
        let url = directory.appendingPathComponent("quick-replies.json")
        file = url
        if let stored = try? JSONDecoder().decode([QuickReply].self,from:Data(contentsOf:url)) {
            items = stored
            return
        }
        items = Self.starters.map { QuickReply(text:$0) }
        try? write(items)
    }

    func reply(_ id: UUID) -> QuickReply? { items.first { $0.id == id } }

    func save(text: String, label: String = "", replacing id: UUID? = nil) throws {
        var entry = QuickReply(text:text.trim,label:label.trim.isEmpty ? nil : label.trim)
        guard !entry.text.isEmpty else { throw BuroError(L("Укажи текст готового сообщения.")) }
        if let other = items.first(where: { $0.id != id && $0.title.lowercased() == entry.title.lowercased() }) {
            throw BuroError(L("Кнопка «%@» уже есть. Поменяй подпись или текст.",other.title))
        }
        var next = items
        if let id, let at = next.firstIndex(where: { $0.id == id }) {
            entry.id = id
            next[at] = entry
        } else {
            guard next.count < Self.limit else {
                throw BuroError(L("В справочнике уже %d сообщений. Удали ненужное, чтобы добавить новое.",Self.limit))
            }
            next.append(entry)
        }
        try write(next)
    }

    func remove(_ id: UUID) throws {
        guard items.contains(where: { $0.id == id }) else { return }
        try write(items.filter { $0.id != id })
    }

    // Фраза встаёт туда, где стоит курсор, и не склеивается с соседними словами.
    static func insertion(_ phrase: String, into text: String, at range: NSRange) -> String {
        let body = text as NSString
        let start = max(0,min(range.location,body.length))
        let end = max(start,min(range.location + range.length,body.length))
        var result = phrase.trim
        guard !result.isEmpty else { return result }
        if start > 0, let previous = body.substring(with:NSRange(location:start - 1,length:1)).first,
           !previous.isWhitespace { result = " " + result }
        if end < body.length, let next = body.substring(with:NSRange(location:end,length:1)).first,
           !next.isWhitespace { result += " " }
        return result
    }

    private func write(_ next: [QuickReply]) throws {
        if let file { try JSONEncoder().encode(next).writeAtomically(to:file) }
        items = next
    }
}

struct QuickReplyBar: View {
    @ObservedObject private var replies = QuickReplies.shared
    let editor: MessageEditor.Handle

    var body: some View {
        if !replies.items.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing:6) {
                    ForEach(replies.items) { reply in
                        Button(reply.title) { editor.insert(reply.text) }
                            .buttonStyle(SoftButton()).help(reply.text)
                            .accessibilityIdentifier("quick-reply")
                    }
                }.padding(.vertical,1)
            }.scrollIndicators(.hidden).fixedSize(horizontal:false,vertical:true)
                .accessibilityIdentifier("quick-replies")
        }
    }
}
