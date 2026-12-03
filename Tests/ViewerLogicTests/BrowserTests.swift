import XCTest
import Foundation
@testable import ViewerLogic
final class BrowserTests: XCTestCase {
    func testNavigation() {
        XCTAssertEqual(BrowserLogic.step(index: 0, delta: -1, count: 3, wraps: true), 2)
        XCTAssertEqual(BrowserLogic.step(index: 2, delta: 1, count: 3, wraps: false), 2)
        XCTAssertNil(BrowserLogic.step(index: 0, delta: 1, count: 0, wraps: true))
    }
    func testPrefetchNeighbors() {
        XCTAssertEqual(BrowserLogic.neighbors(index:0,count:1,direction:1,wraps:true), [])
        XCTAssertEqual(BrowserLogic.neighbors(index:0,count:2,direction:1,wraps:true), [1])
        XCTAssertEqual(BrowserLogic.neighbors(index:0,count:5,direction:1,wraps:true), [1,4,2])
        XCTAssertEqual(BrowserLogic.neighbors(index:4,count:5,direction:1,wraps:false), [3])
        XCTAssertEqual(BrowserLogic.neighbors(index:2,count:5,direction:-1,wraps:false), [1,3,0])
    }
    func testNaturalSort() {
        let files = ["10.jpg","2.jpg","1.jpg"].map { FileEntry(url: URL(fileURLWithPath: "/tmp/\($0)")) }
        XCTAssertEqual(BrowserLogic.sorted(files, by: .name, ascending: true).map { $0.url.lastPathComponent }, ["1.jpg","2.jpg","10.jpg"])
    }
    func testScan() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for name in ["a.jpg","b.txt",".hidden.png"] { try Data([1]).write(to: dir.appendingPathComponent(name)) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("nested.png"), withIntermediateDirectories: true)
        XCTAssertEqual(try BrowserLogic.scan(dir, order: .name, ascending: true).map { $0.url.lastPathComponent }, ["a.jpg"])
    }
}
