import Foundation

public enum DecodePolicy {
    public static func budgetMB(physicalBytes: UInt64, requestedMB: Int) -> Int {
        let adaptive = max(64, min(512, Int(physicalBytes / (32 * 1024 * 1024))))
        return min(adaptive, max(64, min(512, requestedMB)))
    }
    public static func previewLimit(width: Double, height: Double, scale: Double) -> Int {
        let demand = max(width,height) * max(1,scale)
        guard demand.isFinite else { return 2048 }
        return [1024,1536,2048,3072,4096].first { Double($0) >= demand } ?? 4096
    }
    public static func reuseLimits(_ requested: Int) -> [Int] {
        [requested] + [1024,1536,2048,3072,4096,8192].filter { $0 > requested }
    }
    public static func cacheable(cost: Int, budgetBytes: Int, frame: Int) -> Bool {
        cost > 0 && cost <= budgetBytes / (frame == 0 ? 2 : 16)
    }
}
