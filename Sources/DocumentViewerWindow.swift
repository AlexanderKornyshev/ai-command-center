import AppKit
import ImageIO
import PDFKit
import QuickLookUI

struct DocumentViewerItem: Identifiable, Equatable {
    enum Kind: Equatable { case image, pdf, other }
    let id: UUID
    let name: String
    let url: URL
    let size: Int64

    init(id: UUID = UUID(),name: String,url: URL,size: Int64 = 0) {
        self.id = id; self.name = name; self.url = url; self.size = size
    }
    private static let imageTypes: Set<String> = ["png","jpg","jpeg","gif","webp","heic","heif","tiff","tif","bmp","avif"]
    var kind: Kind {
        let suffix = (name as NSString).pathExtension.lowercased()
        if suffix == "pdf" { return .pdf }
        return Self.imageTypes.contains(suffix) ? .image : .other
    }
    var exists: Bool { (try? url.resourceValues(forKeys:[.isRegularFileKey]))?.isRegularFile == true }
    var sizeLabel: String { Self.sizeLabel(size) }

    static func sizeLabel(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB,.useMB,.useGB]
        return formatter.string(fromByteCount:bytes)
    }
    nonisolated static func image(_ file: URL,maxPixels: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceCreateThumbnailWithTransform:true,
                kCGImageSourceThumbnailMaxPixelSize:maxPixels] as CFDictionary) else { return nil }
        return NSImage(cgImage:image,size:NSSize(width:image.width,height:image.height))
    }
}

/// Порядок вложений и выбранный документ. Отделено от окна, чтобы переходы проверялись тестом.
@MainActor
final class DocumentViewerModel {
    private(set) var items: [DocumentViewerItem]
    private(set) var index: Int

    init(items: [DocumentViewerItem],startAt: UUID?) {
        self.items = items
        index = items.firstIndex { $0.id == startAt } ?? 0
    }
    var current: DocumentViewerItem? { items.indices.contains(index) ? items[index] : nil }
    var canStepBack: Bool { index > 0 }
    var canStepForward: Bool { index+1 < items.count }
    func step(_ delta: Int) -> Bool {
        let target = index+delta
        guard target != index, items.indices.contains(target) else { return false }
        index = target
        return true
    }
    func replace(items newItems: [DocumentViewerItem],startAt: UUID?) {
        let keep = startAt ?? current?.id
        items = newItems
        index = newItems.firstIndex { $0.id == keep } ?? 0
    }
    var position: String { items.count > 1 ? String(index+1)+L(" из ")+String(items.count) : "" }
    var title: String {
        guard let current else { return L("Документы") }
        return position.isEmpty ? current.name : current.name+" · "+position
    }
}

private final class ViewerWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { close() }
}

/// Отдельное окно просмотра: изображение, PDF или быстрый просмотр остальных файлов с переходом по вложениям карточки.
@MainActor
final class DocumentViewerWindow: NSWindowController,NSWindowDelegate {
    private(set) static var shown: DocumentViewerWindow?
    private(set) var model: DocumentViewerModel
    private let back = NSButton()
    private let forward = NSButton()
    private let caption = NSTextField(labelWithString:"")
    private let counter = NSTextField(labelWithString:"")
    private let scale = NSButton()
    private let body = NSView()
    private var preview: QLPreviewView?
    private var actualSize = false

