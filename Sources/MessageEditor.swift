import AppKit
import SwiftUI

struct MessageEditor: NSViewRepresentable {
    @Binding var text: String
    var send: (() -> Void)? = nil
    var attach: (([AttachmentInput])->Void)? = nil
    var taskForm = false
    var handle: Handle? = nil
    var lines = 3...12
    var label: String? = nil
    @Environment(\.isEnabled) var enabled

    final class Handle {
        weak var input: Input?

        // Готовая фраза попадает туда, где стоит курсор; у поля без фокуса это конец текста.
        @discardableResult func insert(_ phrase: String) -> Bool {
            guard let input, input.isEditable, let window = input.window else { return false }
            let target = input.caretKnown ? input.selectedRange()
                : NSRange(location:input.string.utf16.count,length:0)
            window.makeFirstResponder(input)
            if input.selectedRange() != target { input.setSelectedRange(target) }
            input.insertText(QuickReplies.insertion(phrase,into:input.string,at:target),replacementRange:target)
            input.scrollRangeToVisible(input.selectedRange())
            return true
        }
    }

    final class Input: NSTextView {
        var send: (() -> Void)?
        // Поле помнит курсор и после потери фокуса: нажатие на кнопку готовой фразы его не сбивает.
        private(set) var caretKnown = false
        override func becomeFirstResponder() -> Bool {
            caretKnown = true
            return super.becomeFirstResponder()
        }

