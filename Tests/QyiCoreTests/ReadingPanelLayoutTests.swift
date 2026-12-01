import CoreGraphics
import Testing
@testable import QyiCore

private let screen = CGRect(x: -1440, y: 30, width: 1440, height: 900)
private let compact = CGRect(x: -1100, y: 440, width: 480, height: 348)

@Test func longResultsGrowDownFromThePreferredTop() {
    let frame = ReadingPanelLayout.frame(anchor: compact, compactHeight: compact.height, fittingHeight: 501.2, visible: screen)
    #expect(frame.height == 502)
    #expect(frame.maxY == compact.maxY)
    #expect(frame.minX == compact.minX && frame.width == compact.width)
    #expect(ReadingPanelLayout.frame(anchor: compact, compactHeight: compact.height, fittingHeight: 190, visible: screen) == compact)
}

@Test func veryLongResultsStayOnTheCurrentDisplay() {
    let nearBottom = CGRect(x: -530, y: 40, width: 480, height: 348)
    let frame = ReadingPanelLayout.frame(anchor: nearBottom, compactHeight: nearBottom.height, fittingHeight: 2400, visible: screen)
    #expect(frame.height == 630)
    #expect(frame.minY == screen.minY)
    #expect(screen.contains(frame))
    #expect(ReadingPanelLayout.frame(anchor: nearBottom, compactHeight: nearBottom.height, fittingHeight: nil, visible: screen) == nearBottom)
}

@Test func savedFullHeightWindowOpensCompactAndRetainsItsTopAndWidth() {
    let display = CGRect(x: 0, y: 30, width: 1920, height: 1016)
    let old = CGRect(x: 1401, y: 125, width: 480, height: 921)
    let small = ReadingPanelLayout.frame(anchor: old, compactHeight: 250, fittingHeight: nil, visible: display)
    #expect(small == CGRect(x: 1401, y: 796, width: 480, height: 250))
    let short = ReadingPanelLayout.frame(anchor: old, compactHeight: 250, fittingHeight: 180, visible: display)
    #expect(short == small)
    let long = ReadingPanelLayout.frame(anchor: old, compactHeight: 250, fittingHeight: 2300, visible: display)
    #expect(long.height == 711 && long.maxY == small.maxY)
}

@Test func fitsAWindowRestoredFromALargerDisplay() {
    let old = CGRect(x: 1300, y: 640, width: 850, height: 700)
    let smaller = CGRect(x: -900, y: 0, width: 650, height: 600)
    let fitted = ReadingPanelLayout.frame(anchor: old, compactHeight: 250, fittingHeight: 1800, visible: smaller)
    #expect(fitted.width == 650 && fitted.height == 420)
    #expect(smaller.contains(fitted))
}
