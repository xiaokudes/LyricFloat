import CoreGraphics
import Foundation

struct WindowFrameConstraint {
    static func constrain(
        _ frame: CGRect,
        to visibleFrame: CGRect,
        minimumSize: CGSize
    ) -> CGRect {
        var result = frame
        result.size.width = min(max(minimumSize.width, result.width), visibleFrame.width)
        result.size.height = min(max(minimumSize.height, result.height), visibleFrame.height)
        result.origin.x = min(
            max(visibleFrame.minX, result.minX),
            visibleFrame.maxX - result.width
        )
        result.origin.y = min(
            max(visibleFrame.minY, result.minY),
            visibleFrame.maxY - result.height
        )
        return result
    }
}
