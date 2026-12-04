import Foundation
import ViewerLogic
import os
import CoreGraphics
import ImageIO
import CryptoKit
import UniformTypeIdentifiers
import QuickLookThumbnailing

struct DecodedImage: @unchecked Sendable {
    let image: CGImage
    let width: Int
    let height: Int
    let frames: Int
    let delay: Double
    var isDiskPreview = false
    var isRawPreview = false
}
final class ImageBox: NSObject {
    let value: DecodedImage
    init(_ value: DecodedImage) { self.value = value }
}
private final class PreviewCache: @unchecked Sendable {
    private struct Entry {
        let key: String
        let value: DecodedImage
        let bytes: Int
    }

    private let lock = NSLock()
    private var entries: [Entry] = []
    private var bytes = 0
    private var budget = 128 * 1024 * 1024

    func setBudget(_ budget: Int) {
        lock.lock()
        defer { lock.unlock() }
        self.budget = budget
        trim()
    }

    func image(for key: String) -> DecodedImage? {
        lock.lock()
        defer { lock.unlock() }
        guard let index = entries.firstIndex(where: { $0.key == key }) else { return nil }
        let entry = entries.remove(at: index)
        entries.append(entry)
        return entry.value
    }

    func insert(_ image: DecodedImage, for key: String, frame: Int) {
        let cost = image.image.bytesPerRow * image.image.height
        lock.lock()
        defer { lock.unlock() }
        guard DecodePolicy.cacheable(cost: cost, budgetBytes: budget, frame: frame) else { return }
        if let index = entries.firstIndex(where: { $0.key == key }) {
            bytes -= entries.remove(at: index).bytes
        }
        entries.append(Entry(key: key, value: image, bytes: cost))
        bytes += cost
        trim()
    }

    func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll()
        bytes = 0
    }

    private func trim() {
        while bytes > budget || entries.count > 32 {
            bytes -= entries.removeFirst().bytes
        }
    }
}

