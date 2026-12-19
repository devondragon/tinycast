import Foundation

/// A transcript split at whitespace, each word keeping the punctuation the model attached to it.
private struct DictationWord {
    static let punctuation = CharacterSet(charactersIn: ".,!?;:\"“”'‘’()[]{}…")

    var space: Substring
    var leading: Substring
    var core: String
    var trailing: String

    var text: String { space + leading + core + trailing }
    var key: String { core.lowercased() }
    var endsSentence: Bool { trailing.contains { ".!?".contains($0) } }

    static func split(_ text: String) -> [DictationWord] {
        var words = [DictationWord]()
        var index = text.startIndex
        while index < text.endIndex {
            let spaceEnd = text[index...].firstIndex { !$0.isWhitespace } ?? text.endIndex
            let end = text[spaceEnd...].firstIndex(where: \.isWhitespace) ?? text.endIndex
            let token = text[spaceEnd..<end]
            let coreStart =
                token.firstIndex { !$0.unicodeScalars.allSatisfy(punctuation.contains) } ?? token.endIndex
            let coreEnd =
                token[coreStart...].lastIndex { !$0.unicodeScalars.allSatisfy(punctuation.contains) }
                .map(token.index(after:)) ?? coreStart
            words.append(
                DictationWord(
                    space: text[index..<spaceEnd], leading: token[..<coreStart],
                    core: String(token[coreStart..<coreEnd]), trailing: String(token[coreEnd...])))
            index = end
        }
        return words
    }

    static func join(_ words: [DictationWord]) -> String {
        guard var first = words.first else { return "" }
        first.space = ""
        return ([first] + words.dropFirst()).map(\.text).joined()
    }
}

enum DictationCleanup {
    /// Hesitations no language spells as a word, so removing them never drops meaning.
    private static let fillers: Set<String> = [
        "um", "umm", "uh", "uhh", "uhm", "erm", "hmm", "hm", "mm", "mmm", "äh", "ähm", "öh", "euh"
    ]
    /// Words elsewhere: German "er" is "he", so these go only from English dictation.
    private static let englishFillers: Set<String> = ["ah", "er"]
    /// Words a speaker trips over; "that that" and "had had" are grammar, so they stay.
    private static let stutters: Set<String> = [
        "i", "a", "an", "the", "to", "and", "we", "it", "in", "of", "for", "my", "you", "he", "she",
        "they", "but", "or", "on", "at", "if", "this", "with", "our", "your", "be"
    ]

    static func removingFillers(from text: String, english: Bool) -> String {
        var kept = [DictationWord]()
        var capitalizeNext = false
        var lineBreak: Substring?
        for var word in DictationWord.split(text) {
            let key = word.key
            if word.space.contains(where: \.isNewline) { lineBreak = word.space }
            if word.leading.isEmpty, fillers.contains(key) || (english && englishFillers.contains(key)) {
                let startsSentence = kept.last.map(\.endsSentence) ?? true
                if word.endsSentence, !startsSentence, var last = kept.popLast() {
                    last.trailing = String(last.trailing.drop { ",;:".contains($0) })
                    last.trailing += String(word.trailing.filter { ".!?".contains($0) }.prefix(1))
                    kept.append(last)
                } else if word.trailing.hasPrefix(","), var last = kept.popLast() {
                    if last.trailing == "," { last.trailing = "" }
                    kept.append(last)
                }
                capitalizeNext = capitalizeNext || startsSentence || word.endsSentence
                continue
            }
            if english, word.leading.isEmpty, stutters.contains(key), var last = kept.last,
                last.trailing.isEmpty, last.key == key
            {
                last.trailing = word.trailing
                kept[kept.count - 1] = last
                continue
            }
            if capitalizeNext, let first = word.core.first {
                word.core = first.uppercased() + word.core.dropFirst()
            }
            capitalizeNext = false
            if let space = lineBreak { word.space = space }
            lineBreak = nil
            kept.append(word)
        }
        return DictationWord.join(kept)
    }
}

