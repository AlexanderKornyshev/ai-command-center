import SwiftUI

struct PreparedHandoff: Codable, Equatable {
    let command: String
    let recipient: UUID

    static func requested(_ text: String, sender: String) -> Bool {
        var command = text.trim.lowercased()
        let prefix = sender.trim.lowercased() + ","
        if command.hasPrefix(prefix) { command = String(command.dropFirst(prefix.count)).trim }
        command = command.replacing(/^пожалуйста[\s,]+/,with:"")
        guard let preparation = command.prefixMatch(of: /(?:подготовь|составь|напиши|оформи)(?:\s+[\p{L}-]+){0,4}\s+(?:тз|техзадание|техническо[её] задание)\b/) else { return false }
        let remainder = command[preparation.range.upperBound...]
        guard let match = remainder.wholeMatch(of: /([^«»"“”?!\n.;:]*?)(?:\s+(?:и|затем)\s+|,\s*(?:(?:и|затем)\s+)?)передай\s+(?:(?:его|её|ее|тз|задачу|поручение)\s+)?(разработчику|агенту разработки|ему)(?:\s+на реализацию)?(?:,?\s+пожалуйста)?[.!]?/),
              !match.1.contains(/\b(?:не передавай|не отправляй|без передачи)\b/) else { return false }
        return match.2 != "ему" || match.1.contains(/\bдля\s+(?:агента разработки|разработчика)\b/)
    }

    struct Draft: Decodable {
        enum State: String, Decodable { case ready, question, cancelled }
        let state: State
        let text: String

        static let schema = """
        {"type":"object","additionalProperties":false,"required":["state","text"],"properties":{"state":{"type":"string","enum":["ready","question","cancelled"]},"text":{"type":"string"}}}
        """

        static func read(_ answer: String) throws -> Self {
            guard let draft = try? JSONDecoder().decode(Self.self,from:Data(answer.utf8)), !draft.text.trim.isEmpty else {
                throw BuroError(L("Агент не вернул готовое ТЗ или вопрос по нему. Можно повторить поручение."))
            }
            return draft
        }
    }
}

struct HandoffRequest: Identifiable {
    let id = UUID()
    let command: String
    let recipient: UUID?

    static func from(_ text: String, candidates: [Area], sender: String? = nil) -> Self? {
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let commandWords = words.drop(while:{ $0 == "пожалуйста" || $0 == sender?.lowercased() })
        guard let first = commandWords.first,
              ["передай","передать","передайте","делегируй","переназначь"].contains(first) else { return nil }
        let names = Set(commandWords.dropFirst())
        let matches = candidates.filter { area in
            [area.agent,area.name].contains { name in
                let lower = name.trim.lowercased()
                let stem = lower.last.map { "айяь".contains($0) } == true ? String(lower.dropLast()) : lower
                let forms = [lower,stem+"у",stem+"ю",stem+"е",stem+"и"]
                return forms.contains { candidate in
                    let pieces = candidate.split { !$0.isLetter && !$0.isNumber }.map(String.init)
                    return !pieces.isEmpty && pieces.allSatisfy(names.contains)
                }
            }
        }
        let taskWords: Set<String> = ["задачу","работу","разработку","разработки","тикет","поручение","агенту"]
        guard !matches.isEmpty || !taskWords.isDisjoint(with:names) else { return nil }
        return Self(command:text,recipient:matches.count == 1 ? matches[0].id : nil)
    }

    static func brief(for card: Card, from sender: Area, command: String) -> String {
        let history = card.visibleActivity
        var parts = [([card.reference,card.title].filter { !$0.isEmpty }.joined(separator:" · "))]
        if !command.trim.isEmpty { parts.append("**Поручение владельца**\n" + command.trim) }
        if !card.detail.trim.isEmpty { parts.append("**Исходная постановка**\n" + card.detail.trim) }
        if let result = history.last(where:{ Engine(rawValue:$0.label) != nil }) {
            parts.append("**Результат · " + (result.authorName ?? sender.agent) + "**\n" + result.text)
        }
        if let incoming = history.last(where:{ $0.label == "Получено от агента" }), incoming.text.contains("\n\n"),
           history.last(where:{ $0.label == "Получено от агента" || Engine(rawValue:$0.label) != nil })?.id == incoming.id {
            parts.append(incoming.text)
        }
        return parts.joined(separator:"\n\n")
    }
}

extension Workspace {
    func handoff(sourceID: UUID, recipientID: UUID, brief: String, request: HandoffRequest) throws -> Card {
        var target: Card?
        guard try change({ data in
            target = try data.handoff(sourceID:sourceID,recipientID:recipientID,brief:brief,request:request)
        }), let target else { throw BuroError(error ?? L("Не удалось сохранить передачу.")) }
        return target
    }
}

extension Board {
    mutating func handoff(sourceID: UUID, recipientID: UUID, brief: String, request: HandoffRequest,
                          preparedDocuments: [CardDocument]? = nil) throws -> Card {
        guard let sourceIndex = cards.firstIndex(where:{ $0.id == sourceID }),
              let project = projects.first(where:{ $0.id == cards[sourceIndex].project }),
              let sender = project.areas.first(where:{ $0.id == cards[sourceIndex].area }),
              let recipient = project.areas.first(where:{ $0.id == recipientID }), recipient.id != sender.id,
              preparedDocuments == nil || recipient.kind == .development,
              !brief.trim.isEmpty else { throw BuroError(L("Выбери другого агента проекта и укажи поручение.")) }
        var source = cards[sourceIndex]
        if let previous = source.activity.first(where:{ $0.id == request.id })?.peerCardID,
           let already = cards.first(where:{ $0.id == previous }) { return already }
        let root = source.handoffRoot ?? source.id
        let targetIndex = cards.firstIndex { $0.project == source.project && ($0.id == root || $0.handoffRoot == root) && $0.area == recipientID }
        let existing = targetIndex.map { cards[$0] }
        guard source.running != true, preparedDocuments != nil || existing?.running != true else {
            throw BuroError(L("Дождись завершения текущего запуска в карточке."))
        }
        var target = existing ?? Card(project:source.project,area:recipientID,title:source.title,detail:brief,reference:source.reference,handoffRoot:root)
        let pending = preparedDocuments == nil ? (source.draftDocuments ?? []) : []
        var documents = target.documents ?? []
        for var document in (preparedDocuments ?? ((source.documents ?? []) + pending)) where !documents.contains(where:{ $0.id == document.id }) {
            document.ownerCard = document.ownerCard ?? source.id
            documents.append(document)
        }
        target.documents = documents
        let now = Date()
        target.updated = now
        if target.stage == .done && !target.isSupportTicket { target.stage = .inbox }
        let receipt = L("От ") + sender.agent + " · " + sender.name
        target.activity.append(Activity(label:"Получено от агента",text:existing == nil ? receipt : receipt + "\n\n" + brief,peerCardID:source.id))
        if !request.command.isEmpty && source.draft.trim == request.command.trim { source.draft = "" }
        if !pending.isEmpty {
            source.documents = (source.documents ?? []) + pending
            source.draftDocuments = nil
        }
        if !request.command.isEmpty {
            source.activity.append(Activity(label:"Поручение",text:request.command,attachedFiles:pending.map(\.name)))
        }
        source.updated = now
        if recipient.kind == .development { source.pendingHandoff = nil }
        source.activity.append(Activity(id:request.id,label:"Передано агенту",text:recipient.agent + " · " + recipient.name,peerCardID:target.id))
        cards[sourceIndex] = source
        if let targetIndex { cards[targetIndex] = target }
        else { target = appendNewCard(target) }
        return target
    }
}

struct HandoffForm: View {
    @Environment(\.dismiss) var dismiss
    let candidates: [Area]
    let send: (UUID,String,Bool) throws -> Void
    @ViewState private var recipient: UUID?
    @ViewState private var brief: String
    @ViewState private var issue = ""

    init(candidates:[Area], request:HandoffRequest, brief:String, send:@escaping (UUID,String,Bool) throws -> Void) {
        self.candidates = candidates
        self.send = send
        _recipient = State(initialValue:request.recipient ?? (request.command.isEmpty && candidates.count == 1 ? candidates.first?.id : nil))
        _brief = State(initialValue:brief)
    }
    func submit(start:Bool) {
        guard let recipient else { return }
        do { try send(recipient,brief.trim,start); dismiss() }
        catch { issue = error.localizedDescription }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text(L("Передать задачу")).font(.title2.bold())
            Picker(L("Кому"),selection:$recipient) {
                Text(L("Выбери агента")).tag(nil as UUID?)
                ForEach(candidates) { area in Text(area.agent + " · " + area.name).tag(Optional(area.id)) }
            }
            Text(L("Поручение")).font(.headline)
            TextEditor(text:$brief).font(.body).frame(minHeight:250)
            if !issue.isEmpty { Text(issue).foregroundStyle(.orange) }
            HStack {
                Button(L("Отмена")){ dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(L("Передать")){ submit(start:false) }.disabled(recipient == nil || brief.trim.isEmpty)
                Button(L("Передать и начать")){ submit(start:true) }.buttonStyle(SolidButton())
                    .disabled(recipient == nil || brief.trim.isEmpty)
            }
        }.padding(22).frame(minWidth:570,idealWidth:680,minHeight:390,idealHeight:530)
            .foregroundStyle(Color.ink).background(Color.paper)
    }
}
