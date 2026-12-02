import AppKit

extension TranscriptTextView {
    func messageFrame(_ index:Int) -> CGRect? {
        guard decorations.indices.contains(index), let manager = layoutManager, let container = textContainer else { return nil }
        let item = decorations[index]
        let glyphs = manager.glyphRange(forCharacterRange:item.characters,actualCharacterRange:nil)
        guard glyphs.length > 0 else { return nil }
        let first = manager.lineFragmentUsedRect(forGlyphAt:glyphs.location,effectiveRange:nil)
        let last = manager.lineFragmentUsedRect(forGlyphAt:NSMaxRange(glyphs)-1,effectiveRange:nil)
        let origin = textContainerOrigin
        return CGRect(x:origin.x+item.leading,y:origin.y+first.minY-8,
                      width:max(1,container.size.width-item.leading-item.trailing),
                      height:max(34,last.maxY-first.minY+17))
    }
    func trackMessage(at point: NSPoint) {
        guard let manager = layoutManager, let container = textContainer, !decorations.isEmpty else { hideCopy(); return }
        let origin = textContainerOrigin
        let glyph = manager.glyphIndex(for:CGPoint(x:point.x-origin.x,y:max(0,point.y-origin.y)),in:container)
        guard manager.numberOfGlyphs > 0 else { hideCopy(); return }
        let character = manager.characterIndexForGlyph(at:min(glyph,manager.numberOfGlyphs-1))
        // The action sits in the gap below a message; TextKit may report the neighbouring line there.
        let next = decorations.partitioningIndex { NSMaxRange($0.characters) > character }
        for index in max(0,next-1)..<min(decorations.count,next+2) {
            let item = decorations[index]
            guard let frame = messageFrame(index) else { continue }
            let region = CGRect(x:frame.minX-50,y:frame.minY,width:frame.width+100,height:frame.height+24)
            guard region.contains(point) else { continue }
            if hovered != index {
                hovered = index
                copyButton.image = NSImage(systemSymbolName:"doc.on.doc",accessibilityDescription:L("Скопировать в буфер обмена"))
            }
            let x = item.bubble.speaker == .user ? frame.maxX-22 : frame.minX
            copyButton.frame = CGRect(x:x,y:frame.maxY,width:24,height:23)
            if copyButton.superview == nil { addSubview(copyButton) }
            copyButton.isHidden = false
            return
        }
        hideCopy()
    }
    func hideCopy() { hovered = nil; copyButton.isHidden = true }
    @objc func copyHoveredMessage() {
        guard let hovered, copyMessage(at:hovered,to:.general) else { return }
        copyButton.image = NSImage(systemSymbolName:"checkmark",accessibilityDescription:L("Скопировано"))
    }
    func copyMessage(at index:Int, to clipboard:NSPasteboard) -> Bool {
        guard decorations.indices.contains(index) else { return false }
        clipboard.clearContents()
        return clipboard.setString(decorations[index].copyText,forType:.string)
    }
}

private extension Array {
    func partitioningIndex(where predicate: (Element)->Bool) -> Int {
        var left = 0, right = count
        while left < right {
            let middle = (left+right)/2
            if predicate(self[middle]) { right = middle } else { left = middle+1 }
        }
        return left
    }
}
