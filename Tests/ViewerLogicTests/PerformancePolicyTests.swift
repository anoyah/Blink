import XCTest
import ViewerLogic
import Foundation
final class PerformancePolicyTests: XCTestCase {
    func testPreviewSize() {
        XCTAssertEqual(DecodePolicy.previewLimit(width:700,height:500,scale:2),1536)
        XCTAssertEqual(DecodePolicy.previewLimit(width:5000,height:1000,scale:2),4096)
    }
    func testReuse() {
        XCTAssertEqual(DecodePolicy.reuseLimits(3072),[3072,4096,8192])
        XCTAssertEqual(DecodePolicy.reuseLimits(8192),[8192])
    }
    func testTenThousandNavigation() {
        var index=0
        for _ in 0..<100_000 { index=BrowserLogic.step(index:index,delta:1,count:10_000,wraps:true)! }
        XCTAssertEqual(index,0)
    }
    func testTenThousandSort() {
        let entries=(0..<10_000).reversed().map { FileEntry(url:URL(fileURLWithPath:"/tmp/\($0).jpg")) }
        let sorted=BrowserLogic.sorted(entries,by:.name,ascending:true)
        XCTAssertEqual(sorted.first?.url.lastPathComponent,"0.jpg")
        XCTAssertEqual(sorted.last?.url.lastPathComponent,"9999.jpg")
    }
    func testTenThousandDirectory() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:folder) }
        for i in 0..<10_000 { try Data().write(to:folder.appendingPathComponent("\(i).jpg")) }
        let start=ProcessInfo.processInfo.systemUptime
        let result=try BrowserLogic.scan(folder,order:.name,ascending:true)
        print("Directory scan 10000 entries: \((ProcessInfo.processInfo.systemUptime-start)*1000) ms")
        XCTAssertEqual(result.count,10_000)
    }
}
