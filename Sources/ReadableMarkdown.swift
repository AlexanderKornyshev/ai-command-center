import SwiftUI

// Foundation's Markdown parser supplies block structure and inline styles.
struct MarkdownBlock {
    enum Kind { case paragraph, heading(Int), code, rule, table }
    var kind = Kind.paragraph
    var text = AttributedString()
    var marker = ""
    var depth = 0
    var quoted = false
    var tableID: Int?
    var rows: [[AttributedString]] = []

    static func parse(_ source: String) -> [Self] {
        let raw = MarkdownInput.normalize(source)
        guard let parsed = try? AttributedString(markdown:raw,options:.init(allowsExtendedAttributes:false,interpretedSyntax:.full,
                                                                              failurePolicy:.returnPartiallyParsedIfPossible)) else {
            return [Self(text:AttributedString(raw))]
        }
        var result: [Self] = []
        var previousItem: Int?
        var previousRow: Int?
        for (intent,range) in parsed.runs[\.presentationIntent] {
            var block = Self(text:AttributedString(parsed[range]))
            for (flag,run) in block.text.runs[\.inlinePresentationIntent].reversed() where flag?.contains(.softBreak) == true {
                block.text.replaceSubrange(run,with:AttributedString("\n"))
            }
            var rowID: Int?, listID: Int?, ordinal: Int?, ordered = false
            for part in intent?.components ?? [] {
                switch part.kind {
                case .header(let level): block.kind = .heading(level)
                case .codeBlock: block.kind = .code
                case .thematicBreak: block.kind = .rule
                case .listItem(let index):
                    if listID == nil { listID = part.identity; ordinal = index }
                case .orderedList, .unorderedList:
                    if block.depth == 0, case .orderedList = part.kind { ordered = true }
                    block.depth += 1
                case .blockQuote: block.quoted = true
                case .table: block.kind = .table; block.tableID = part.identity
                case .tableRow, .tableHeaderRow: rowID = part.identity
                default: break
                }
            }
            if let item = listID, item != previousItem { block.marker = ordered ? "\(ordinal ?? 1)." : "•" }
            previousItem = listID
            if let table = block.tableID, let row = rowID {
                if result.last?.tableID != table { result.append(block); previousRow = nil }
                let i = result.count - 1
                if previousRow != row { result[i].rows.append([]); previousRow = row }
                result[i].rows[result[i].rows.count-1].append(block.text)
            } else { result.append(block) }
        }
        return result.isEmpty && !raw.isEmpty ? [Self(text:AttributedString(raw))] : result
    }
}

// Agents open a question with a callout token inside a quote: "> [!ВОПРОС]".
extension MarkdownBlock {
    static let questionTokens = ["[!вопрос]","[!question]"]
    var opensQuestion: Bool {
        guard quoted else { return false }
        let start = String(text.characters).trim.lowercased()
        return Self.questionTokens.contains { start.hasPrefix($0) }
    }
    mutating func dropQuestionToken() {
        guard let token = Self.questionTokens.first(where: { String(text.characters).trim.lowercased().hasPrefix($0) }),
              let range = text.range(of:token,options:.caseInsensitive) else { return }
        text.removeSubrange(text.startIndex..<range.upperBound)
        while let first = text.characters.first, first == " " || first == "\n" || first == ":" {
            text.removeSubrange(text.startIndex..<text.index(afterCharacter:text.startIndex))
        }
    }
}

