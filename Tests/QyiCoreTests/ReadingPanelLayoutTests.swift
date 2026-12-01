import CoreGraphics
import Testing
@testable import QyiCore

private let screen = CGRect(x: -1440, y: 30, width: 1440, height: 900)
private let compact = CGRect(x: -1100, y: 440, width: 480, height: 348)

@Test func longResultsGrowDownFromThePreferredTop() {
    let frame = ReadingPanelLayout.frame(preferred: compact, fittingHeight: 501.2, visible: screen)
    #expect(frame.height == 502)
    #expect(frame.maxY == compact.maxY)
    #expect(frame.minX == compact.minX && frame.width == compact.width)
    #expect(ReadingPanelLayout.frame(preferred: compact, fittingHeight: 190, visible: screen) == compact)
}

@Test func veryLongResultsStayOnTheCurrentDisplay() {
    let nearBottom = CGRect(x: -530, y: 40, width: 480, height: 348)
    let frame = ReadingPanelLayout.frame(preferred: nearBottom, fittingHeight: 2400, visible: screen)
    #expect(frame.height == 630)
    #expect(frame.minY == screen.minY)
    #expect(screen.contains(frame))
    #expect(ReadingPanelLayout.frame(preferred: nearBottom, fittingHeight: nil, visible: screen) == nearBottom)
}

@Test func keepsAnExplicitlyTallWindowAndFitsSmallerScreens() {
    let tall = CGRect(x: -1330, y: 45, width: 720, height: 800)
    #expect(ReadingPanelLayout.frame(preferred: tall, fittingHeight: 180, visible: screen) == tall)
    let smaller = CGRect(x: -900, y: 0, width: 650, height: 600)
    #expect(ReadingPanelLayout.frame(preferred: tall, fittingHeight: 1800, visible: smaller) == smaller)
}
