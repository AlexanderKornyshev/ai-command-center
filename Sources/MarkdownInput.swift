import Foundation

enum MarkdownInput {
    private static let escapedFence = #"\`\`\`"#
    private static let compactFence = #/^([ \t]{0,3})(`{3,}|(?:\\`){3,})([A-Za-z0-9_+.-]+)[ \t\u{00A0}]+(.+?)[ \t\u{00A0}]*(\2)[ \t\u{00A0}]*$/#
    private static let fenceStart = #/^([ \t]{0,3})(`{3,}|~{3,})(.*)$/#
    private static let escapedStrong = try! NSRegularExpression(pattern:#"(?<![`\\])(`+)(?!`).*?\1(?!`)|(?<!\\)\\\*\\\*(?=\S)(.+?)(?<=\S)(?<!\\)\\\*\\\*"#)

    static func normalize(_ source: String) -> String {
        let trimmed = source.trimmingCharacters(in:.whitespacesAndNewlines)
        let raw: String
        if trimmed.first == "\"", trimmed.last == "\"", (trimmed.contains("\\\"") || trimmed.contains("\\n")),
           let decoded = try? JSONDecoder().decode(String.self,from:Data(trimmed.utf8)) { raw = decoded }
        else { raw = source }
        var open: (character: Character,count: Int,escaped: Bool)?
        return raw.replacingOccurrences(of:"\r\n",with:"\n").components(separatedBy:"\n").map { line in
            if let fence = open {
                let marker = line.trimmingCharacters(in:.whitespaces)
                let candidate = fence.escaped ? marker.replacingOccurrences(of:escapedFence,with:"```") : marker
                if candidate.count >= fence.count && candidate.allSatisfy({ $0 == fence.character }) {
                    open = nil
                    return fence.escaped ? candidate : line
                }
                return line
            }
            if let compact = line.wholeMatch(of:compactFence) {
                let (_,indent,marker,language,body,_) = compact.output
                let fence = marker.replacingOccurrences(of:"\\",with:"")
                return "\(indent)\(fence)\(language)\n\(indent)\(body)\n\(indent)\(fence)"
            }
            let leading = line.prefix(while:{ $0 == " " })
            let rest = line.dropFirst(leading.count)
            let escaped = leading.count <= 3 && rest.hasPrefix(escapedFence)
            let candidate = escaped ? String(leading) + "```" + String(rest.dropFirst(escapedFence.count)) : line
            if let match = candidate.wholeMatch(of:fenceStart), let character = match.2.first,
               character != "`" || !match.3.contains("`") {
                open = (character,match.2.count,escaped)
                return candidate
            }
            if leading.count >= 4 || line.hasPrefix("\t") { return line }
            let rendered = NSMutableString(string:line)
            for match in escapedStrong.matches(in:line,range:NSRange(line.startIndex...,in:line)).reversed() {
                if let body = Range(match.range(at:2),in:line) { rendered.replaceCharacters(in:match.range,with:"**" + line[body] + "**") }
            }
            return rendered as String
        }.joined(separator:"\n")
    }
}
