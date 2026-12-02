import SwiftUI
import ImageIO
import PDFKit
import UniformTypeIdentifiers

struct AttachmentInput: Identifiable {
    enum Source { case file(URL), bytes(Data) }
    let id = UUID()
    let name: String
    let source: Source

    init(file: URL) { name = file.lastPathComponent; source = .file(file) }
    init(name: String, data: Data) {
        self.name = (name as NSString).lastPathComponent
        source = .bytes(data)
    }
    static let dataTypes: [UTType] = [.png,.jpeg,.gif,.webP,.heic,.pdf,.tiff]
    static let dragTypes: [NSPasteboard.PasteboardType] = [.fileURL] + dataTypes.map { .init($0.identifier) }

    static func read(_ pasteboard:NSPasteboard) -> [AttachmentInput] {
        (pasteboard.pasteboardItems ?? []).compactMap { item in
            if let raw = item.string(forType:.fileURL), let url = URL(string:raw), url.isFileURL {
                return AttachmentInput(file:url)
            }
            for type in dataTypes {
                guard let data = item.data(forType:.init(type.identifier)), !data.isEmpty else { continue }
                let title = type == .pdf ? L("Документ") : L("Изображение")
                if type == .tiff, let png = NSBitmapImageRep(data:data)?.representation(using:.png,properties:[:]) {
                    return AttachmentInput(name:title + ".png",data:png)
                }
                return AttachmentInput(name:title + "." + (type.preferredFilenameExtension ?? "bin"),data:data)
            }
            return nil
        }
    }
}

struct AttachmentIcon: View {
    let source: AttachmentInput.Source
    let id: UUID
    @ViewState private var thumbnail: CGImage?

    /// Доступно тесту: кадр изображения или первая страница PDF для файла и для вставленных байтов.
    nonisolated static func preview(_ source:AttachmentInput.Source) -> CGImage? {
        switch source {
        case .file(let url):
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let image = CGImageSourceCreateWithURL(url as CFURL,nil), let frame = scaled(image) { return frame }
            guard url.pathExtension.lowercased() == "pdf" else { return nil }
            return firstPage(PDFDocument(url:url))
        case .bytes(let data):
            if let image = CGImageSourceCreateWithData(data as CFData,nil), let frame = scaled(image) { return frame }
            guard data.starts(with:Array("%PDF".utf8)) else { return nil }
            return firstPage(PDFDocument(data:data))
        }
    }
    /// ImageIO не читает PDF, поэтому для документа берём его первую страницу.
    nonisolated private static func firstPage(_ document:PDFDocument?) -> CGImage? {
        guard let page = document?.page(at:0) else { return nil }
        return page.thumbnail(of:NSSize(width:64,height:64),for:.cropBox).cgImage(forProposedRect:nil,context:nil,hints:nil)
    }
    nonisolated private static func scaled(_ image:CGImageSource) -> CGImage? {
        let options: [CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                                      kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:64]
        return CGImageSourceCreateThumbnailAtIndex(image,0,options as CFDictionary)
    }
    var body: some View {
        Group {
            if let thumbnail { Image(decorative:thumbnail,scale:2).resizable().scaledToFit() }
            else { Image(systemName:"doc") }
        }.frame(width:26,height:25).accessibilityHidden(true)
            .task(id:id) {
                let image = await Task.detached(priority:.utility) { Self.preview(source) }.value
                if !Task.isCancelled { thumbnail = image }
            }
    }
}
