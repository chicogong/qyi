import CoreGraphics

public enum ReadingPanelLayout {
    /// The saved rect supplies a top edge and width. Height belongs to the current content.
    public static func frame(anchor: CGRect, compactHeight: CGFloat, fittingHeight: CGFloat?, visible: CGRect) -> CGRect {
        let limit = min(visible.height, max(compactHeight, floor(visible.height * 0.7)))
        let height = min(limit, max(compactHeight, ceil(fittingHeight ?? compactHeight)))
        let width = min(anchor.width, visible.width)
        let top = min(visible.maxY, max(anchor.maxY, visible.minY + height))
        let left = min(visible.maxX - width, max(visible.minX, anchor.minX))
        return CGRect(x: left, y: top - height, width: width, height: height)
    }
}
