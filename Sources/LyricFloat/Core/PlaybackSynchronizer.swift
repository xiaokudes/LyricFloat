import Foundation

struct PlaybackSynchronizer {
    private(set) var snapshot = PlaybackSnapshot(state: .unavailable, track: nil, position: 0)
    private(set) var sampledAtUptime: TimeInterval = 0
    private(set) var lastUpdateWasDiscontinuity = true

    mutating func update(_ newSnapshot: PlaybackSnapshot, at uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        let predictedPosition = position(at: uptime)
        let sameTrack = snapshot.track?.lookupKey == newSnapshot.track?.lookupKey
        let canSmooth = sameTrack
            && snapshot.state == .playing
            && newSnapshot.state == .playing
            && abs(newSnapshot.position - predictedPosition) < 1.25

        if canSmooth {
            // Follow Apple Music gradually so small AppleScript sampling jitter
            // never becomes a visible forward/backward jump.
            let error = newSnapshot.position - predictedPosition
            snapshot = PlaybackSnapshot(
                state: newSnapshot.state,
                track: newSnapshot.track,
                position: max(0, predictedPosition + error * 0.22)
            )
            lastUpdateWasDiscontinuity = false
        } else {
            snapshot = newSnapshot
            lastUpdateWasDiscontinuity = true
        }
        sampledAtUptime = uptime
    }

    func position(at uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval {
        guard snapshot.state == .playing else {
            return max(0, snapshot.position)
        }

        let elapsed = max(0, uptime - sampledAtUptime)
        let estimated = max(0, snapshot.position + elapsed)
        if let duration = snapshot.track?.duration, duration > 0 {
            return min(duration, estimated)
        }
        return estimated
    }
}
