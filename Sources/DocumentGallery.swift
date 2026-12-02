import SwiftUI
import AppKit
import QuickLookThumbnailing

extension Workspace {
    /// Вложения карточки для галереи и окна просмотра: имя, копия файла и её размер.
    func viewerItems(_ documents: [CardDocument]?,for card: Card) -> [DocumentViewerItem] {
        (documents ?? []).map { document in
            DocumentViewerItem(id:document.id,name:document.name,url:document.url(in:documentDirectory(document,for:card)),size:document.size)
        }
    }
}

/// Уменьшенный вид документа: первая страница PDF, кадр изображения или системная иконка типа файла.
struct DocumentThumbnail: View {
    let item: DocumentViewerItem
    var width: CGFloat = 138
    var height: CGFloat = 98
    @Environment(\.displayScale) private var displayScale
    @ViewState private var image: NSImage?
    @ViewState private var loaded = false

    nonisolated private static func thumbnail(_ file: URL,size: CGSize,scale: CGFloat) async -> NSImage? {
        let request = QLThumbnailGenerator.Request(fileAt:file,size:size,scale:scale,representationTypes:.all)
        if let found = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for:request) { return found.nsImage }
        return DocumentViewerItem.image(file,maxPixels:Int(max(size.width,size.height)*scale))
    }
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius:8).fill(Color.panel)
            if let image { Image(nsImage:image).resizable().scaledToFit().padding(5) }
            else if loaded {
                Image(systemName:item.exists ? "doc" : "exclamationmark.triangle")
                    .font(.system(size:24)).foregroundStyle(item.exists ? Color.muted : .orange)
            } else { ProgressView().controlSize(.small) }
        }
        .frame(width:width,height:height)
        .overlay(RoundedRectangle(cornerRadius:8).stroke(Color.hairline))
        .accessibilityHidden(true)
        .task(id:item.id) {
            guard item.exists else { loaded = true; return }
            let found = await Self.thumbnail(item.url,size:CGSize(width:width,height:height),scale:max(1,displayScale))
            guard !Task.isCancelled else { return }
            image = found
            loaded = true
        }
    }
}

/// Плитка вложения. Нажатие открывает документ в окне просмотра с переходом по остальным файлам карточки.
struct DocumentTile: View {
    let item: DocumentViewerItem
    let all: [DocumentViewerItem]
    @ViewState private var hovering = false

    var body: some View {
        Button { DocumentViewerWindow.open(all,startAt:item.id,from:NSApp.keyWindow) } label: {
            VStack(spacing:5) {
                DocumentThumbnail(item:item)
                Text(item.name).font(.caption).lineLimit(2).multilineTextAlignment(.center)
                    .foregroundStyle(Color.ink).frame(maxWidth:.infinity)
                Text(item.exists ? item.sizeLabel : L("Файл не найден")).font(.system(size:10))
                    .foregroundStyle(item.exists ? Color.muted : .orange)
            }.padding(6).background((hovering ? Color.sage : Color.clear),in:RoundedRectangle(cornerRadius:10))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(L("Открыть «") + item.name + L("» в просмотре"))
        .accessibilityLabel(L("Открыть ") + item.name)
        .contextMenu {
            Button(L("Открыть в просмотре")) { DocumentViewerWindow.open(all,startAt:item.id,from:NSApp.keyWindow) }
            Button(L("Показать в Finder")) { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button(L("Открыть в программе")) { NSWorkspace.shared.open(item.url) }
            Button(L("Скопировать путь")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.url.path,forType:.string)
            }
        }
    }
}

/// Сетка вложений карточки с подписями и размерами.
struct DocumentGallery: View {
    let items: [DocumentViewerItem]
    var body: some View {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:150,maximum:184),spacing:8,alignment:.top)],alignment:.leading,spacing:8) {
            ForEach(items) { item in DocumentTile(item:item,all:items) }
        }
    }
}

/// Полоса прикреплённых к черновику файлов: открывает просмотр и позволяет убрать лишний файл.
struct DocumentChips: View {
    let items: [DocumentViewerItem]
    var remove: (DocumentViewerItem)->Void
    var body: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(items) { item in
                    HStack(spacing:5) {
                        Button { DocumentViewerWindow.open(items,startAt:item.id,from:NSApp.keyWindow) } label: {
                            HStack(spacing:5) {
                                AttachmentIcon(source:.file(item.url),id:item.id)
                                Text(item.name).lineLimit(1).foregroundStyle(Color.ink)
                            }
                        }.buttonStyle(.plain).help(L("Открыть «") + item.name + L("» в просмотре"))
                            .accessibilityLabel(L("Открыть ") + item.name)
                        Button { remove(item) } label:{ Image(systemName:"xmark.circle") }
                            .buttonStyle(.plain).accessibilityLabel(L("Убрать ") + item.name)
                    }.font(.caption).padding(5).background(Color.panel,in:RoundedRectangle(cornerRadius:6))
                }
            }
        }.fixedSize(horizontal:false,vertical:true)
    }
}
