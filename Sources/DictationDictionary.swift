import Foundation

struct DictationTerm: Codable, Identifiable, Equatable {
    var id = UUID()
    var spelling: String
    var variants: [String] = []
}

// One snapshot per dictation: the same phrases hint the recognizer and restore the spelling in its words.
struct DictationPhrases {
    private struct Pattern {
        let words: [String]
        let spelling: String
    }
    private struct Token {
        let word: String
        let range: Range<String.Index>
    }
    private let patterns: [Pattern]
    let hints: [String]

    init(_ terms: [DictationTerm] = []) {
        hints = terms.map(\.spelling)
        // The spelling searches for itself too, so dictated «РИ СТОКЕР» comes back in its own case.
        patterns = terms.flatMap { term in
            ([term.spelling] + term.variants).map { Pattern(words:Self.words($0),spelling:term.spelling) }
        }.filter { !$0.words.isEmpty }.sorted { $0.words.count > $1.words.count }
    }

    var isEmpty: Bool { patterns.isEmpty }

    static func words(_ text: String) -> [String] {
        text.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    // Whole words and phrases regardless of case, a run of spaces counts as one separator,
    // the longest match at a position wins and the result is never searched again.
    func apply(to text: String) -> String {
        guard !patterns.isEmpty, !text.isEmpty else { return text }
        var tokens: [Token] = []
        var scan = text.startIndex
        while scan < text.endIndex {
            guard text[scan].isLetter || text[scan].isNumber else { scan = text.index(after:scan); continue }
            var end = scan
            while end < text.endIndex, text[end].isLetter || text[end].isNumber { end = text.index(after:end) }
            tokens.append(Token(word:text[scan..<end].lowercased(),range:scan..<end))
            scan = end
        }
        var result = ""
        var kept = text.startIndex
        var index = 0
        while index < tokens.count {
            guard let match = patterns.first(where: { fits($0,at:index,in:tokens,of:text) }) else { index += 1; continue }
            let span = tokens[index].range.lowerBound..<tokens[index + match.words.count - 1].range.upperBound
            result += text[kept..<span.lowerBound] + match.spelling
            kept = span.upperBound
            index += match.words.count
        }
        return result + text[kept...]
    }

    private func fits(_ pattern: Pattern, at index: Int, in tokens: [Token], of text: String) -> Bool {
        guard index + pattern.words.count <= tokens.count else { return false }
        for (offset,word) in pattern.words.enumerated() {
            guard tokens[index + offset].word == word else { return false }
            guard offset > 0 else { continue }
            let gap = text[tokens[index + offset - 1].range.upperBound..<tokens[index + offset].range.lowerBound]
            guard gap.allSatisfy(\.isWhitespace) else { return false }
        }
        return true
    }
}

final class DictationDictionary: ObservableObject {
    static let shared = DictationDictionary()
    static let limit = 100
    @Published private(set) var terms: [DictationTerm] = []
    private var file: URL?

    // A new release starts with an empty dictionary: nothing is carried over from earlier versions.
    func open(directory: URL) {
        let url = directory.appendingPathComponent("dictation-dictionary.json")
        file = url
        terms = (try? JSONDecoder().decode([DictationTerm].self,from:Data(contentsOf:url))) ?? []
    }

    func snapshot() -> DictationPhrases { DictationPhrases(terms) }

    func term(_ id: UUID) -> DictationTerm? { terms.first { $0.id == id } }

    func save(spelling: String, variants: [String], replacing id: UUID? = nil) throws {
        let name = spelling.trim
        guard !DictationPhrases.words(name).isEmpty else { throw BuroError(L("Укажи правильное написание названия.")) }
        var list: [String] = []
        for variant in variants.map(\.trim) where !DictationPhrases.words(variant).isEmpty {
            let key = DictationPhrases.words(variant)
            guard key != DictationPhrases.words(name),
                  !list.contains(where: { DictationPhrases.words($0) == key }) else { continue }
            list.append(variant)
        }
        for value in [name] + list {
            let key = DictationPhrases.words(value)
            if let other = terms.first(where: { entry in
                entry.id != id && ([entry.spelling] + entry.variants).contains { DictationPhrases.words($0) == key }
            }) {
                throw BuroError(L("«%@» уже закреплён за названием «%@».",value,other.spelling))
            }
        }
        var next = terms
        if let id, let at = next.firstIndex(where: { $0.id == id }) {
            next[at].spelling = name
            next[at].variants = list
        } else {
            guard next.count < Self.limit else {
                throw BuroError(L("В словаре уже %d записей. Удали ненужную, чтобы добавить новую.",Self.limit))
            }
            next.append(DictationTerm(spelling:name,variants:list))
        }
        try write(next)
    }

    func remove(_ id: UUID) throws {
        guard terms.contains(where: { $0.id == id }) else { return }
        try write(terms.filter { $0.id != id })
    }

    private func write(_ next: [DictationTerm]) throws {
        if let file { try JSONEncoder().encode(next).writeAtomically(to:file) }
        terms = next
    }
}
