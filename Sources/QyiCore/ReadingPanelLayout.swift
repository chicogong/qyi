import CoreGraphics

public enum ReadingPanelLayout {
    public static func frame(preferred: CGRect, fittingHeight: CGFloat?, visible: CGRect) -> CGRect {
        let limit = min(visible.height, max(preferred.height, floor(visible.height * 0.7)))
        let height = min(limit, max(preferred.height, ceil(fittingHeight ?? preferred.height)))
        let width = min(preferred.width, visible.width)
        let top = min(visible.maxY, max(preferred.maxY, visible.minY + height))
        let left = min(visible.maxX - width, max(visible.minX, preferred.minX))
        return CGRect(x: left, y: top - height, width: width, height: height)
    }
}
