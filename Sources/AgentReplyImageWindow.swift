import AppKit

@MainActor
final class AgentReplyImageWindow: NSWindowController, NSWindowDelegate {
    private static var displayed: AgentReplyImageWindow?

    static func open(_ preview: AgentReplyImages.Preview, from parent: NSWindow?) {
        guard let image = preview.fullSizeImage() else {
            let alert = NSAlert()
            alert.messageText = L("Не удалось открыть изображение")
            alert.informativeText = preview.file.lastPathComponent
            if let parent { alert.beginSheetModal(for:parent) }
            else { alert.runModal() }
            return
        }

        let screen = parent?.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x:0,y:0,width:1000,height:700)
        let backingScale = screen?.backingScaleFactor ?? 1
        let size = NSSize(width:min(max(280,image.size.width/backingScale),visible.width * 0.9),
                          height:min(max(160,image.size.height/backingScale),visible.height * 0.85))
        let scroller = NSScrollView(frame:NSRect(origin:.zero,size:size))
        scroller.hasHorizontalScroller = true
        scroller.hasVerticalScroller = true
        scroller.autohidesScrollers = true
        let imageView = NSImageView(frame:NSRect(origin:.zero,size:image.size))
        imageView.image = image
        imageView.imageScaling = .scaleNone
        imageView.setAccessibilityLabel(preview.file.lastPathComponent)
        scroller.documentView = imageView

        let frame = NSRect(x:visible.midX-size.width/2,y:visible.midY-size.height/2,width:size.width,height:size.height)
        let window = NSWindow(contentRect:frame,styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false,screen:screen)
        window.setFrameOrigin(frame.origin)
        window.isReleasedWhenClosed = false
        window.title = "\(preview.file.lastPathComponent) · 100 %"
        window.contentView = scroller

        displayed?.close()
        let controller = AgentReplyImageWindow(window:window)
        displayed = controller
        window.delegate = controller
        controller.showWindow(nil)
        scroller.magnification = 1/window.backingScaleFactor
        scroller.layoutSubtreeIfNeeded()
        let top = imageView.isFlipped ? 0 : max(0,image.size.height-scroller.contentView.bounds.height)
        scroller.contentView.scroll(to:NSPoint(x:0,y:top))
        scroller.reflectScrolledClipView(scroller.contentView)
    }

    func windowDidChangeBackingProperties(_ notification: Notification) {
        guard let window, let scroller = window.contentView as? NSScrollView else { return }
        scroller.magnification = 1/window.backingScaleFactor
    }

    func windowWillClose(_ notification: Notification) {
        if Self.displayed === self { Self.displayed = nil }
    }
}
