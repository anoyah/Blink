import XCTest
@testable import ViewerLogic
final class WindowSizingTests: XCTestCase {
    func testLargeLandscapeFits() {
        let s = WindowSizing.content(imageWidth: 6000, imageHeight: 4000, backingScale: 2, maxWidth: 1200, maxHeight: 800)
        XCTAssertLessThanOrEqual(s.width, 1200); XCTAssertLessThanOrEqual(s.height, 800)
        XCTAssertGreaterThan(s.width, s.height)
    }
    func testSmallImageUsesMinimum() {
        XCTAssertEqual(WindowSizing.content(imageWidth: 200, imageHeight: 100, backingScale: 2, maxWidth: 1200, maxHeight: 800), CGSize(width: 680,height: 460))
    }
    func testSmallScreenCapsMinimum() {
        XCTAssertEqual(WindowSizing.content(imageWidth: 200, imageHeight: 100, backingScale: 1, maxWidth: 500, maxHeight: 300), CGSize(width: 500,height: 300))
    }
}
