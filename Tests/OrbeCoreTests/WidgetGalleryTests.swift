import CoreGraphics
import Testing
@testable import OrbeCore

@Suite struct WidgetGalleryTests {
    @Test func wrapsWithoutLosingButtons() {
        let widths = [CGFloat](repeating: 100, count: 7)
        // Three buttons and two gaps take exactly 312 points.
        #expect(WidgetGalleryLayout.lines(widths: widths, available: 312) == [[0, 1, 2], [3, 4, 5], [6]])
        #expect(WidgetGalleryLayout.lines(widths: widths, available: 311) == [[0, 1], [2, 3], [4, 5], [6]])
    }

    @Test func handlesWideButtonsAndEmptyLists() {
        #expect(WidgetGalleryLayout.lines(widths: [50, 500, 50], available: 200) == [[0], [1], [2]])
        #expect(WidgetGalleryLayout.lines(widths: [], available: 200).isEmpty)
    }

    @Test func heightGrowsWithTheLinesUpToTheRoom() {
        #expect(WidgetGalleryLayout.height(lineCount: 1, room: 500) == 50)
        #expect(WidgetGalleryLayout.height(lineCount: 3, room: 500) == 106)
        #expect(WidgetGalleryLayout.height(lineCount: 3, room: 80) == 80)
        #expect(WidgetGalleryLayout.height(lineCount: 3, room: -20) == 50)
    }
}
