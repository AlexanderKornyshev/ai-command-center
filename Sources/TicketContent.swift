import Foundation

enum FeedTurn: String, Codable { case support, client, other }

struct TicketInfo: Codable, Equatable {
    var status: String?
    var statusLabel: String?
    var created: String?
    var assignee: String?
    var requester: String?

    var displayedStatus: String {
        if let statusLabel, !statusLabel.isEmpty { return statusLabel }
        let names = ["created":L("Новый"),"in_progress":L("В работе"),"waiting_user":L("Ждём клиента"),
                     "waiting_external":L("Ждём внешнего решения"),"resolved":L("Решён"),
                     "ready_for_implementation":L("Готово к реализации"),"implementation":L("На реализацию"),"closed":L("Закрыто")]
        return status.flatMap { names[$0] ?? $0 } ?? L("Не указан")
    }
    static func dateText(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let date = try? Date(raw,strategy:.iso8601)
        let fractional = date ?? (try? Date(raw,strategy:.iso8601.time(includingFractionalSeconds:true)))
        return fractional?.formatted(Date.FormatStyle(date:.numeric,time:.shortened,locale:LanguageManager.shared.language.locale)) ?? raw
    }
}

struct TicketPost: Codable, Identifiable, Equatable {
    var id: Int
    var author: String?
    var actor: String?
    var visibility: String?
    var date: String?
    var body: String
    var files: [String]

    var byline: String {
        let names = ["user":L("Пользователь"),"support":L("Поддержка"),"system":L("Система"),"agent":L("Агент")]
        return author ?? actor.flatMap { names[$0] } ?? L("Автор не указан")
    }
}

// Version 0.4 stored the generated header and message bylines in one string.
struct TicketContent {
    var info: TicketInfo
    var posts: [TicketPost]
    var countKnown: Bool

    init(_ card: Card) {
        if let posts = card.ticketPosts {
            info = card.ticketInfo ?? TicketInfo()
            self.posts = posts
            countKnown = true
            return
        }
        var body = card.detail
        var oldInfo = TicketInfo()
        let header = body.components(separatedBy:"\n\n").first ?? ""
        if header.hasPrefix("Сервер: ") {
            body = String(body.dropFirst(header.count)).trimmingCharacters(in:.newlines)
            for line in header.components(separatedBy:"\n") {
                guard let split = line.range(of:": ") else { continue }
                let value = String(line[split.upperBound...])
                switch line[..<split.lowerBound] {
                case "Ответственный": oldInfo.assignee = value
                case "Автор": oldInfo.requester = value
                default: break
                }
            }
        }
        info = card.ticketInfo ?? oldInfo
        posts = []
        countKnown = true
        var lines: [String] = []
        for line in body.components(separatedBy:"\n") {
            let fields = line.components(separatedBy:" · ")
            if fields.count >= 2, ["public","internal"].contains(fields.last ?? ""),
               (posts.isEmpty || lines.last == ""), let stamp = fields.first, (try? Date(stamp,strategy:.iso8601)) != nil {
                if !posts.isEmpty { posts[posts.count-1].body = lines.joined(separator:"\n").trimmingCharacters(in:.newlines) }
                else if lines.contains(where:{ !$0.isEmpty }) { countKnown = false }
                let name = fields.dropFirst().dropLast().joined(separator:" · ")
                posts.append(TicketPost(id:posts.count,author:name.isEmpty ? nil : name,visibility:fields.last,date:stamp,body:"",files:[]))
                lines = []
            } else { lines.append(line) }
        }
        if !posts.isEmpty && countKnown { posts[posts.count-1].body = lines.joined(separator:"\n").trimmingCharacters(in:.newlines) }
        else if !body.isEmpty {
            countKnown = false
            posts = [TicketPost(id:0,body:body,files:[])]
        }
    }
}
