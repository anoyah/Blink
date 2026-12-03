import Foundation

public enum WindowSizing {
    /// Sizes the content in points, never enlarging a small image merely to fill the screen.
    public static func content(imageWidth: Double, imageHeight: Double, backingScale: Double, maxWidth: Double, maxHeight: Double, minWidth: Double = 680, minHeight: Double = 460) -> CGSize {
        let availableW = max(1, maxWidth), availableH = max(1, maxHeight)
        let w = max(1, imageWidth) / max(1, backingScale)
        let h = max(1, imageHeight) / max(1, backingScale)
        let factor = min(1, max(1, availableW - 24) / w, max(1, availableH - 24) / h)
        return CGSize(width: min(availableW, max(minWidth, w * factor + 24)), height: min(availableH, max(minHeight, h * factor + 24)))
    }
}