private final class PipelineStorage: @unchecked Sendable {
    let images = PreviewCache()
    let thumbnails = NSCache<NSString, ImageBox>()
    private var pressure: DispatchSourceMemoryPressure?
    init() {
        thumbnails.countLimit = 512; thumbnails.totalCostLimit = 32 * 1024 * 1024
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .global(qos: .utility))
        source.setEventHandler { [weak self] in self?.images.removeAll(); self?.thumbnails.removeAllObjects() }
        source.resume(); pressure = source
    }
}
actor ImagePipeline {
    static let shared = ImagePipeline()
    static let thumbnails = ImagePipeline()
    private static let openingPreviewExtensions: Set<String> = ["jpg", "jpeg"]
    private static let rawExtensions: Set<String> = ["dng", "cr2", "cr3", "nef", "arw", "orf", "rw2", "raf"]

    nonisolated static func isRawImage(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return rawExtensions.contains(ext) || UTType(filenameExtension: ext)?.conforms(to: .rawImage) == true
    }
    private static let storage = PipelineStorage()
    private var cache: PreviewCache { Self.storage.images }
    private static let physicalMemory = ProcessInfo.processInfo.physicalMemory
    private var lastTrim = Date.distantPast
    private var activeDecodes = 0
    private var waiters: [(UUID, TaskPriority, CheckedContinuation<Bool,Never>)] = []

    private init() {}

    private func acquire() async -> Bool {
        if Task.isCancelled { return false }
        if activeDecodes == 0 {
            activeDecodes += 1
            return true
        }
        let id = UUID(), priority = Task.currentPriority
        return await withTaskCancellationHandler(operation: {
            await withCheckedContinuation { continuation in
                if Task.isCancelled { continuation.resume(returning:false) }
                else { waiters.append((id,priority,continuation)) }
            }
        }, onCancel: { Task { await self.cancelWaiter(id) } })
    }
    private func cancelWaiter(_ id: UUID) {
        if let i = waiters.firstIndex(where: {$0.0 == id}) { waiters.remove(at:i).2.resume(returning:false) }
    }
    private func release() {
        if waiters.isEmpty { activeDecodes -= 1 }
        else {
            let priority = waiters.map {$0.1.rawValue}.max()!
            let i = waiters.firstIndex {$0.1.rawValue == priority}!
            waiters.remove(at:i).2.resume(returning:true)
        }
    }
    nonisolated static func cached(_ identity: String, limit: Int, frame: Int, reuseLarger: Bool = true) -> DecodedImage? {
        for candidate in reuseLarger ? DecodePolicy.reuseLimits(limit) : [limit] {
            if let hit = storage.images.image(for: "\(identity)|\(candidate)|\(frame)") { return hit }
        }
        return nil
    }
    nonisolated static func identity(_ url: URL) -> String {
        let v = try? URL(fileURLWithPath: url.path).resourceValues(forKeys: [.fileSizeKey,.contentModificationDateKey])
        return identity(url, size: v?.fileSize ?? 0, modified: v?.contentModificationDate)
    }
    nonisolated static func identity(_ url: URL, size: Int, modified: Date?) -> String {
        "\(url.path)|\(size)|\(modified?.timeIntervalSince1970 ?? 0)"
    }
    private func updateCacheBudget(_ requestedMB: Int) {
        cache.setBudget(DecodePolicy.budgetMB(physicalBytes: Self.physicalMemory, requestedMB: requestedMB) * 1024 * 1024)
    }

    func clear() { cache.removeAll() }
    func loadSelection(_ url: URL, limit: Int, budget: Int, openingFile: Bool, replacingPending: Bool) async -> (image: DecodedImage?, identity: String) {
        guard !Task.isCancelled else { return (nil, "") }
        updateCacheBudget(budget)
        let identity = Self.identity(url)
        if let cached = Self.cached(identity, limit: limit, frame: 0) {
            PerformanceStats.shared.record("cache_hit")
            return (cached, identity)
        }
        if replacingPending { try? await Task.sleep(nanoseconds: 18_000_000) }
        guard !Task.isCancelled else { return (nil, identity) }
        let image = openingFile
            ? await loadOpeningPreview(url, limit: limit, budget: budget, knownIdentity: identity)
            : await load(url, limit: limit, budget: budget, knownIdentity: identity)
        return (image, identity)
    }
    func loadOpeningPreview(_ url: URL, limit: Int, budget: Int, knownIdentity: String? = nil) async -> DecodedImage? {
        guard Self.openingPreviewExtensions.contains(url.pathExtension.lowercased()) else {
            return await load(url, limit: limit, budget: budget, knownIdentity: knownIdentity)
        }
        let identity = knownIdentity ?? Self.identity(url)
        if let hit = Self.cached(identity, limit: limit, frame: 0) {
            PerformanceStats.shared.record("cache_hit")
            return hit
        }
        let key = SHA256.hash(data: Data("\(identity)|\(limit)|opening-preview-v1".utf8))
            .map { String(format: "%02x", $0) }.joined()
        if let preview = ThumbnailDisk.shared.read(key),
           let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            let size = Self.orientedSize(properties)
            if size.width > 0, size.height > 0, !Task.isCancelled {
                PerformanceStats.shared.record("opening_preview_disk_hit")
                return DecodedImage(image: preview, width: size.width, height: size.height,
                                    frames: 1, delay: 0.1, isDiskPreview: true)
            }
        }
        let result = await load(url, limit: limit, budget: budget, knownIdentity: identity)
        if let result, !Task.isCancelled, max(result.width, result.height) > limit,
           identity == Self.identity(url) {
            ThumbnailDisk.shared.write(key, image: result.image, jpegQuality: 0.96)
        }
        return result
    }
    func load(_ url: URL, limit: Int = 2048, frame: Int = 0, budget: Int = 128,
              knownIdentity: String? = nil, cacheResult: Bool = true, reuseLarger: Bool = true,
              renderRaw: Bool = false, allowRawFallback: Bool = true) async -> DecodedImage? {
        guard !Task.isCancelled else { return nil }
        updateCacheBudget(budget)
        let identity = knownIdentity ?? Self.identity(url)
        if !renderRaw, let hit = Self.cached(identity, limit: limit, frame: frame, reuseLarger: reuseLarger) { PerformanceStats.shared.record("cache_hit"); return hit }
        guard await acquire() else { return nil }
        defer { release() }
        guard !Task.isCancelled else { return nil }
        let key = "\(identity)|\(limit)|\(frame)"
        if !renderRaw, let value = Self.cached(identity, limit: limit, frame: frame, reuseLarger: reuseLarger) { PerformanceStats.shared.record("cache_hit"); return value }
        PerformanceStats.shared.record("cache_miss")
        let worker = Task.detached(priority: Task.currentPriority) {
            guard !Task.isCancelled else { return nil as DecodedImage? }
            return Self.decode(url, limit: limit, frame: frame, renderRaw: renderRaw, allowRawFallback: allowRawFallback)
        }
        let result = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        if let result, cacheResult, !renderRaw, !Task.isCancelled {
            cache.insert(result, for: key, frame: frame)
        }
        return result
    }
    func selectionPreviewLimit(for url: URL, canvas: CGSize, scale: CGFloat) -> Int {
        autoreleasepool {
            var fitted = canvas
            if let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
               let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
                let size = Self.orientedSize(properties)
                if size.width > 0, size.height > 0 {
                    let width = CGFloat(size.width), height = CGFloat(size.height)
                    let fit = min(canvas.width / width, canvas.height / height)
                    fitted = CGSize(width: width * fit, height: height * fit)
                }
            }
            return DecodePolicy.previewLimit(width: Double(fitted.width), height: Double(fitted.height), scale: Double(scale))
        }
    }
    nonisolated static func decode(_ url: URL, limit: Int, frame: Int = 0, existingSource: CGImageSource? = nil,
                                   renderRaw: Bool = false, allowRawFallback: Bool = true) -> DecodedImage? {
        autoreleasepool {
            decodeImage(url, limit: limit, frame: frame, existingSource: existingSource,
                        renderRaw: renderRaw, allowRawFallback: allowRawFallback)
        }
    }

    nonisolated private static func decodeImage(_ url: URL, limit: Int, frame: Int, existingSource: CGImageSource?,
                                               renderRaw: Bool, allowRawFallback: Bool) -> DecodedImage? {
        let started = ProcessInfo.processInfo.systemUptime
        defer { PerformanceStats.shared.record("decode_ms",value:(ProcessInfo.processInfo.systemUptime-started)*1000) }
        let log = OSLog(subsystem: "com.swiftview.viewer", category: "Decode")
        let signpost = OSSignpostID(log: log)
        os_signpost(.begin, log: log, name: "ImageDecode", signpostID: signpost)
        defer { os_signpost(.end, log: log, name: "ImageDecode", signpostID: signpost) }
        guard let source = existingSource ?? CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary), frame >= 0, frame < CGImageSourceGetCount(source) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, frame, nil) as? [CFString: Any] ?? [:]
        let (width, height) = orientedSize(props)
        var options: [CFString: Any] = [kCGImageSourceThumbnailMaxPixelSize: limit, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true]
        if isRawImage(url), !renderRaw {
            if let preview = CGImageSourceCreateThumbnailAtIndex(source, frame, options as CFDictionary) {
                PerformanceStats.shared.record("raw_embedded_preview")
                return DecodedImage(image: preview, width: width > 0 ? width : preview.width,
                                    height: height > 0 ? height : preview.height, frames: 1,
                                    delay: 0.1, isRawPreview: true)
            }
            guard allowRawFallback, !Task.isCancelled else { return nil }
            PerformanceStats.shared.record("raw_preview_fallback")
        } else if renderRaw {
            PerformanceStats.shared.record("raw_full_render")
        }
        options[kCGImageSourceCreateThumbnailFromImageAlways] = true
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, frame, options as CFDictionary) else { return nil }
        let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let png = props[kCGImagePropertyPNGDictionary] as? [CFString: Any]
        let delay = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? gif?[kCGImagePropertyGIFDelayTime] as? Double ?? png?["UnclampedDelayTime" as CFString] as? Double ?? png?["DelayTime" as CFString] as? Double ?? 0.1
        let ext = url.pathExtension.lowercased()
        let animated = ["gif","png","apng","webp"].contains(ext)
        return DecodedImage(image: image, width: width > 0 ? width : image.width, height: height > 0 ? height : image.height, frames: animated ? CGImageSourceGetCount(source) : 1, delay: max(0.02,delay))
    }
    nonisolated private static func orientedSize(_ properties: [CFString: Any]) -> (width: Int, height: Int) {
        let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        return (5...8).contains(orientation) ? (height, width) : (width, height)
    }
    nonisolated static var diskDirectory: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("SwiftView/Thumbnails", isDirectory: true) }
    func clearDiskCache() async {
        Self.storage.thumbnails.removeAllObjects()
        await ThumbnailDisk.shared.clear()
    }
    func thumbnail(_ url: URL) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let key = SHA256.hash(data: Data((Self.identity(url) + "|256|v3").utf8)).map { String(format: "%02x",$0) }.joined()
        let memoryKey = key as NSString
        let memory = Self.storage.thumbnails
        if let hit = memory.object(forKey: memoryKey) { return hit.value.image }
        let value: DecodedImage
        if let image = ThumbnailDisk.shared.read(key) {
            value = DecodedImage(image:image,width:image.width,height:image.height,frames:1,delay:0.1)
        } else {
            guard let decoded = Self.decode(url, limit: 256, allowRawFallback: false), !Task.isCancelled else { return nil }
            value = decoded
            ThumbnailDisk.shared.write(key,image:value.image)
        }
        guard !Task.isCancelled else { return nil }
        memory.setObject(ImageBox(value),forKey:memoryKey,cost:value.image.bytesPerRow * value.image.height)
        return value.image
    }
}
