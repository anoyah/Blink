import Foundation
import os
import Darwin
final class PerformanceStats: @unchecked Sendable {
    static let shared = PerformanceStats()
    private let openingLog = Logger(subsystem: "com.swiftview.viewer", category: "OpenPerformance")
    private let lock = NSLock()
    private var counts: [String:Int] = [:]
    private var sums: [String:Double] = [:]
    private var peaks: [String:Double] = [:]
    func record(_ key: String, value: Double = 1) {
        lock.lock(); defer { lock.unlock() }
        counts[key,default:0] += 1; sums[key,default:0] += value; peaks[key] = max(peaks[key] ?? value,value)
    }
    func recordOpenPhase(_ phase: String, since start: TimeInterval) {
        let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
        record(phase, value: elapsed)
        openingLog.debug("\(phase, privacy: .public): \(elapsed, privacy: .public) ms")
    }
    func report() -> String {
        lock.lock(); defer { lock.unlock() }
        var usage = rusage()
        let peak = getrusage(RUSAGE_SELF, &usage) == 0 ? Double(usage.ru_maxrss)/1048576 : 0
        let hits = counts["cache_hit",default:0], misses = counts["cache_miss",default:0]
        let rate = Double(hits)/Double(max(1,hits+misses))*100
        let rows = counts.keys.sorted().map { key in
            let n = counts[key,default:0], total = sums[key,default:0]
            return "\(key): count=\(n), mean=\(total/Double(max(1,n))), max=\(peaks[key,default:0])"
        }
        return ([String(format:"Peak RSS: %.2f MiB",peak),String(format:"Main image cache hit rate: %.2f%%",rate)] + rows).joined(separator:"\n")
    }
}
