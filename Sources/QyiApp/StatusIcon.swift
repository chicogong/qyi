import AppKit

enum StatusIcon {
    /// A folded speech note with two lines knocked out so the menu bar supplies the contrast.
    static func make() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            let paper = NSBezierPath()
            paper.move(to: NSPoint(x: 3.6, y: 2))
            paper.line(to: NSPoint(x: 10.6, y: 2))
            paper.line(to: NSPoint(x: 10.6, y: 6.2))
            paper.curve(to: NSPoint(x: 12, y: 7.6), controlPoint1: NSPoint(x: 10.6, y: 7.1),
                        controlPoint2: NSPoint(x: 11.1, y: 7.6))
            paper.line(to: NSPoint(x: 16.6, y: 7.6))
            paper.line(to: NSPoint(x: 16.6, y: 11))
            paper.curve(to: NSPoint(x: 14, y: 13.6), controlPoint1: NSPoint(x: 16.6, y: 12.6),
                        controlPoint2: NSPoint(x: 15.6, y: 13.6))
            paper.line(to: NSPoint(x: 8.5, y: 13.6))
            paper.line(to: NSPoint(x: 4.9, y: 16.4))
            paper.curve(to: NSPoint(x: 4.1, y: 16), controlPoint1: NSPoint(x: 4.5, y: 16.7),
                        controlPoint2: NSPoint(x: 4.1, y: 16.5))
            paper.line(to: NSPoint(x: 4.1, y: 13.6))
            paper.line(to: NSPoint(x: 3.6, y: 13.6))
            paper.curve(to: NSPoint(x: 1, y: 11), controlPoint1: NSPoint(x: 2, y: 13.6),
                        controlPoint2: NSPoint(x: 1, y: 12.6))
            paper.line(to: NSPoint(x: 1, y: 4.6))
            paper.curve(to: NSPoint(x: 3.6, y: 2), controlPoint1: NSPoint(x: 1, y: 3),
                        controlPoint2: NSPoint(x: 2, y: 2))
            paper.close()
            paper.appendRoundedRect(NSRect(x: 3.8, y: 5.4, width: 4.9, height: 1.5), xRadius: 0.75, yRadius: 0.75)
            paper.appendRoundedRect(NSRect(x: 3.8, y: 9.1, width: 8.7, height: 1.5), xRadius: 0.75, yRadius: 0.75)
            paper.windingRule = .evenOdd
            NSColor.black.setFill()
            paper.fill()

            let fold = NSBezierPath()
            fold.move(to: NSPoint(x: 12.2, y: 2.1))
            fold.line(to: NSPoint(x: 16.4, y: 6.1))
            fold.line(to: NSPoint(x: 12.2, y: 6.1))
            fold.close()
            fold.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "轻译"
        return image
    }
}
