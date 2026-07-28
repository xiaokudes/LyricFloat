import Foundation

enum PlaybackState: String, Codable, Sendable {
    case playing
    case paused
    case stopped
    case unavailable
}

struct TrackInfo: Codable, Hashable, Sendable {
    let persistentID: String
    let title: String
    let artist: String
    let album: String
    let duration: TimeInterval

    var lookupKey: String {
        "\(artist.normalizedForLookup)|\(title.normalizedForLookup)|\(Int(duration.rounded()))"
    }

    var displayArtist: String {
        artist.isEmpty ? "未知歌手" : artist
    }
}

struct PlaybackSnapshot: Equatable, Sendable {
    let state: PlaybackState
    let track: TrackInfo?
    let position: TimeInterval
}

enum LyricSource: String, Codable, Sendable {
    // Kept for decoding caches created before provider-specific sources existed.
    case online
    case lrclib
    case netease
    case cache
    case local
    case appleMusic
}

struct PlainLyricsBuilder {
    func build(
        _ content: String,
        trackKey: String,
        source: LyricSource,
        duration: TimeInterval
    ) -> LyricDocument? {
        let lines = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else { return nil }

        let safeDuration = max(Double(lines.count), duration)
        let leadIn = min(5, safeDuration * 0.03)
        let tail = min(5, safeDuration * 0.03)
        let usableDuration = max(Double(lines.count), safeDuration - leadIn - tail)
        let interval = usableDuration / Double(lines.count)

        return LyricDocument(
            trackKey: trackKey,
            source: source,
            lines: lines.enumerated().map { index, text in
                TimedLyricLine(
                    timestamp: leadIn + Double(index) * interval,
                    texts: [text]
                )
            },
            plainLyrics: content
        )
    }
}

struct TimedLyricLine: Codable, Equatable, Sendable {
    let timestamp: TimeInterval
    let texts: [String]

    var displayText: String {
        texts.joined(separator: "  ·  ")
    }
}

struct LyricDocument: Codable, Equatable, Sendable {
    let trackKey: String
    var source: LyricSource
    let lines: [TimedLyricLine]
    let plainLyrics: String?
    var translations: [String: String]? = nil

    func lineIndex(at position: TimeInterval, offset: TimeInterval = 0) -> Int? {
        let adjustedPosition = max(0, position + offset)
        guard !lines.isEmpty, adjustedPosition >= lines[0].timestamp else {
            return nil
        }

        var low = 0
        var high = lines.count - 1
        while low <= high {
            let middle = (low + high) / 2
            if lines[middle].timestamp <= adjustedPosition {
                low = middle + 1
            } else {
                high = middle - 1
            }
        }
        return max(0, high)
    }

    func anticipatedLineIndex(
        at position: TimeInterval,
        offset: TimeInterval = 0,
        enabled: Bool,
        renderLead: TimeInterval = 0.12
    ) -> Int? {
        lineIndex(
            at: position,
            offset: offset + (enabled ? renderLead : 0)
        )
    }
}

enum LyricsResult: Equatable, Sendable {
    case found(LyricDocument)
    case notFound
}

enum LyricDisplayStatus: Equatable {
    case waiting
    case loading
    case ready
    case notFound
    case musicUnavailable
    case permissionDenied
    case networkError
    case failed(String)

    var message: String {
        switch self {
        case .waiting:
            return "播放音乐后，歌词会显示在这里"
        case .loading:
            return "正在查找同步歌词…"
        case .ready:
            return ""
        case .notFound:
            return "没有找到同步歌词，可从菜单导入 LRC"
        case .musicUnavailable:
            return "请打开 Apple Music 并开始播放"
        case .permissionDenied:
            return "请在“系统设置 → 隐私与安全性 → 自动化”中允许浮词控制音乐"
        case .networkError:
            return "网络暂时不可用，未找到本地缓存"
        case .failed(let message):
            return message
        }
    }
}

extension String {
    fileprivate var normalizedForLookup: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }
}