    static func open(_ items: [DocumentViewerItem],startAt: UUID? = nil,from parent: NSWindow? = nil) {
        guard !items.isEmpty else { return }
        if let shown, let window = shown.window {
            shown.model.replace(items:items,startAt:startAt)
            shown.actualSize = false
            shown.refresh()
            window.makeKeyAndOrderFront(nil)
            return
        }
        let controller = DocumentViewerWindow(items:items,startAt:startAt,parent:parent)
        shown = controller
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    private init(items: [DocumentViewerItem],startAt: UUID?,parent: NSWindow?) {
        model = DocumentViewerModel(items:items,startAt:startAt)
        let screen = parent?.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x:0,y:0,width:1200,height:800)
        let size = NSSize(width:min(1100,visible.width*0.82),height:min(840,visible.height*0.86))
        let frame = NSRect(x:visible.midX-size.width/2,y:visible.midY-size.height/2,width:size.width,height:size.height)
        let window = ViewerWindow(contentRect:frame,styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false,screen:screen)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width:440,height:320)
        super.init(window:window)
        window.setFrameOrigin(frame.origin)
        window.delegate = self
        window.contentView = buildLayout()
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("Окно просмотра создаётся в коде") }

    private func icon(_ button: NSButton,symbol: String,label: String,key: Int,action: Selector) {
        button.image = NSImage(systemSymbolName:symbol,accessibilityDescription:label)
        button.bezelStyle = .texturedRounded
        button.setAccessibilityLabel(label)
        button.toolTip = label + L(" (⌥ со стрелкой)")
        button.keyEquivalent = String(UnicodeScalar(UInt32(key))!)
        button.keyEquivalentModifierMask = [.option]
        button.target = self
        button.action = action
    }
    private func text(_ button: NSButton,title: String,action: Selector) {
        button.title = title
        button.bezelStyle = .texturedRounded
        button.target = self
        button.action = action
    }
    private func buildLayout() -> NSView {
        icon(back,symbol:"chevron.left",label:L("Предыдущий документ"),key:NSLeftArrowFunctionKey,action:#selector(stepBack))
        icon(forward,symbol:"chevron.right",label:L("Следующий документ"),key:NSRightArrowFunctionKey,action:#selector(stepForward))
        text(scale,title:L("Фактический размер"),action:#selector(toggleScale))
        let finder = NSButton(), external = NSButton()
        text(finder,title:L("Показать в Finder"),action:#selector(revealInFinder))
        text(external,title:L("Открыть в программе"),action:#selector(openExternally))
        caption.font = .systemFont(ofSize:13,weight:.semibold)
        caption.lineBreakMode = .byTruncatingMiddle
        caption.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        counter.font = .systemFont(ofSize:12)
        counter.textColor = .secondaryLabelColor
        let bar = NSStackView()
        bar.orientation = .horizontal
        bar.alignment = .centerY
        bar.spacing = 8
        bar.edgeInsets = NSEdgeInsets(top:8,left:12,bottom:8,right:12)
        for view in [back,forward,caption,counter] { bar.addView(view,in:.leading) }
        for view in [scale,finder,external] { bar.addView(view,in:.trailing) }
        let line = NSBox()
        line.boxType = .separator
        let root = NSView()
        for view in [bar,line,body] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo:root.leadingAnchor), bar.trailingAnchor.constraint(equalTo:root.trailingAnchor),
            bar.topAnchor.constraint(equalTo:root.topAnchor),
            line.leadingAnchor.constraint(equalTo:root.leadingAnchor), line.trailingAnchor.constraint(equalTo:root.trailingAnchor),
            line.topAnchor.constraint(equalTo:bar.bottomAnchor),
            body.leadingAnchor.constraint(equalTo:root.leadingAnchor), body.trailingAnchor.constraint(equalTo:root.trailingAnchor),
            body.topAnchor.constraint(equalTo:line.bottomAnchor), body.bottomAnchor.constraint(equalTo:root.bottomAnchor)])
        return root
    }

    @objc private func stepBack() { if model.step(-1) { actualSize = false; refresh() } }
    @objc private func stepForward() { if model.step(1) { actualSize = false; refresh() } }
    @objc private func toggleScale() { actualSize.toggle(); refresh() }
    @objc private func revealInFinder() {
        guard let item = model.current else { return }
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }
    @objc private func openExternally() {
        guard let item = model.current else { return }
        NSWorkspace.shared.open(item.url)
    }

    /// Обновляет заголовок, переходы и содержимое под выбранный документ.
    func refresh() {
        guard let item = model.current else { window?.close(); return }
        window?.title = model.title
        caption.stringValue = item.name
        counter.stringValue = model.position
        counter.isHidden = model.position.isEmpty
        back.isHidden = model.items.count < 2
        forward.isHidden = model.items.count < 2
        back.isEnabled = model.canStepBack
        forward.isEnabled = model.canStepForward
        scale.isHidden = item.kind != .image || !item.exists
        scale.title = actualSize ? L("По размеру окна") : L("Фактический размер")
        show(item)
    }
    private func show(_ item: DocumentViewerItem) {
        preview?.close()
        preview = nil
        for view in body.subviews { view.removeFromSuperview() }
        var content: NSView?
        if item.exists {
            switch item.kind {
            case .image: content = imageBody(item)
            case .pdf: content = Self.pdfBody(item)
            case .other: content = nil
            }
            if content == nil {
                let quickLook: QLPreviewView? = QLPreviewView(frame:body.bounds,style:.normal)
                quickLook?.shouldCloseWithWindow = false
                quickLook?.previewItem = item.url as NSURL
                preview = quickLook
                content = quickLook
            }
        }
        let view = content ?? Self.notice(item.exists ? L("Не удалось показать «%@».",item.name) : L("Файл «%@» не найден.",item.name),
                                           detail:item.exists ? L("Открой его в программе кнопкой справа сверху.") : item.url.path)
        view.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo:body.leadingAnchor), view.trailingAnchor.constraint(equalTo:body.trailingAnchor),
            view.topAnchor.constraint(equalTo:body.topAnchor), view.bottomAnchor.constraint(equalTo:body.bottomAnchor)])
        if actualSize, let scroller = view as? NSScrollView, let window {
            scroller.layoutSubtreeIfNeeded()
            scroller.magnification = 1/window.backingScaleFactor
        }
    }
    private func imageBody(_ item: DocumentViewerItem) -> NSView? {
        guard let image = DocumentViewerItem.image(item.url,maxPixels:6000) else { return nil }
        let view = NSImageView()
        view.image = image
        view.setAccessibilityLabel(item.name)
        guard actualSize else {
            view.imageScaling = .scaleProportionallyDown
            view.imageAlignment = .alignCenter
            return view
        }
        view.imageScaling = .scaleAxesIndependently
        view.frame = NSRect(origin:.zero,size:image.size)
        let scroller = NSScrollView(frame:body.bounds)
        scroller.hasHorizontalScroller = true
        scroller.hasVerticalScroller = true
        scroller.autohidesScrollers = true
        scroller.allowsMagnification = true
        scroller.minMagnification = 0.1
        scroller.maxMagnification = 8
        scroller.documentView = view
        return scroller
    }
    private static func pdfBody(_ item: DocumentViewerItem) -> NSView? {
        guard let document = PDFDocument(url:item.url) else { return nil }
        let view = PDFView()
        view.document = document
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.setAccessibilityLabel(item.name)
        return view
    }
    private static func notice(_ message: String,detail: String) -> NSView {
        let title = NSTextField(labelWithString:message)
        title.font = .systemFont(ofSize:14,weight:.semibold)
        title.alignment = .center
        let hint = NSTextField(labelWithString:detail)
        hint.font = .systemFont(ofSize:12)
        hint.textColor = .secondaryLabelColor
        hint.alignment = .center
        hint.lineBreakMode = .byTruncatingMiddle
        let stack = NSStackView(views:[title,hint])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 6
        let holder = NSView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo:holder.centerXAnchor), stack.centerYAnchor.constraint(equalTo:holder.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo:holder.widthAnchor,multiplier:0.9)])
        return holder
    }

    func windowDidChangeBackingProperties(_ notification: Notification) {
        guard actualSize, let window, let scroller = body.subviews.first as? NSScrollView else { return }
        scroller.magnification = 1/window.backingScaleFactor
    }
    func windowWillClose(_ notification: Notification) {
        preview?.close()
        preview = nil
        if Self.shown === self { Self.shown = nil }
    }
}
