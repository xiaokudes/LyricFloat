import Foundation

struct LineDisplayStabilizer {
    private(set) var displayedIndex: Int?
    private(set) var lastPosition: TimeInterval?

    mutating func resolve(
        desiredIndex: Int?,
        at position: TimeInterval,
        backwardSeekTolerance: TimeInterval = 0.75
    ) -> Int? {
        guard var resolvedIndex = desiredIndex else {
            reset()
            lastPosition = position
            return nil
        }

        if let previousIndex = displayedIndex,
           let previousPosition = lastPosition,
           position >= previousPosition - backwardSeekTolerance,
           resolvedIndex < previousIndex {
            resolvedIndex = previousIndex
        }

        displayedIndex = resolvedIndex
        lastPosition = position
        return resolvedIndex
    }

    mutating func reset() {
        displayedIndex = nil
        lastPosition = nil
    }
}
