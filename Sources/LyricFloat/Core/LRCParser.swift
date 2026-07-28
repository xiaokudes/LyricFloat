import Foundation

enum LRCParserError: LocalizedError, Equatable {
    case noTimedLines

    var errorDescription: String? {
        "歌词文件中没有可识别的时间戳"
    }
}

struct LRCParser {
    private static let timestampRegex = try! NSRegularExpression(
        pattern: #"\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]"#
    )
    private static let offsetRegex = try! NSRegularExpression(
        pattern: #"(?i)^\[offset:\s*(-?\d+)\s*\]"#
    )

    func parse(_ content: String, trackKey: String, source: LyricSource) throws -> LyricDocument {
        let normalized = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var offsetMilliseconds = 0
        var grouped: [Int: [String]] = [:]

        for rawLine in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            let fullRange = NSRange(line.startIndex..<line.endIndex, in: line)

            if let match = Self.offsetRegex.firstMatch(in: line, range: fullRange),
               let range = Range(match.range(at: 1), in: line),
               let value = Int(line[range]) {
                offsetMilliseconds = value
                continue
            }

            let matches = Self.timestampRegex.matches(in: line, range: fullRange)
            guard !matches.isEmpty else { continue }

            let lastTimestampEnd = matches.map(\.range.location).enumerated().map { index, location in
                location + matches[index].range.length
            }.max() ?? 0
            let textStart = String.Index(utf16Offset: lastTimestampEnd, in: line)
            let lyricText = String(line[textStart...]).trimmingCharacters(in: .whitespaces)

            for match in matches {
                guard
                    let minuteRange = Range(match.range(at: 1), in: line),
                    let secondRange = Range(match.range(at: 2), in: line),
                    let minutes = Int(line[minuteRange]),
                    let seconds = Int(line[secondRange])
                else { continue }

                var milliseconds = 0
                if match.range(at: 3).location != NSNotFound,
                   let fractionRange = Range(match.range(at: 3), in: line) {
                    let fraction = String(line[fractionRange])
                    switch fraction.count {
                    case 1: milliseconds = (Int(fraction) ?? 0) * 100
                    case 2: milliseconds = (Int(fraction) ?? 0) * 10
                    default: milliseconds = Int(fraction.prefix(3)) ?? 0
                    }
                }

                let base = ((minutes * 60 + seconds) * 1_000) + milliseconds
                grouped[base, default: []].append(lyricText)
            }
        }

        let lines = grouped
            .map { timestamp, texts in
                TimedLyricLine(
                    timestamp: max(0, Double(timestamp + offsetMilliseconds) / 1_000),
                    texts: texts.filter { !$0.isEmpty }
                )
            }
            .filter { !$0.texts.isEmpty }
            .sorted { $0.timestamp < $1.timestamp }

        guard !lines.isEmpty else {
            throw LRCParserError.noTimedLines
        }

        return LyricDocument(
            trackKey: trackKey,
            source: source,
            lines: lines,
            plainLyrics: nil
        )
    }
}
