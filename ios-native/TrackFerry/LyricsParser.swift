import Foundation

struct LyricsWord: Identifiable, Hashable {
    let id = UUID()
    let timeMS: Int64
    let text: String
}

struct LyricsLine: Identifiable, Hashable {
    let id = UUID()
    let timeMS: Int64
    let text: String
    let words: [LyricsWord]
}

struct ParsedLyrics {
    let lines: [LyricsLine]
    let offsetMS: Int64

    var isEmpty: Bool { lines.isEmpty }

    func index(at positionMS: Int64) -> Int? {
        guard !lines.isEmpty else { return nil }
        let t = positionMS + offsetMS
        var lo = 0
        var hi = lines.count - 1
        var answer: Int? = nil
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].timeMS <= t {
                answer = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return answer
    }
}

enum LyricsParser {
    static func parse(_ raw: String, offsetMS: Int64 = 0) -> ParsedLyrics {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines: [LyricsLine] = []
        var metadataOffset: Int64 = 0

        for row in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(row).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("[offset:"), let value = Int(line.dropFirst(8).dropLast()) {
                metadataOffset = Int64(value)
                continue
            }
            guard line.hasPrefix("[") else { continue }
            let stamps = line.matchRegex("\\[(\\d{1,3}):(\\d{1,2})(?:[.:](\\d{1,3}))?\\]")
            guard !stamps.isEmpty else { continue }
            let contentStart = line.range(of: "]", options: .backwards)?.upperBound ?? line.endIndex
            let content = String(line[contentStart...]).trimmingCharacters(in: .whitespaces)
            let words = parseInlineWords(content)
            let plain = words.isEmpty ? content : words.map(\.text).joined()
            for stamp in stamps {
                let ms = stamp.timeMS
                lines.append(LyricsLine(timeMS: ms, text: plain, words: words))
            }
        }

        if lines.isEmpty {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                lines = [LyricsLine(timeMS: 0, text: trimmed, words: [])]
            }
        }
        lines.sort { $0.timeMS < $1.timeMS }
        return ParsedLyrics(lines: lines, offsetMS: offsetMS + metadataOffset)
    }

    private static func parseInlineWords(_ content: String) -> [LyricsWord] {
        let tokens = content.matchRegex("<(\\d{1,3}):(\\d{1,2})(?:[.:](\\d{1,3}))?>([^<]*)")
        guard !tokens.isEmpty else { return [] }
        return tokens.map { LyricsWord(timeMS: $0.timeMS, text: $0.captured) }
    }
}

private struct RegexMatch {
    let timeMS: Int64
    let captured: String
}

private extension String {
    func matchRegex(_ pattern: String) -> [RegexMatch] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = self as NSString
        let results = regex.matches(in: self, range: NSRange(location: 0, length: ns.length))
        return results.compactMap { m in
            guard m.numberOfRanges >= 3 else { return nil }
            let min = ns.substring(with: m.range(at: 1))
            let sec = ns.substring(with: m.range(at: 2))
            var frac = "0"
            if m.numberOfRanges >= 4 && m.range(at: 3).location != NSNotFound {
                frac = ns.substring(with: m.range(at: 3))
            }
            let fracMS: Int64
            switch frac.count {
            case 1: fracMS = (Int64(frac) ?? 0) * 100
            case 2: fracMS = (Int64(frac) ?? 0) * 10
            default: fracMS = Int64(String(frac.prefix(3))) ?? 0
            }
            let total = (Int64(min) ?? 0) * 60_000 + (Int64(sec) ?? 0) * 1000 + fracMS
            let captured = m.numberOfRanges >= 5 && m.range(at: 4).location != NSNotFound
                ? ns.substring(with: m.range(at: 4)) : ""
            return RegexMatch(timeMS: total, captured: captured)
        }
    }
}
