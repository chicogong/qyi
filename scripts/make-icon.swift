import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

        let tile = NSBezierPath(roundedRect: NSRect(x: 88, y: 88, width: 848, height: 848), xRadius: 188, yRadius: 188)
        let top = NSColor(srgbRed: 0.22, green: 0.48, blue: 0.44, alpha: 1)
        let bottom = NSColor(srgbRed: 0.07, green: 0.26, blue: 0.24, alpha: 1)
        NSGradient(starting: bottom, ending: top)!.draw(in: tile, angle: 90)
        let font = NSFont(name: "PingFangSC-Medium", size: 518) ?? .systemFont(ofSize: 518, weight: .medium)
        let glyph = NSAttributedString(string: "译", attributes: [.font: font, .foregroundColor: NSColor.white])
        let bounds = glyph.size()
        glyph.draw(at: NSPoint(x: (1024 - bounds.width) / 2, y: (1024 - bounds.height) / 2))
        NSGraphicsContext.restoreGraphicsState()

        let filename = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(filename))
    }
}
