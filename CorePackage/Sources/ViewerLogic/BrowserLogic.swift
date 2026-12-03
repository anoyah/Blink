import Foundation

public enum ImageSortOrder: String, CaseIterable, Sendable {
    case name, size, created, modified
}
public struct FileEntry: Sendable, Equatable {
    public let url: URL
    public let size: Int
    public let created: Date
    public let modified: Date
    public init(url: URL, size: Int = 0, created: Date = .distantPast, modified: Date = .distantPast) {
        self.url = url; self.size = size; self.created = created; self.modified = modified
    }
}
public enum BrowserLogic {
    public static let extensions: Set<String> = ["jpg","jpeg","png","gif","apng","bmp","tif","tiff","heic","heif","webp","avif","jp2","j2k","ico","icns","pdf","dng","cr2","cr3","nef","arw","orf","rw2","raf","psd","exr","tga","jxl","svg","qoi"]
    public static func step(index: Int, delta: Int, count: Int, wraps: Bool) -> Int? {
        guard count > 0, (0..<count).contains(index) else { return nil }
        let next = index + delta
        return wraps ? ((next % count) + count) % count : min(count-1,max(0,next))
    }
    public static func neighbors(index: Int, count: Int, direction: Int, wraps: Bool) -> [Int] {
        let sign = direction < 0 ? -1 : 1
        var seen: Set<Int> = [index]
        return [sign, -sign, 2 * sign].compactMap { delta in
            guard let next = step(index:index,delta:delta,count:count,wraps:wraps), seen.insert(next).inserted else { return nil }
            return next
        }
    }
    public static func sorted(_ files: [FileEntry], by order: ImageSortOrder, ascending: Bool) -> [FileEntry] {
        let sortable = files.map { entry in
            (entry: entry, name: order == .name ? entry.url.lastPathComponent : "", path: entry.url.path)
        }
        return sortable.sorted { a,b in
            let comparison: ComparisonResult
            switch order {
            case .name: comparison = a.name.localizedStandardCompare(b.name)
            case .size: comparison = a.entry.size == b.entry.size ? .orderedSame : (a.entry.size < b.entry.size ? .orderedAscending : .orderedDescending)
            case .created: comparison = a.entry.created.compare(b.entry.created)
            case .modified: comparison = a.entry.modified.compare(b.entry.modified)
            }
            if comparison == .orderedSame { return ascending ? a.path < b.path : a.path > b.path }
            return ascending ? comparison == .orderedAscending : comparison == .orderedDescending
        }.map(\.entry)
    }
    public static func scan(_ folder: URL, order: ImageSortOrder, ascending: Bool) throws -> [FileEntry] {
        try scan(folder, order: order, ascending: ascending, includeAllMetadata: true)
    }
    public static func scan(_ folder: URL, order: ImageSortOrder, ascending: Bool, includeAllMetadata: Bool) throws -> [FileEntry] {
        var keys: Set<URLResourceKey> = [.isRegularFileKey]
        if includeAllMetadata || order == .size { keys.insert(.fileSizeKey) }
        if includeAllMetadata || order == .created { keys.insert(.creationDateKey) }
        if includeAllMetadata || order == .modified { keys.insert(.contentModificationDateKey) }
        try Task.checkCancellation()
        let entries: [FileEntry] = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles,.skipsPackageDescendants]).compactMap { url in
            try Task.checkCancellation()
            guard extensions.contains(url.pathExtension.lowercased()), let v = try? url.resourceValues(forKeys: keys), v.isRegularFile == true else { return nil }
            return FileEntry(url: url, size: v.fileSize ?? 0, created: v.creationDate ?? .distantPast, modified: v.contentModificationDate ?? .distantPast)
        }
        try Task.checkCancellation()
        return sorted(entries, by: order, ascending: ascending)
    }
}
