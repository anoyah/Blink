import XCTest
import Foundation
@testable import ViewerLogic

final class OpenEventGateTests: XCTestCase {
    func testCrossCallbackDuplicate() {
        var gate = OpenEventGate()
        let url = URL(fileURLWithPath: "/tmp/a.jpg")
        XCTAssertTrue(gate.accept(url: url, source: "AppKit", time: 1))
        XCTAssertFalse(gate.accept(url: url, source: "SwiftUI", time: 1.1))
        XCTAssertTrue(gate.accept(url: url, source: "SwiftUI", time: 1.5))
    }
    func testRepeatedIntentAndDifferentFile() {
        var gate = OpenEventGate()
        let a = URL(fileURLWithPath: "/tmp/a.jpg"), b = URL(fileURLWithPath: "/tmp/b.jpg")
        XCTAssertTrue(gate.accept(url: a, source: "AppKit", time: 1))
        XCTAssertTrue(gate.accept(url: a, source: "AppKit", time: 1.1))
        XCTAssertTrue(gate.accept(url: b, source: "SwiftUI", time: 1.2))
    }
}
