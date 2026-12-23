import Foundation

final class DictationTokenizer {
    private struct Pair: Hashable { let left: String; let right: String }
    private let pieces: [Int: String]
    private let characterBytes: [Unicode.Scalar: UInt8]
    private let prompts: [String: [Int]]

    /// The BPE rules, built only while text needs encoding: they outweigh the decoding tables.
    struct Encoder {
        fileprivate let vocabulary: [String: Int]
        fileprivate let characters: [String]
        private let ranks: [Pair: Int]
        private let pattern: NSRegularExpression

        init(vocabulary data: Data, merges: String) throws {
            vocabulary = try JSONDecoder().decode([String: Int].self, from: data)
            guard Set(vocabulary.values).count == vocabulary.count else { throw CocoaError(.coderReadCorrupt) }
            var ranks = [Pair: Int]()
            for line in merges.split(separator: "\n") where !line.hasPrefix("#") {
                let parts = line.split(separator: " ")
                guard parts.count == 2 else { throw CocoaError(.coderReadCorrupt) }
                ranks[Pair(left: String(parts[0]), right: String(parts[1]))] = ranks.count
            }
            self.ranks = ranks
            var extra = 256
            var characters = [String]()
            for byte in 0...255 {
                let literal =
                    (33...126).contains(byte) || (161...172).contains(byte) || (174...255).contains(byte)
                characters.append(String(Unicode.Scalar(literal ? byte : extra)!))
                if !literal { extra += 1 }
            }
            self.characters = characters
            pattern = try NSRegularExpression(
                pattern:
                    #"(?i:'s|'t|'re|'ve|'m|'ll|'d)|[^\r\n\p{L}\p{N}]?\p{L}+|\p{N}{1,3}|"#
                    + #" ?[^\s\p{L}\p{N}]+[\r\n]*|\s*[\r\n]+|\s+(?!\S)|\s+"#)
        }

        func encode(_ text: String) throws -> [Int] {
            var tokens = [Int]()
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range, in: text) else { throw CocoaError(.coderInvalidValue) }
                var parts = text[range].utf8.map { characters[Int($0)] }
                while parts.count > 1 {
                    let candidate = (0..<(parts.count - 1)).compactMap { index -> (Int, Int)? in
                        guard let rank = ranks[Pair(left: parts[index], right: parts[index + 1])] else {
                            return nil
                        }
                        return (index, rank)
                    }.min { $0.1 < $1.1 }
                    guard let (index, _) = candidate else { break }
                    parts[index] += parts.remove(at: index + 1)
                }
                for part in parts {
                    guard let token = vocabulary[part] else { throw CocoaError(.coderInvalidValue) }
                    tokens.append(token)
                }
            }
            return tokens
        }
    }

    init(vocabulary data: Data, merges: String, prompts: [String]) throws {
        let encoder = try Encoder(vocabulary: data, merges: merges)
        pieces = Dictionary(uniqueKeysWithValues: encoder.vocabulary.map { ($0.value, $0.key) })
        characterBytes = Dictionary(
            uniqueKeysWithValues: encoder.characters.enumerated().map {
                ($0.element.unicodeScalars.first!, UInt8($0.offset))
            })
        self.prompts = Dictionary(
            uniqueKeysWithValues: try Set(prompts).map { ($0, try encoder.encode($0)) })
    }

    func tokens(for prompt: String) throws -> [Int] {
        guard let tokens = prompts[prompt] else { throw CocoaError(.coderInvalidValue) }
        return tokens
    }

    func decode(_ tokens: [Int]) throws -> String {
        let bytes = tokens.flatMap { token -> [UInt8] in
            guard let piece = pieces[token] else { return [] }
            return piece.unicodeScalars.compactMap { characterBytes[$0] }
        }
        guard let text = String(bytes: bytes, encoding: .utf8) else { throw CocoaError(.coderReadCorrupt) }
        return text
    }
}
