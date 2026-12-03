import Foundation

/// Suppress the same file delivered through two different callbacks in quick succession.
/// Deliberate repeated opens from the same callback remain valid.
public struct OpenEventGate: Sendable {
    private var last: (URL, String, TimeInterval)?
    public init() {}
    public mutating func accept(url: URL, source: String, time: TimeInterval) -> Bool {
        let canonical = url.standardizedFileURL
        if let (previous, previousSource, timestamp) = last,
           previous == canonical, previousSource != source,
           time >= timestamp, time - timestamp < 0.35 {
            return false
        }
        last = (canonical, source, time)
        return true
    }
}