        var attach: (([AttachmentInput])->Void)?
        var formPaste = false
        override var acceptableDragTypes: [NSPasteboard.PasteboardType] { super.acceptableDragTypes + AttachmentInput.dragTypes }
        private var pasteMonitor: Any?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let pasteMonitor { NSEvent.removeMonitor(pasteMonitor); self.pasteMonitor = nil }
            guard window != nil else { return }
            pasteMonitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
                guard let self, self.formPaste, self.isEditable, let window = self.window,
                      window.isKeyWindow, window.attachedSheet == nil, event.window === window,
                      event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock,.numericPad,.function]) == [.command],
                      event.charactersIgnoringModifiers?.lowercased() == "v",
                      self.receiveAttachments(from:.general) else { return event }
                return nil
            }
        }
        func receiveAttachments(from board:NSPasteboard) -> Bool {
            guard isEditable, let attach else { return false }
            let values = AttachmentInput.read(board)
            guard !values.isEmpty else { return false }
            attach(values)
            return true
        }
        override func readSelection(from pboard:NSPasteboard) -> Bool {
            receiveAttachments(from:pboard) || super.readSelection(from:pboard)
        }
        override func paste(_ sender: Any?) {
            if !receiveAttachments(from:.general) { super.paste(sender) }
        }
        override func validateUserInterfaceItem(_ item:NSValidatedUserInterfaceItem) -> Bool {
            if item.action == #selector(paste(_:)), isEditable, attach != nil, NSPasteboard.general.availableType(from:AttachmentInput.dragTypes) != nil { return true }
            return super.validateUserInterfaceItem(item)
        }
        private func hasFiles(_ sender:NSDraggingInfo) -> Bool {
            isEditable && attach != nil && sender.draggingPasteboard.availableType(from:AttachmentInput.dragTypes) != nil
        }
        override func draggingEntered(_ sender:NSDraggingInfo) -> NSDragOperation { hasFiles(sender) ? .copy : super.draggingEntered(sender) }
        override func draggingUpdated(_ sender:NSDraggingInfo) -> NSDragOperation { hasFiles(sender) ? .copy : super.draggingUpdated(sender) }
        override func prepareForDragOperation(_ sender:NSDraggingInfo) -> Bool { hasFiles(sender) || super.prepareForDragOperation(sender) }
        override func performDragOperation(_ sender:NSDraggingInfo) -> Bool {
            receiveAttachments(from:sender.draggingPasteboard) || super.performDragOperation(sender)
        }
        func dictationReceiver(phrases: DictationPhrases = DictationPhrases()) -> ((String) -> Void)? {
            guard isEditable, let window else { return nil }
            let selection = selectedRange()
            window.makeFirstResponder(self)
            if selectedRange() != selection { setSelectedRange(selection) }
            var insertion = DictationInsertion(text:string,selection:selection,phrases:phrases)
            return { [weak self, weak window] speech in
                guard let self, let window, self.isEditable, self.window === window, !self.hasMarkedText(),
                      let edit = insertion.update(speech,text:self.string,selection:self.selectedRange()) else { return }
                self.insertText(edit.text,replacementRange:edit.range)
            }
        }
        override func keyDown(with event: NSEvent) {
            guard send != nil, (event.keyCode == 36 || event.keyCode == 76), !hasMarkedText() else {
                super.keyDown(with:event)
                return
            }
            let modifiers = event.modifierFlags.intersection([.command,.control,.option,.shift])
            if modifiers == [.shift] {
                insertNewline(nil)
            } else if modifiers.isEmpty || modifiers == [.command] {
                if !event.isARepeat { send?() }
            } else {
                super.keyDown(with:event)
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        func textDidChange(_ notification: Notification) {
            if let input = notification.object as? NSTextView { text.wrappedValue = input.string }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text:$text) }

    func sizeThatFits(_ proposal:ProposedViewSize, nsView scroll:NSScrollView, context:Context) -> CGSize? {
        guard !taskForm, let width = proposal.width, width.isFinite, width > 0,
              let input = scroll.documentView as? Input, let font = input.font,
              let container = input.textContainer, let layout = input.layoutManager else { return nil }
        let line = layout.defaultLineHeight(for:font)
        let inset = input.textContainerInset
        let usable = max(1, width - 2 * (inset.width + container.lineFragmentPadding))
        // A final newline leaves the caret on a new, otherwise empty line.
        let sample = text.last?.isNewline == true ? text + "\u{200B}" : text
        let maxHeight = line * CGFloat(lines.upperBound)
        let bounds = (sample as NSString).boundingRect(with:NSSize(width:usable,height:maxHeight),
                                                       options:[.usesLineFragmentOrigin,.usesFontLeading],
                                                       attributes:[.font:font])
        let height = min(maxHeight, max(line * CGFloat(lines.lowerBound), bounds.height))
        return CGSize(width:width,height:ceil(height + 2 * inset.height))
    }

    func makeNSView(context: Context) -> NSScrollView {
        let input = Input(usingTextLayoutManager:false)
        input.font = .systemFont(ofSize:17)
        input.textColor = NSColor(Color.ink)
        input.insertionPointColor = NSColor(Color.pine)
        input.isRichText = false
        input.isEditable = true
        input.isSelectable = true
        input.allowsUndo = true
        input.drawsBackground = false
        input.isVerticallyResizable = true
        input.isHorizontallyResizable = false
        input.autoresizingMask = [.width]
        input.textContainerInset = NSSize(width:2,height:3)
        input.textContainer?.widthTracksTextView = true
        input.textContainer?.containerSize = NSSize(width:0,height:CGFloat.greatestFiniteMagnitude)
        input.setAccessibilityLabel(label ?? L("Сообщение по задаче"))
        input.setAccessibilityIdentifier("task-message-editor")
        input.delegate = context.coordinator
        if taskForm {
            input.setAccessibilityLabel(L("Постановка задачи"))
            input.setAccessibilityIdentifier("task-description-editor")
        }
        handle?.input = input

        let scroll = NSScrollView()
        if !taskForm { scroll.scrollerStyle = .overlay }
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = input
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let input = scroll.documentView as? Input else { return }
        context.coordinator.text = $text
        input.send = send
        input.attach = attach
        input.isEditable = enabled
        input.formPaste = taskForm
        if input.string != text {
            let selection = input.selectedRange()
            let cursorWasAtEnd = selection.length == 0 && selection.location == input.string.utf16.count
            input.string = text
            let length = text.utf16.count
            let start = cursorWasAtEnd ? length : min(selection.location,length)
            input.setSelectedRange(NSRange(location:start,length:min(selection.length,length-start)))
            if cursorWasAtEnd { input.scrollRangeToVisible(input.selectedRange()) }
        }
    }
}
