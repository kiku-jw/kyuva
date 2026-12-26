import Foundation
import NaturalLanguage

/// The recognizer may omit spaces and punctuation. Use the same boundaries
/// for a Japanese script, its partial transcripts and its reading estimate.
enum ScriptWords {
    private static let japaneseScripts = CharacterSet(
        charactersIn: "\u{3041}"..."\u{30ff}"
    ).union(CharacterSet(charactersIn: "\u{3400}"..."\u{9fff}"))
        .union(CharacterSet(charactersIn: "\u{ff66}"..."\u{ff9f}"))

    static func containsJapaneseScript(_ text: String) -> Bool {
        text.rangeOfCharacter(from: japaneseScripts) != nil
    }

    static func normalized(_ text: String) -> [String] {
        let parts = text.lowercased().components(separatedBy: .alphanumerics.inverted)
            .filter { !$0.isEmpty }
        guard containsJapaneseScript(text) else { return parts }

        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.setLanguage(.japanese)
        var words: [String] = []
        for part in parts {
            guard containsJapaneseScript(part) else {
                words.append(part)
                continue
            }
            tokenizer.string = part
            tokenizer.enumerateTokens(in: part.startIndex..<part.endIndex) { range, _ in
                words.append(String(part[range]))
                return true
            }
        }
        return words
    }
}

struct Script: Identifiable, Codable {
    let id: UUID
    var name: String
    var content: String
    var createdAt: Date
    var updatedAt: Date

    // Derived on creation and load; these values are intentionally not persisted.
    var lines: [String] = []
    var tokens: [Token] = []
    private var readingCounts: [Int] = []

    enum CodingKeys: String, CodingKey {
        case id, name, content, createdAt, updatedAt
    }

    init(name: String, content: String) {
        self.id = UUID()
        self.name = name
        self.content = content
        self.createdAt = Date()
        self.updatedAt = Date()
        reindex()
    }

    mutating func reindex() {
        lines = content
            .components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }

        tokens.removeAll(keepingCapacity: true)
        readingCounts.removeAll(keepingCapacity: true)
        for (lineIndex, line) in lines.enumerated() {
            let words = ScriptWords.normalized(line)
            // Keep whitespace-based timing for existing space-delimited scripts.
            let count = ScriptWords.containsJapaneseScript(line)
                ? words.count
                : line.split(whereSeparator: \.isWhitespace).count
            readingCounts.append(count)
            for word in words {
                tokens.append(Token(
                    word: word,
                    lineIndex: lineIndex,
                    isAnchor: word.count > 6
                ))
            }
        }
    }
}

struct Token: Codable {
    let word: String
    let lineIndex: Int
    let isAnchor: Bool
}

struct PromptLine: Identifiable, Equatable {
    let sourceIndex: Int
    let text: String

    var id: Int { sourceIndex }

    var isStageDirection: Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first, let last = trimmed.last else { return false }
        return (first == "[" && last == "]") || (first == "(" && last == ")")
    }
}

extension Script {
    var promptLines: [PromptLine] {
        lines.enumerated().map { index, text in
            PromptLine(sourceIndex: index, text: text)
        }
    }

    func wordCount(excludingStageDirections: Bool) -> Int {
        promptLines
            .filter { !excludingStageDirections || !$0.isStageDirection }
            .reduce(0) { count, line in
                count + readingCounts[line.sourceIndex]
            }
    }
}
