import Foundation

struct CardDocument: Identifiable, Codable, Equatable {
    var id = UUID()
    let name: String
    var size: Int64
    var ownerCard: UUID?
    func url(in directory: URL) -> URL {
        directory.appendingPathComponent(id.uuidString,isDirectory:true).appendingPathComponent((name as NSString).lastPathComponent)
    }
}
enum TaskDocuments {
    static func directory(workspace: URL, card: UUID) -> URL {
        workspace.deletingLastPathComponent().appendingPathComponent("Documents",isDirectory:true).appendingPathComponent(card.uuidString,isDirectory:true)
    }
    static func copy(_ sources: [AttachmentInput], to directory: URL) throws -> [CardDocument] {
        let fm = FileManager.default
        var saved: [CardDocument] = [], created: [URL] = []
        do {
            for source in sources {
                try Task.checkCancellation()
                var record = CardDocument(name:source.name,size:0)
                let path = record.url(in:directory)
                let parent = path.deletingLastPathComponent()
                try fm.createDirectory(at:parent,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                created.append(parent)
                switch source.source {
                case .file(let file):
                    let access = file.startAccessingSecurityScopedResource()
                    defer { if access { file.stopAccessingSecurityScopedResource() } }
                    let src = file.resolvingSymlinksInPath()
                    let info = try src.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey])
                    guard file.isFileURL, info.isRegularFile == true else { throw BuroError(L("Выбери файл: ") + source.name) }
                    try fm.copyItem(at:src,to:path)
                    record.size = Int64(info.fileSize ?? 0)
                case .bytes(let data):
                    try data.write(to:path)
                    record.size = Int64(data.count)
                }
                try fm.setAttributes([.posixPermissions:0o400],ofItemAtPath:path.path)
                saved.append(record)
            }
            return saved
        } catch {
            for folder in created { try? fm.removeItem(at:folder) }
            throw error
        }
    }
    static func discard(_ records: [CardDocument], in folder: URL) {
        for record in records { try? FileManager.default.removeItem(at:record.url(in:folder).deletingLastPathComponent()) }
    }
}
enum AttachmentDestination { case newCard, documents, draft }
extension Workspace {
    @MainActor
    func saveDocuments(_ sources: [URL], for card: Card, creating: Bool) async throws {
        try await saveAttachments(sources.map(AttachmentInput.init(file:)),for:card,to:creating ? .newCard : .documents)
    }
    @MainActor func saveAttachments(_ sources:[AttachmentInput],for card:Card,to destination:AttachmentDestination) async throws {
        let creating = destination == .newCard
        let directory = TaskDocuments.directory(workspace:file,card:card.id)
        let records = try await Task.detached(priority:.userInitiated) { try TaskDocuments.copy(sources,to:directory) }.value
        do {
            guard board.projects.first(where:{ $0.id == card.project })?.areas.contains(where:{ $0.id == card.area }) == true else { throw BuroError(L("Агент уже удалён.")) }
            if !creating && !board.cards.contains(where:{ $0.id == card.id }) { throw BuroError(L("Карточка не найдена.")) }
            let ok = change { board in
                if creating {
                    var new = card
                    new.documents = records
                    board.appendNewCard(new)
                }
                else if let i = board.cards.firstIndex(where:{ $0.id == card.id }) {
                    if destination == .draft { board.cards[i].draftDocuments = (board.cards[i].draftDocuments ?? []) + records }
                    else { board.cards[i].documents = (board.cards[i].documents ?? []) + records }
                    board.cards[i].updated = Date()
                }
            }
            guard ok else { throw BuroError(error ?? L("Не удалось сохранить карточку.")) }
        } catch { TaskDocuments.discard(records,in:directory); throw error }
    }
    @MainActor func attachToDraft(_ inputs:[AttachmentInput], card:Card) {
        guard !inputs.isEmpty else { return }
        objectWillChange.send()
        draftImports[card.id,default:0] += 1
        Task {
            defer { objectWillChange.send(); draftImports[card.id,default:1] -= 1; if draftImports[card.id] == 0 { draftImports[card.id] = nil } }
            do { try await saveAttachments(inputs,for:card,to:.draft) }
            catch { self.error = error.localizedDescription }
        }
    }
    func removeDraftDocument(_ doc:CardDocument, from id:UUID) {
        guard let index = board.cards.firstIndex(where:{ $0.id == id }), board.cards[index].draftDocuments?.contains(where:{ $0.id == doc.id }) == true else { return }
        if change({ $0.cards[index].draftDocuments?.removeAll { $0.id == doc.id } }) {
            TaskDocuments.discard([doc],in:TaskDocuments.directory(workspace:file,card:id))
        }
    }
    func documentDirectory(_ document: CardDocument, for card: Card) -> URL {
        TaskDocuments.directory(workspace:file,card:document.ownerCard ?? card.id)
    }
    func documentContext(_ card: Card) -> String {
        return (card.documents ?? []).map { file in
            file.name + " — " + file.url(in:documentDirectory(file,for:card)).path
        }.joined(separator:"\n")
    }
}