extension DictationCleanup {
    /// A language model's rewrite, or nil when it reads as an answer or summary rather than an edit.
    static func acceptedPolish(_ polished: String, of original: String) -> String? {
        var text = polished.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("<dictation>"), text.hasSuffix("</dictation>") {
            text = String(text.dropFirst(11).dropLast(12)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let plain = { (text: String) in
            DictationWord.split(text).map(\.key).filter { !$0.isEmpty }
        }
        let before = plain(original), after = plain(text)
        guard !after.isEmpty, after.count * 2 >= before.count, after.count <= before.count + max(2, before.count / 4)
        else { return nil }
        let vocabulary = Set(before)
        let shared = after.filter(vocabulary.contains).count
        return shared * 10 >= after.count * 7 ? text : nil
    }
}

/// Terms the user spells out, one per line, each optionally followed by what it is misheard as.
struct DictationVocabulary: Equatable, Sendable {
    struct Term: Equatable, Sendable {
        let spelling: String
        let heardAs: [String]
    }

    static let maximumTerms = 100
    static let maximumLength = 64
    /// A spacing variant is only trusted for long terms: "a i" must never become "AI".
    private static let minimumJoinedLength = 6

    let terms: [Term]

    init(_ text: String) {
        let lines = text.split(whereSeparator: \.isNewline).lazy.compactMap { line -> Term? in
            let parts = line.split(separator: "=", maxSplits: 1)
            let spelling = parts.first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            guard !spelling.isEmpty, spelling.count <= Self.maximumLength else { return nil }
            let heard = parts.count > 1 ? parts[1].split(separator: ",") : []
            return Term(
                spelling: spelling,
                heardAs: heard.map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty && $0.count <= Self.maximumLength })
        }
        terms = Array(lines.prefix(Self.maximumTerms))
    }

    /// Qwen's system prompt: spellings only, since a misheard form would teach the model the error.
    var context: String? { terms.isEmpty ? nil : terms.map(\.spelling).joined(separator: ", ") }

    /// First words a sentence may start mid-paragraph without losing their capital.
    var properWords: Set<String> {
        Set(terms.compactMap { $0.spelling.split(separator: " ").first.map(String.init) })
    }

    func apply(to text: String) -> String {
        var replacements = [String: (spelling: String, words: Int)]()
        for term in terms {
            for phrase in [term.spelling] + term.heardAs {
                replacements[Self.key(phrase)] = (term.spelling, phrase.split(separator: " ").count)
            }
        }
        guard !replacements.isEmpty else { return text }
        let longest = min(6, (replacements.values.map(\.words).max() ?? 1) + 2)
        let words = DictationWord.split(text)
        var output = [DictationWord]()
        var index = 0
        while index < words.count {
            var matched = false
            for count in stride(from: min(longest, words.count - index), through: 1, by: -1) {
                let window = words[index..<(index + count)]
                // Punctuation inside the window means the words belong to different phrases.
                guard window.dropFirst().allSatisfy(\.leading.isEmpty),
                    window.dropLast().allSatisfy(\.trailing.isEmpty)
                else { continue }
                var core = window.map(\.core).joined()
                var possessive = ""
                if replacements[Self.key(core)] == nil, let suffix = ["'s", "’s"].first(where: core.hasSuffix) {
                    core.removeLast(suffix.count)
                    possessive = suffix
                }
                let key = Self.key(core)
                guard let replacement = replacements[key],
                    count == 1 || count == replacement.words || key.count >= Self.minimumJoinedLength
                else { continue }
                var word = window[window.startIndex]
                word.core = replacement.spelling + possessive
                word.trailing = window[window.endIndex - 1].trailing
                output.append(word)
                index += count
                matched = true
                break
            }
            if !matched {
                output.append(words[index])
                index += 1
            }
        }
        return DictationWord.join(output)
    }

    private static func key(_ phrase: String) -> String {
        phrase.lowercased().filter { !$0.isWhitespace && $0 != "-" }
    }
}
