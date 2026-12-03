import XCTest
@testable import ViewerLogic
final class DecodePolicyTests: XCTestCase {
    func testAdaptiveBudget() {
        XCTAssertEqual(DecodePolicy.budgetMB(physicalBytes: 8 * 1024 * 1024 * 1024, requestedMB: 512), 256)
        XCTAssertEqual(DecodePolicy.budgetMB(physicalBytes: 32 * 1024 * 1024 * 1024, requestedMB: 128), 128)
    }
    func testFrameCost() {
        XCTAssertTrue(DecodePolicy.cacheable(cost: 16, budgetBytes: 256, frame: 1))
        XCTAssertFalse(DecodePolicy.cacheable(cost: 17, budgetBytes: 256, frame: 1))
        XCTAssertTrue(DecodePolicy.cacheable(cost: 128, budgetBytes: 256, frame: 0))
        XCTAssertFalse(DecodePolicy.cacheable(cost: 0, budgetBytes: 256, frame: 0))
    }
}
