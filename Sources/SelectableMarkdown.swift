import AppKit
import SwiftUI

struct MarkdownSection: Equatable {
    enum Role: Equatable { case heading, message }
    var title: String
    var details = ""
    var body = ""
    var files: [String] = []
    var role = Role.message
    var color = Color.pine
    var bubble: TranscriptBubble?
    var question = false
    var projectFolder: String?
}

struct ReadableMarkdown: View {
    private let sections: [MarkdownSection]
    @ViewState private var width: CGFloat?

    init(_ source: String,projectFolder: String? = nil) {
        sections = [MarkdownSection(title:"",body:source,projectFolder:projectFolder)]
    }
    init(sections: [MarkdownSection]) { self.sections = sections }

    var body: some View {
        NativeMarkdown(sections:sections,layoutWidth:width)
            .frame(maxWidth:.infinity,alignment:.leading)
            .onGeometryChange(for:CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

private struct NativeMarkdown: NSViewRepresentable {
    let sections: [MarkdownSection]
    let layoutWidth: CGFloat?

    final class Coordinator: NSObject, NSTextViewDelegate {
        var sections: [MarkdownSection]?
        var renderedWidth: CGFloat?
        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            guard let url = link as? URL else { return true }
            if Self.permits(url) { NSWorkspace.shared.open(url) }
            else if url.isFileURL, let file = sections?.lazy.compactMap({ LocalFileReferences(folder:$0.projectFolder)?.file(at:url.path) }).first {
                NSWorkspace.shared.activateFileViewerSelecting([file])
            }
            return true
        }
        func textView(_ textView: NSTextView, clickedOn cell: any NSTextAttachmentCellProtocol, in cellFrame: NSRect, at charIndex: Int) {
            guard let preview = (cell as? AgentReplyImageCell)?.preview else { return }
            AgentReplyImageWindow.open(preview,from:textView.window)
        }
        static func permits(_ url: URL) -> Bool {
            ["https","http","mailto"].contains(url.scheme?.lowercased() ?? "")
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> TranscriptTextView {
        let view = TranscriptTextView(usingTextLayoutManager:false)
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 1
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.heightTracksTextView = false
        view.linkTextAttributes = [.foregroundColor:NSColor(Color.pine),.underlineStyle:NSUnderlineStyle.single.rawValue]
        view.delegate = context.coordinator
        view.setAccessibilityIdentifier("selectable-markdown")
        return view
    }

    func updateNSView(_ view: TranscriptTextView, context: Context) {
        let width = layoutWidth ?? view.textContainer?.size.width ?? 520
        render(in:view,width:width,context:context)
    }

    private func render(in view: TranscriptTextView,width: CGFloat,context: Context) {
        let styled = sections.contains { $0.bubble != nil }
        let layoutWidth = width.isFinite && width >= 160 && width <= 20_000 ? width : 520
        let cache = context.coordinator
        guard cache.sections != sections || cache.renderedWidth != layoutWidth else { return }
        cache.sections = sections
        cache.renderedWidth = layoutWidth
        view.textContainerInset = NSSize(width:0,height:styled ? 11 : 0)
        let (rendered,decorations,callouts) = MarkdownDocument.render(sections,width:layoutWidth)
        view.decorations = decorations
        view.callouts = callouts
        view.needsDisplay = true
        guard let storage = view.textStorage, !storage.isEqual(to:rendered) else { return }
        let previousText = storage.string as NSString
        let selected = view.selectedRanges
        storage.setAttributedString(rendered)
        let newText = rendered.string as NSString
        // Keep text highlighted when new messages arrive below the current selection.
        view.selectedRanges = selected.compactMap { value in
            let range = value.rangeValue
            guard NSMaxRange(range) <= newText.length, NSMaxRange(range) <= previousText.length,
                  previousText.substring(with:range) == newText.substring(with:range) else { return nil }
            return value
        }
        if view.selectedRanges.isEmpty { view.setSelectedRange(NSRange(location:0,length:0)) }
        view.invalidateIntrinsicContentSize()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: TranscriptTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0,
              let container = view.textContainer, let manager = view.layoutManager else { return nil }
        // SwiftUI can ask for several trial widths. Once placed, use the measured width for TextKit.
        let textWidth = layoutWidth ?? width
        let size = NSSize(width:textWidth,height:.greatestFiniteMagnitude)
        if container.size != size { container.size = size }
        render(in:view,width:textWidth,context:context)
        manager.ensureLayout(for:container)
        return CGSize(width:width,height:ceil(manager.usedRect(for:container).height+2*view.textContainerInset.height+(view.decorations.isEmpty ? 0 : 26)))
    }
}

enum MarkdownDocument {
    static func render(_ sections: [MarkdownSection], width: CGFloat = 520) -> (NSAttributedString,[TranscriptTextView.Decoration],[TranscriptCallout]) {
        let text = NSMutableAttributedString()
        var decorations: [TranscriptTextView.Decoration] = []
        var callouts: [TranscriptCallout] = []
        var lastWasBubble = false
        for section in sections {
            let bubble = section.bubble
            let blocks = MarkdownBlock.parse(section.body)
            let localFiles = LocalFileReferences(folder:section.projectFolder)
            let sectionStyle = NSMutableParagraphStyle()
            if let bubble {
                let natural = bubble.speaker == .user ? messageWidth(section,blocks:blocks) : 0
                let margins = bubble.textMargins(at:width,preferredWidth:natural)
                sectionStyle.headIndent = margins.leading
                sectionStyle.firstLineHeadIndent = margins.leading
                sectionStyle.tailIndent = -margins.trailing
            }
            let content = NSMutableAttributedString()
            if !section.title.isEmpty {
                let style = sectionStyle.mutableCopy() as! NSMutableParagraphStyle
                style.paragraphSpacingBefore = text.length == 0 ? 0 : (lastWasBubble ? 52 : (bubble != nil ? 28 : 13))
                style.paragraphSpacing = bubble == nil ? 8 : 7
                let headline = section.role == .heading
                let title = NSMutableAttributedString(string:section.title,attributes:[
                    .font:NSFont.systemFont(ofSize:headline ? 21 : 14,weight:.semibold),
                    .foregroundColor:NSColor(section.color),.paragraphStyle:style
                ])
                if !section.details.isEmpty {
                    title.append(NSAttributedString(string:"  ·  " + section.details,attributes:[
                        .font:NSFont.systemFont(ofSize:12),.foregroundColor:NSColor(Color.muted),.paragraphStyle:style
                    ]))
                }
                append(title,to:content)
            }
            let questionStyle = calloutStyle(sectionStyle)
            var boxes: [NSRange] = []
            if section.question && !blocks.contains(where:\.opensQuestion) {
                breakLine(content)
                let start = content.length
                let opening = calloutStyle(sectionStyle)
                opening.paragraphSpacingBefore = 10
                for (number,block) in blocks.enumerated() {
                    var block = block
                    block.quoted = false
                    append(block,to:content,within:number == 0 ? opening : questionStyle,width:width,localFiles:localFiles)
                }
                if content.length > start { boxes.append(NSRange(location:start,length:content.length-start)) }
            } else {
                var index = 0
                while index < blocks.count {
                    guard blocks[index].opensQuestion else {
                        append(blocks[index],to:content,within:sectionStyle,width:width,localFiles:localFiles)
                        index += 1
                        continue
                    }
                    breakLine(content)
                    let start = content.length
                    if !section.question { append(label(within:questionStyle),to:content) }
                    var next = index
                    while next < blocks.count, blocks[next].quoted, next == index || !blocks[next].opensQuestion {
                        var block = blocks[next]
                        block.quoted = false
                        if next == index { block.dropQuestionToken() }
                        append(block,to:content,within:questionStyle,width:width,localFiles:localFiles)
                        next += 1
                    }
                    if content.length > start { boxes.append(NSRange(location:start,length:content.length-start)) }
                    index = next
                }
            }
            let filenameStyle = sectionStyle.mutableCopy() as! NSMutableParagraphStyle
            filenameStyle.paragraphSpacing = 4
            for file in section.files {
                append(NSAttributedString(string:L("Вложение · ") + file,attributes:[
                    .font:NSFont.systemFont(ofSize:14),.foregroundColor:NSColor(Color.muted),.paragraphStyle:filenameStyle
                ]),to:content)
            }
            if let folder = section.projectFolder {
                for image in AgentReplyImages.previews(in:blocks,folder:folder) {
                    append(image,to:content,within:sectionStyle,width:width)
                }
            }
            guard content.length > 0 else { continue }
            breakLine(text)
            for box in boxes {
                callouts.append(TranscriptCallout(characters:NSRange(location:text.length+box.location,length:box.length),
                                                  leading:questionStyle.headIndent,trailing:-questionStyle.tailIndent))
            }
            if let bubble {
                decorations.append(.init(characters:NSRange(location:text.length,length:content.length),
                                         copyText:([section.body] + section.files).filter { !$0.isEmpty }.joined(separator:"\n\n"),bubble:bubble,
                                         leading:sectionStyle.headIndent,trailing:-sectionStyle.tailIndent))
            }
            text.append(content)
            lastWasBubble = bubble != nil
        }
        return (text,decorations,callouts)
    }

    // Question panels keep their text inside the drawn border.
    private static func calloutStyle(_ section: NSParagraphStyle) -> NSMutableParagraphStyle {
        let style = section.mutableCopy() as! NSMutableParagraphStyle
        style.headIndent += 15
        style.firstLineHeadIndent = style.headIndent
        style.tailIndent -= 15
        return style
    }

    private static func label(within style: NSParagraphStyle) -> NSAttributedString {
        let caption = style.mutableCopy() as! NSMutableParagraphStyle
        caption.paragraphSpacing = 5
        caption.paragraphSpacingBefore = 10
        return NSAttributedString(string:L("Вопрос"),attributes:[
            .font:NSFont.systemFont(ofSize:13,weight:.semibold),.foregroundColor:NSColor(Color.questionEdge),.paragraphStyle:caption
        ])
    }

    private static func messageWidth(_ section: MarkdownSection, blocks: [MarkdownBlock]) -> CGFloat {
        var width = measured(section.title + "  ·  " + section.details,size:13)
        for block in blocks {
            if case .table = block.kind { return 580 }
            if case .code = block.kind { return 580 }
            for line in String(block.text.characters).split(separator:"\n") {
                width = max(width,measured(String(line.prefix(120)),size:17))
                if width >= 580 { return 580 }
            }
        }
        return ceil(width)+12
    }

    private static func measured(_ string: String, size: CGFloat) -> CGFloat {
        (string as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:size)]).width
    }

    private static func append(_ value: NSAttributedString,to text: NSMutableAttributedString) {
        guard value.length > 0 else { return }
        breakLine(text)
        text.append(value)
    }

    // A panel starts on its own line, so the preceding break stays outside its range.
    private static func breakLine(_ text: NSMutableAttributedString) {
        guard text.length > 0, text.mutableString.character(at:text.length-1) != 10 else { return }
        var attrs = text.attributes(at:text.length-1,effectiveRange:nil)
        let attachment = attrs.removeValue(forKey:.attachment)
        let link = attrs.removeValue(forKey:.link)
        if attachment != nil || link != nil {
            attrs.removeValue(forKey:.cursor)
            attrs.removeValue(forKey:.toolTip)
        }
        text.append(NSAttributedString(string:"\n",attributes:attrs))
    }

    private static func append(_ preview: AgentReplyImages.Preview,to text: NSMutableAttributedString,within section: NSParagraphStyle,width: CGFloat) {
        let available = width-section.headIndent+section.tailIndent-4
        let original = preview.image.size
        guard available > 0, original.width > 0, original.height > 0 else { return }
        let scale = min(1,available/original.width,440/original.height)
        let size = NSSize(width:max(1,floor(original.width*scale)),height:max(1,floor(original.height*scale)))

        let attachment = NSTextAttachment()
        attachment.attachmentCell = AgentReplyImageCell(preview:preview,size:size)
        let style = section.mutableCopy() as! NSMutableParagraphStyle
        style.paragraphSpacingBefore = 8
        style.paragraphSpacing = 12
        append(NSAttributedString(attachment:attachment,attributes:[
            .paragraphStyle:style,.cursor:NSCursor.pointingHand,.toolTip:L("Открыть изображение в полном размере")
        ]),to:text)
    }

    private static func append(_ block: MarkdownBlock,to text: NSMutableAttributedString,within section: NSParagraphStyle,width: CGFloat,localFiles: LocalFileReferences?) {
        let style = section.mutableCopy() as! NSMutableParagraphStyle
        style.lineSpacing = 5
        style.paragraphSpacing = 12
        style.headIndent += CGFloat(max(0,block.depth-1)) * 18
        if block.quoted { style.headIndent += 16 }
        style.firstLineHeadIndent = style.headIndent

        switch block.kind {
        case .paragraph, .heading:
            let headingSize: CGFloat?
            if case .heading(let level) = block.kind { headingSize = level == 1 ? 23 : (level == 2 ? 20 : 18) }
            else { headingSize = nil }
            let rendered = inline(block.text,style:style,size:headingSize ?? 17,bold:headingSize != nil,muted:block.quoted,localFiles:localFiles)
            let prefix = ([block.quoted ? "│" : "",block.marker].filter { !$0.isEmpty }).joined(separator:" ")
            if !prefix.isEmpty {
                rendered.insert(NSAttributedString(string:prefix + "  ",attributes:[
                    .font:NSFont.systemFont(ofSize:17),.foregroundColor:NSColor(block.quoted ? Color.pine : Color.muted),.paragraphStyle:style
                ]),at:0)
            }
            append(rendered,to:text)
        case .code:
            style.paragraphSpacing = 10
            style.firstLineHeadIndent += 8
            style.headIndent += 8
            let source = String(block.text.characters)
            let code = source.hasSuffix("\n") ? String(source.dropLast()) : source
            append(NSAttributedString(string:code,attributes:[
                .font:NSFont.monospacedSystemFont(ofSize:15,weight:.regular),.foregroundColor:NSColor(Color.ink),
                .backgroundColor:NSColor(Color.code),.paragraphStyle:style
            ]),to:text)
        case .rule:
            append(NSAttributedString(string:"────────────────",attributes:[
                .font:NSFont.systemFont(ofSize:13),.foregroundColor:NSColor(Color.muted),.paragraphStyle:style
            ]),to:text)
        case .table:
            appendTable(block.rows,to:text,style:style,width:width,localFiles:localFiles)
        }
    }

    private static func appendTable(_ rows: [[AttributedString]], to text: NSMutableAttributedString,
                                    style: NSParagraphStyle, width: CGFloat, localFiles: LocalFileReferences?) {
        guard let header = rows.first, !header.isEmpty else { return }
        let count = rows.map(\.count).max() ?? header.count
        let usable = width-style.headIndent+style.tailIndent-4
        if usable / CGFloat(count) < 72 {
            let body = rows.count > 1 ? rows.dropFirst() : rows[...]
            for row in body {
                for (index,cell) in row.enumerated() {
                    let line = NSMutableAttributedString()
                    if rows.count > 1, header.indices.contains(index) {
                        line.append(inline(header[index] + AttributedString(" · "),style:style,size:16,bold:true,muted:false,localFiles:localFiles))
                    }
                    line.append(inline(cell,style:style,size:16,bold:false,muted:false,localFiles:localFiles))
                    append(line,to:text)
                }
            }
            return
        }

        let table = NSTextTable()
        // NSTextTableFixedLayoutAlgorithm has different Swift names across macOS SDKs.
        if let fixed = NSTextTable.LayoutAlgorithm(rawValue:1) { table.layoutAlgorithm = fixed }
        table.numberOfColumns = count
        table.setContentWidth(usable,type:.absoluteValueType)
        table.setWidth(style.headIndent,type:.absoluteValueType,for:.margin,edge:.minX)
        table.setWidth(9,type:.absoluteValueType,for:.margin,edge:.maxY)
        let minimum = min(112,usable / CGFloat(count) * 0.55)
        let weights = (0..<count).map { index in
            let widest = rows.compactMap { row in row.indices.contains(index) ? measured(String(row[index].characters.prefix(96)),size:16) : nil }.max() ?? 0
            return max(1,widest)
        }
        let weightSum = max(1,weights.reduce(0,+))
        let remainder = usable - minimum * CGFloat(count)
        let padding: CGFloat = 8
        for (row,cells) in rows.enumerated() {
            for (column,cell) in cells.enumerated() {
                let field = NSTextTableBlock(table:table,startingRow:row,rowSpan:1,startingColumn:column,columnSpan:1)
                field.setContentWidth(minimum + remainder * weights[column] / weightSum - 2*padding,type:.absoluteValueType)
                field.setWidth(padding,type:.absoluteValueType,for:.padding)
                field.backgroundColor = NSColor(row == 0 ? Color.panel : Color.sidebar)
                let cellStyle = NSMutableParagraphStyle()
                cellStyle.textBlocks = [field]
                cellStyle.lineSpacing = 4
                let rendered = inline(cell,style:cellStyle,size:16,bold:row == 0,muted:false,localFiles:localFiles)
                rendered.append(NSAttributedString(string:"\n",attributes:[.paragraphStyle:cellStyle]))
                append(rendered,to:text)
            }
        }
    }

    private static func inline(_ source: AttributedString,style: NSParagraphStyle,size: CGFloat,bold: Bool,muted: Bool,localFiles: LocalFileReferences?) -> NSMutableAttributedString {
        let text = NSMutableAttributedString()
        for run in source.runs {
            let flags = run.inlinePresentationIntent
            let strong = bold || flags?.contains(.stronglyEmphasized) == true
            let code = flags?.contains(.code) == true
            var font = code ? NSFont.monospacedSystemFont(ofSize:size-1,weight:strong ? .semibold : .regular)
                : NSFont.systemFont(ofSize:size,weight:strong ? .semibold : .regular)
            if flags?.contains(.emphasized) == true { font = NSFontManager.shared.convert(font,toHaveTrait:.italicFontMask) }
            var attributes: [NSAttributedString.Key:Any] = [
                .font:font,.foregroundColor:NSColor(muted ? Color.muted : Color.ink),.paragraphStyle:style
            ]
            if flags?.contains(.strikethrough) == true { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            let value = String(source[run.range].characters)
            let offset = text.length
            if let link = run.link, NativeMarkdown.Coordinator.permits(link) { attributes[.link] = link }
            text.append(NSAttributedString(string:value,attributes:attributes))
            if let localFiles, run.imageURL == nil { localFiles.highlight(value,in:text,at:offset,link:run.link,code:code) }
        }
        return text
    }
}

private struct LocalFileReferences {
    private static let pathPattern = try! NSRegularExpression(pattern:
        #"(?<![\p{L}\p{N}_.@/%:\\-])/?(?:[\p{L}\p{N}_%.-]+/)*[\p{L}\p{N}_%.-]+\.[A-Za-z][A-Za-z0-9]*(?::[0-9]+(?::[0-9]+)?)?(?![\p{L}\p{N}_%/:-]|\.[\p{L}\p{N}])"#)
    private static let lineSuffix = /:[0-9]+(?::[0-9]+)?$/
    private let folder: URL

    init?(folder: String?) {
        guard let folder, folder.hasPrefix("/") else { return nil }
        self.folder = URL(fileURLWithPath:folder,isDirectory:true).resolvingSymlinksInPath()
    }

    private static func path(for reference: String) -> String {
        if let match = reference.firstMatch(of:lineSuffix) { return String(reference[..<match.range.lowerBound]) }
        return reference
    }

    func file(at path: String) -> URL? {
        guard !path.isEmpty, !path.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains) else { return nil }
        let file = URL(fileURLWithPath:path,relativeTo:folder).standardizedFileURL.resolvingSymlinksInPath()
        let prefix = folder.path == "/" ? "/" : folder.path + "/"
        guard file.path.hasPrefix(prefix),
              (try? file.resourceValues(forKeys:[.isRegularFileKey]))?.isRegularFile == true else { return nil }
        return file
    }

    func highlight(_ value: String,in text: NSMutableAttributedString,at offset: Int,link: URL?,code: Bool) {
        let string = value as NSString
        let full = NSRange(location:0,length:string.length)
        let range = NSRange(location:offset,length:full.length)
        if let link {
            if let reference = Self.reference(in:link) {
                highlight(reference,in:text,range:range,looksLikePath:true)
            }
            return
        }
        if code {
            let matchesPath = Self.pathPattern.firstMatch(in:value,range:full)?.range == full
            highlight(value,in:text,range:range,looksLikePath:matchesPath)
            return
        }
        for match in Self.pathPattern.matches(in:value,range:full) {
            highlight(string.substring(with:match.range),in:text,
                      range:NSRange(location:offset+match.range.location,length:match.range.length),looksLikePath:true)
        }
    }

    private static func reference(in link: URL) -> String? {
        guard link.host == nil, link.query == nil, link.fragment == nil else { return nil }
        if link.scheme == nil || link.isFileURL { return link.path }
        // Foundation interprets a bare filename followed by :42 as a URL scheme.
        let value = link.absoluteString
        let range = NSRange(location:0,length:(value as NSString).length)
        guard pathPattern.firstMatch(in:value,range:range)?.range == range else { return nil }
        return value
    }

    private func highlight(_ reference: String,in text: NSMutableAttributedString,range: NSRange,looksLikePath: Bool) {
        let path = Self.path(for:reference)
        let file = file(at:path)
        guard file != nil || (looksLikePath && (path.contains("/") || path != reference)) else { return }
        text.addAttribute(.foregroundColor,value:NSColor(Color.pine),range:range)
        if let file {
            text.addAttributes([.link:file,.toolTip:L("Показать в Finder — ") + reference],range:range)
        }
    }
}
