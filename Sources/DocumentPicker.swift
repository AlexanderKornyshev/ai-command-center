import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct DocumentPicker: View {
    var loadingChanged: (Bool)->Void = { _ in }
    var receive: ([AttachmentInput])->Void
    @ViewState private var loading = false
    @ViewState private var hovering = false
    @ViewState private var issue = ""
    static func fileURL(from provider: NSItemProvider) async throws -> URL {
        let bytes: Data = try await withCheckedThrowingContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier:UTType.fileURL.identifier) { data,error in
                if let data { continuation.resume(returning:data) }
                else { continuation.resume(throwing:error ?? BuroError(L("Не удалось принять файл."))) }
            }
        }
        guard let url = URL(dataRepresentation:bytes,relativeTo:nil), url.isFileURL else { throw BuroError(L("Перетащи файл из Finder.")) }
        return url
    }
    static func attachment(from provider:NSItemProvider) async throws -> AttachmentInput {
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            return AttachmentInput(file:try await fileURL(from:provider))
        }
        guard let type = AttachmentInput.dataTypes.first(where:{ provider.hasItemConformingToTypeIdentifier($0.identifier) }) else {
            throw BuroError(L("Не удалось прочитать перетащенное изображение."))
        }
        let data:Data = try await withCheckedThrowingContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier:type.identifier) { data,error in
                if let data { continuation.resume(returning:data) }
                else { continuation.resume(throwing:error ?? BuroError(L("Не удалось прочитать вложение."))) }
            }
        }
        let base = provider.suggestedName.map { ($0 as NSString).deletingPathExtension } ?? (type == .pdf ? L("Документ") : L("Изображение"))
        return AttachmentInput(name:base + "." + (type.preferredFilenameExtension ?? "bin"),data:data)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:3) {
            HStack {
                Image(systemName:"paperclip").foregroundStyle(Color.pine)
                Text(L("Перетащи файлы или вставь в текст через ⌘V")).foregroundStyle(Color.muted)
                Spacer()
                Button(L("Выбрать файлы…")) {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = false; panel.allowsMultipleSelection = true
                    if panel.runModal() == .OK { receive(panel.urls.map(AttachmentInput.init(file:))) }
                }.buttonStyle(SoftButton())
            }.padding(10).background((hovering ? Color.sage : Color.panel),in:RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).stroke(hovering ? Color.pine : Color.hairline,style:StrokeStyle(lineWidth:1,dash:[5,3])))
                .onDrop(of:[UTType.fileURL.identifier,UTType.image.identifier,UTType.pdf.identifier],isTargeted:$hovering){ providers in
                    guard !providers.isEmpty, !loading else { return false }
                    loading = true; loadingChanged(true)
                    Task { @MainActor in
                        defer { loading = false; loadingChanged(false) }
                        var inputs: [AttachmentInput] = []; issue = ""
                        for provider in providers {
                            do {
                                inputs.append(try await Self.attachment(from:provider))
                            } catch { issue = error.localizedDescription }
                        }
                        if !inputs.isEmpty { receive(inputs) }
                    }
                    return true
                }
            if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.orange) }
        }
    }
}
struct CardFiles: View {
    @ObservedObject var store: Workspace
    let card: Card
    @ViewState private var isSaving = false
    @ViewState private var error = ""
    private var items: [DocumentViewerItem] { store.viewerItems(card.documents,for:card) }
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:6) {
                Text(L("Документы")).font(.headline)
                if !items.isEmpty { Text(String(items.count)).font(.caption).foregroundStyle(Color.muted) }
                Spacer()
                if items.count > 1 {
                    Button(L("Открыть просмотр")) { DocumentViewerWindow.open(items,startAt:items.first?.id,from:NSApp.keyWindow) }
                        .buttonStyle(SoftButton()).help(L("Пролистать все документы задачи в отдельном окне"))
                }
            }
            if items.isEmpty { Text(L("Документов пока нет.")).font(.caption).foregroundStyle(Color.muted) }
            else { DocumentGallery(items:items) }
            DocumentPicker { files in
                isSaving = true; error = ""
                Task {
                    defer { isSaving = false }
                    do { try await store.saveAttachments(files,for:card,to:.documents) }
                    catch { self.error = error.localizedDescription }
                }
            }.disabled(isSaving || card.running == true)
            if isSaving { ProgressView().controlSize(.small) }
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
        }
    }
}
