import AppKit
import SwiftUI

struct TranscriptBubble: Equatable {
    enum Speaker { case user, agent, wms }
    let speaker: Speaker
    var image: NSImage?
    var initials: String

    private var ink: Color {
        switch speaker {
        case .user: return .pine
        case .agent: return .agentInk
        case .wms: return .muted
        }
    }
    private var fill: Color {
        switch speaker {
        case .user: return .userBubble
        case .agent: return .agentBubble
        case .wms: return .sidebar
        }
    }
    static let inset: CGFloat = 14
    private static let avatarSide: CGFloat = 29
    private static let avatarGutter: CGFloat = 48

    func textMargins(at width: CGFloat,preferredWidth: CGFloat) -> (leading: CGFloat,trailing: CGFloat) {
        let gutter = Self.avatarGutter + (speaker == .agent ? 0 : Self.inset)
        if speaker == .user {
            let lineWidth = min(max(1,width-gutter-30),width*0.78,min(580,max(100,preferredWidth)))
            return (width-lineWidth-gutter,gutter)
        }
        let lineWidth = min(max(1,width-gutter-18),speaker == .agent ? 995 : 780)
        return (gutter,width-lineWidth-gutter)
    }

    func draw(y: CGFloat, height: CGFloat, textBounds: CGRect) {
        if speaker != .agent {
            let box = CGRect(x:textBounds.minX-Self.inset,y:y,width:textBounds.width+2*Self.inset,height:height)
            let outline = NSBezierPath(roundedRect:box,xRadius:speaker == .user ? 15 : 10,yRadius:speaker == .user ? 15 : 10)
            NSColor(fill).setFill()
            outline.fill()
        }

        let size = Self.avatarSide
        let x = speaker == .user ? textBounds.maxX+Self.inset+8 : textBounds.minX-size-(speaker == .wms ? Self.inset+8 : 10)
        let avatar = CGRect(x:x,y:y+(speaker == .agent ? 7 : 2),width:size,height:size)
        let circle = NSBezierPath(ovalIn:avatar)
        NSColor(fill).setFill()
        circle.fill()
        if let image, image.size.width > 0, image.size.height > 0 {
            NSGraphicsContext.saveGraphicsState()
            circle.addClip()
            let ratio = size / min(image.size.width,image.size.height)
            let scaled = CGSize(width:image.size.width*ratio,height:image.size.height*ratio)
            let frame = CGRect(x:avatar.midX-scaled.width/2,y:avatar.midY-scaled.height/2,width:scaled.width,height:scaled.height)
            image.draw(in:frame,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
            NSGraphicsContext.restoreGraphicsState()
        } else {
            let label = NSAttributedString(string:initials,attributes:[
                .font:NSFont.systemFont(ofSize:initials.count == 1 ? 13 : 10,weight:.semibold),
                .foregroundColor:NSColor(ink)
            ])
            label.draw(at:CGPoint(x:avatar.midX-label.size().width/2,y:avatar.midY-label.size().height/2))
        }
        NSColor(ink).withAlphaComponent(0.42).setStroke()
        circle.lineWidth = 1
        circle.stroke()
    }
}

// A question from an agent gets a light yellow panel with a border of its own.
struct TranscriptCallout: Equatable {
    let characters: NSRange
    let leading: CGFloat
    let trailing: CGFloat
    static let inset: CGFloat = 11

    func draw(y: CGFloat,height: CGFloat,textBounds: CGRect) {
        let box = CGRect(x:textBounds.minX-Self.inset,y:y,width:textBounds.width+2*Self.inset,height:height).insetBy(dx:0.75,dy:0.75)
        let outline = NSBezierPath(roundedRect:box,xRadius:11,yRadius:11)
        NSColor(Color.question).setFill()
        outline.fill()
        NSColor(Color.questionEdge).setStroke()
        outline.lineWidth = 1.5
        outline.stroke()
    }
}

final class TranscriptTextView: NSTextView {
    struct Decoration {
        let characters: NSRange
        let copyText: String
        let bubble: TranscriptBubble
        let leading: CGFloat
        let trailing: CGFloat
    }
    var decorations: [Decoration] = [] { didSet { hideCopy() } }
    var callouts: [TranscriptCallout] = []
    var hovered: Int?
    lazy var copyButton: NSButton = {
        let button = NSButton(image:NSImage(systemSymbolName:"doc.on.doc",accessibilityDescription:nil)!,target:self,action:#selector(copyHoveredMessage))
        button.isBordered = false
        button.contentTintColor = NSColor.secondaryLabelColor
        button.toolTip = L("Скопировать в буфер обмена")
        button.setAccessibilityLabel(L("Скопировать в буфер обмена"))
        button.setAccessibilityIdentifier("copy-message")
        return button
    }()
    private var hoverArea: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let tracking = NSTrackingArea(rect:.zero,options:[.mouseMoved,.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],owner:self,userInfo:nil)
        addTrackingArea(tracking)
        hoverArea = tracking
    }
    override func mouseMoved(with event:NSEvent) { super.mouseMoved(with:event); trackMessage(at:convert(event.locationInWindow,from:nil)) }
    override func mouseEntered(with event:NSEvent) { super.mouseEntered(with:event); trackMessage(at:convert(event.locationInWindow,from:nil)) }
    override func mouseExited(with event:NSEvent) {
        super.mouseExited(with:event)
        if event.trackingArea === hoverArea { hideCopy() }
    }

    func lineSpan(of characters: NSRange) -> (minY: CGFloat,maxY: CGFloat)? {
        guard let manager = layoutManager else { return nil }
        let glyphs = manager.glyphRange(forCharacterRange:characters,actualCharacterRange:nil)
        guard glyphs.length > 0 else { return nil }
        let first = manager.lineFragmentUsedRect(forGlyphAt:glyphs.location,effectiveRange:nil)
        let last = manager.lineFragmentUsedRect(forGlyphAt:NSMaxRange(glyphs)-1,effectiveRange:nil)
        return (first.minY,last.maxY)
    }

    override func draw(_ dirtyRect: NSRect) {
        if let manager = layoutManager, let container = textContainer, !(decorations.isEmpty && callouts.isEmpty) {
            let origin = textContainerOrigin
            let visible = dirtyRect.offsetBy(dx:-origin.x,dy:-origin.y).insetBy(dx:0,dy:-20)
            let visibleGlyphs = manager.glyphRange(forBoundingRect:visible,in:container)
            let visibleText = manager.characterRange(forGlyphRange:visibleGlyphs,actualGlyphRange:nil)
            func bounds(leading: CGFloat,trailing: CGFloat) -> CGRect {
                CGRect(x:origin.x+leading,y:0,width:container.size.width-leading-trailing,height:0)
            }
            for item in decorations where NSIntersectionRange(item.characters,visibleText).length > 0 {
                guard let span = lineSpan(of:item.characters) else { continue }
                item.bubble.draw(y:origin.y+span.minY-8,height:max(34,span.maxY-span.minY+17),
                                 textBounds:bounds(leading:item.leading,trailing:item.trailing))
            }
            for item in callouts where NSIntersectionRange(item.characters,visibleText).length > 0 {
                guard let span = lineSpan(of:item.characters) else { continue }
                item.draw(y:origin.y+span.minY-9,height:max(30,span.maxY-span.minY+18),
                          textBounds:bounds(leading:item.leading,trailing:item.trailing))
            }
        }
        super.draw(dirtyRect)
    }
}
