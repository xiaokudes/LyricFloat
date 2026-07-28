import AppKit
import Foundation

@MainActor
protocol MusicPlaybackProviding {
    func snapshot() throws -> PlaybackSnapshot
    func currentTrackLyrics() throws -> String?
}

extension MusicPlaybackProviding {
    func currentTrackLyrics() throws -> String? { nil }
}

enum AppleMusicBridgeError: LocalizedError, Equatable {
    case permissionDenied
    case scriptFailure(String)
    case malformedResponse

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "没有控制 Apple Music 的权限"
        case .scriptFailure(let message):
            return "读取 Apple Music 失败：\(message)"
        case .malformedResponse:
            return "Apple Music 返回了无法识别的数据"
        }
    }
}

@MainActor
final class AppleMusicBridge: MusicPlaybackProviding {
    private let separator = "\u{001F}"
    private lazy var script: NSAppleScript? = NSAppleScript(source: Self.scriptSource)
    private lazy var lyricsScript: NSAppleScript? = NSAppleScript(source: Self.lyricsScriptSource)

    func snapshot() throws -> PlaybackSnapshot {
        var errorInfo: NSDictionary?
        guard let result = script?.executeAndReturnError(&errorInfo) else {
            let code = errorInfo?[NSAppleScript.errorNumber] as? Int
            if code == -1743 {
                throw AppleMusicBridgeError.permissionDenied
            }
            let message = errorInfo?[NSAppleScript.errorMessage] as? String ?? "未知错误"
            throw AppleMusicBridgeError.scriptFailure(message)
        }

        guard let value = result.stringValue else {
            throw AppleMusicBridgeError.malformedResponse
        }
        let fields = value.components(separatedBy: separator)
        guard let marker = fields.first else {
            throw AppleMusicBridgeError.malformedResponse
        }

        if marker == "unavailable" || marker == "stopped" {
            return PlaybackSnapshot(
                state: marker == "stopped" ? .stopped : .unavailable,
                track: nil,
                position: 0
            )
        }

        guard marker == "track", fields.count >= 8 else {
            throw AppleMusicBridgeError.malformedResponse
        }

        let state = PlaybackState(rawValue: fields[1]) ?? .paused
        let title = fields[2]
        let artist = fields[3]
        let album = fields[4]
        let duration = TimeInterval(fields[5]) ?? 0
        let position = TimeInterval(fields[6]) ?? 0
        let persistentID = fields[7].isEmpty
            ? "\(artist)|\(title)|\(Int(duration.rounded()))"
            : fields[7]

        return PlaybackSnapshot(
            state: state,
            track: TrackInfo(
                persistentID: persistentID,
                title: title,
                artist: artist,
                album: album,
                duration: duration
            ),
            position: position
        )
    }

    func currentTrackLyrics() throws -> String? {
        var errorInfo: NSDictionary?
        guard let result = lyricsScript?.executeAndReturnError(&errorInfo) else {
            let code = errorInfo?[NSAppleScript.errorNumber] as? Int
            if code == -1743 {
                throw AppleMusicBridgeError.permissionDenied
            }
            return nil
        }

        let value = result.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        return value?.isEmpty == false ? value : nil
    }

    private static let scriptSource = """
    set separatorCharacter to ASCII character 31
    if application "Music" is not running then
        return "unavailable"
    end if

    using terms from application "Music"
        tell application "Music"
            set playbackState to (player state as text)
            if playbackState is "stopped" then
                return "stopped"
            end if

            try
                set activeTrack to current track
                set trackTitle to name of activeTrack
                set trackArtist to artist of activeTrack
                set trackAlbum to album of activeTrack
                set trackDuration to duration of activeTrack
                set trackPosition to player position
                try
                    set trackPersistentID to persistent ID of activeTrack
                on error
                    set trackPersistentID to ""
                end try
                return "track" & separatorCharacter & playbackState & separatorCharacter & trackTitle & separatorCharacter & trackArtist & separatorCharacter & trackAlbum & separatorCharacter & (trackDuration as text) & separatorCharacter & (trackPosition as text) & separatorCharacter & trackPersistentID
            on error errorMessage number errorNumber
                error errorMessage number errorNumber
            end try
        end tell
    end using terms from
    """

    private static let lyricsScriptSource = """
    if application "Music" is not running then
        return ""
    end if

    using terms from application "Music"
        tell application "Music"
            if player state is stopped then
                return ""
            end if
            try
                set embeddedLyrics to lyrics of current track
                if embeddedLyrics is missing value then
                    return ""
                end if
                return embeddedLyrics
            on error
                return ""
            end try
        end tell
    end using terms from
    """
}
