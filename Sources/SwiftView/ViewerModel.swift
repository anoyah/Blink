import AppKit
import Combine
import Foundation
import ImageIO
import UniformTypeIdentifiers
import ViewerLogic

enum ZoomMode: Equatable { case fit, actual, width, height, custom(CGFloat) }
struct ImageItem: Identifiable, Hashable, Sendable {
    let url: URL
    var id: String { url.path }
    var name: String { url.lastPathComponent }
}
@MainActor final class ViewerModel: ObservableObject {
    @Published private(set) var currentURL: URL?
    private(set) var openSession = UUID()
    private var sizedSession: UUID?
    func claimWindowSizing() -> Bool {
        guard sizedSession != openSession else { return false }
        sizedSession = openSession
        return true
    }
    @Published private(set) var currentImage: CGImage?
    @Published private(set) var items: [ImageItem] = []
    @Published private(set) var currentIndex = 0
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    @Published var zoomMode: ZoomMode = .fit {
        didSet {
            if zoomMode == .fit, oldValue != .fit, let rawBrowsePreview {
                refineTask?.cancel()
                refineTask = nil
                completedLimit = max(rawBrowsePreview.image.width, rawBrowsePreview.image.height)
                requestedLimit = completedLimit
                apply(rawBrowsePreview)
            }
        }
    }
    @Published var fitRatio: CGFloat = 1
    @Published var rotation: Double = 0
    @Published var flipX = false
    @Published var flipY = false
    @Published var showInfo = false
    @Published var showFilmstrip = false
    @Published var showGallery = false
    @Published var hidePanels = false
    @Published var showCompare = false
    @Published var compareURL: URL?
    @Published var sortOrder: ImageSortOrder = .name
    @Published var ascending = true
    @Published var originalWidth = 0
    @Published var originalHeight = 0
    @Published var frames = 1
    @Published var frameIndex = 0
    @Published var playing = false
    @Published var slideshow = false
    @Published var speed = 1.0
    @Published var recent: [String] = UserDefaults.standard.stringArray(forKey: "recent") ?? []
    @Published var notice: String?
    private var loadTask: Task<Void,Never>?, scanTask: Task<Void,Never>?, prefetchTask: Task<Void,Never>?, animationTask: Task<Void,Never>?, slideTask: Task<Void,Never>?, watchTask: Task<Void,Never>?
    private var prefetchURL: URL?
    private var folder: URL?
    private var folderWatcher: FolderWatcher?
    private var debounceTask: Task<Void,Never>?
    private var recentTask: Task<Void,Never>?
    private var generation = UUID()
    private var pendingURL: URL?
    private var openTask: Task<Void, Never>?
    private var openingSurface: (url: URL, started: TimeInterval)?
    private var selectionSurface: (image: ObjectIdentifier, started: TimeInterval)?
    private var frameDelay = 0.1
    private var animationDecoder = AnimationDecoder()
    private var requestedLimit = 2048
    private var signature = ""
    private var refineTask: Task<Void,Never>?
    private var completedLimit = 2048
    private var showingDiskPreview = false
    private var rawBrowsePreview: DecodedImage?
    private var direction = 1
    private var defaults: UserDefaults { .standard }
    private var budget: Int { let v = defaults.integer(forKey:"cacheMB"); return v == 0 ? 128 : min(512,max(64,v)) }
    var canNavigate: Bool { items.count > 1 }
    var folderName: String { folder?.lastPathComponent ?? "" }
    var positionText: String { items.isEmpty ? "—" : "\(currentIndex + 1) / \(items.count)" }
    var zoomRatio: CGFloat {
        switch zoomMode { case .fit: return fitRatio; case .actual: return 1; case .width,.height: return fitRatio; case .custom(let v): return v }
    }
    /// Stop work when the only browser window is closed, even if the app stays resident.
    func suspendForClosedWindow() {
        generation = UUID()
        openTask?.cancel(); openTask = nil; openingSurface = nil
        stopAnimation(); stopSlideshow()
        folderWatcher = nil
        debounceTask?.cancel(); scanTask?.cancel(); loadTask?.cancel()
        prefetchTask?.cancel(); refineTask?.cancel(); watchTask?.cancel(); watchTask = nil
        rawBrowsePreview = nil
        pendingURL = nil; currentURL = nil; currentImage = nil; folder = nil; items = []; currentIndex = 0
        isLoading = false; errorMessage = nil; showCompare = false; compareURL = nil; showGallery = false
    }
    func chooseImage() { let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = true; p.allowsMultipleSelection = false; if p.runModal() == .OK, let u = p.url { open(url:u) } }
    func open(url: URL) {
        let u = url.standardizedFileURL
        let started = ProcessInfo.processInfo.systemUptime
        openTask?.cancel()
        let probe = Task.detached(priority: .userInitiated) {
            var directory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: u.path, isDirectory: &directory)
            return (exists, directory.boolValue)
        }
        openTask = Task { [weak self] in
            let (exists, isDirectory) = await probe.value
            guard let self, !Task.isCancelled else { return }
            self.openTask = nil
            PerformanceStats.shared.recordOpenPhase("open_file_probe_ms", since: started)
            guard exists else { self.notice = "文件不存在"; return }
            self.openResolved(u, isDirectory: isDirectory, started: started)
        }
    }
    private func openResolved(_ u: URL, isDirectory: Bool, started: TimeInterval) {
        openSession = UUID()
        stopAnimation(); stopSlideshow(); folderWatcher = nil; debounceTask?.cancel(); watchTask?.cancel(); watchTask = nil; scanTask?.cancel(); loadTask?.cancel(); prefetchTask?.cancel(); refineTask?.cancel()
        generation = UUID()
        openingSurface = nil
        folder = isDirectory ? u : u.deletingLastPathComponent()
        items = isDirectory ? [] : [ImageItem(url:u)]; currentIndex = 0; pendingURL = nil; currentURL = nil; currentImage = nil; errorMessage = nil
        if !isDirectory { select(u, openingStarted: started) }
        else { isLoading = true }
        if isDirectory { refresh(); startWatching() }
    }
    func refresh() {
        guard let folder else { return }
        scanTask?.cancel()
        let order = sortOrder, asc = ascending
        let selectedURL = pendingURL ?? currentURL
        let started = ProcessInfo.processInfo.systemUptime
        scanTask = Task { [weak self] in
            let worker = Task.detached(priority: .utility) {
                Result {
                    let entries = try BrowserLogic.scan(folder, order: order, ascending: asc, includeAllMetadata: false)
                    let items = entries.map { ImageItem(url: $0.url) }
                    try Task.checkCancellation()
                    let identity = selectedURL.map { ImagePipeline.identity($0) }
                    let keepOnlySelection = items.isEmpty && (selectedURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)
                    return (items, identity, keepOnlySelection)
                }
            }
            let result = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
            guard !Task.isCancelled, let self, self.folder == folder else { return }
            switch result {
            case .failure:
                self.notice = "无法读取目录，请检查访问权限"
                if self.pendingURL == nil { self.isLoading = false }
            case .success(let (updated, identity, keepOnlySelection)):
                PerformanceStats.shared.record("directory_scan_ms", value: (ProcessInfo.processInfo.systemUptime - started) * 1000)
                let old = self.pendingURL ?? self.currentURL
                let changed = self.items != updated
                if changed { self.items = updated }
                if let old, let i = self.items.firstIndex(where: { $0.url == old }) {
                    if self.currentIndex != i { self.currentIndex = i }
                    if self.pendingURL == nil {
                        if old == selectedURL, let identity, self.signature != identity { self.select(old) }
                        else if changed { self.prefetchNeighbors() }
                    }
                }
                else if !self.items.isEmpty { self.show(index:min(self.currentIndex,self.items.count-1)) }
                else if let old, old == selectedURL, keepOnlySelection { self.items = [ImageItem(url:old)]; self.currentIndex = 0 }
                else { self.loadTask?.cancel(); self.refineTask?.cancel(); self.prefetchTask?.cancel(); self.generation = UUID(); self.stopAnimation(); self.pendingURL = nil; self.currentURL = nil; self.currentImage = nil; self.rawBrowsePreview = nil; self.isLoading = false; self.errorMessage = nil }
            }
        }
    }
    private func startWatching() {
        guard let folder else { return }
        folderWatcher = FolderWatcher(url: folder) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.folder == folder else { return }
                self.debounceTask?.cancel()
                self.debounceTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    guard !Task.isCancelled else { return }
                    self?.refresh()
                }
            }
        }
        let interval: UInt64 = folderWatcher == nil ? 10 : 60
        watchTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: interval * 1_000_000_000)
                guard !Task.isCancelled, let self else { return }; self.refresh()
            }
        }
    }
    func next() { navigate(1) }; func previous() { navigate(-1) }
    func navigate(_ delta: Int) {
        direction = delta > 0 ? 1 : -1
        let wrap = defaults.object(forKey:"wraps") as? Bool ?? true
        if let i = BrowserLogic.step(index:currentIndex,delta:delta,count:items.count,wraps:wrap), i != currentIndex { show(index:i) }
    }
    func show(index: Int) { guard items.indices.contains(index) else { return }; currentIndex = index; select(items[index].url) }
    func select(_ url: URL, openingStarted: TimeInterval? = nil) {
        let isReplacingPendingSelection = pendingURL != nil
        stopAnimation(); loadTask?.cancel(); refineTask?.cancel()
        // A matching preload can finish into the shared cache while this selection waits.
        if prefetchURL != url {
            prefetchTask?.cancel()
            prefetchURL = nil
        }
        refineTask = nil
        rawBrowsePreview = nil
        generation = UUID()
        pendingURL = url
        selectionSurface = nil
        isLoading = true
        errorMessage = nil
        recent.removeAll { $0 == url.path }; recent.insert(url.path,at:0); recent = Array(recent.prefix(20)); recentTask?.cancel()
        let history = recent
        recentTask = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            UserDefaults.standard.set(history, forKey: "recent")
        }
        let (canvas, backingScale) = previewViewport
        let token = generation, budget = budget
        let start = ProcessInfo.processInfo.systemUptime
        loadTask = Task(priority: .userInitiated) { [weak self] in
            let initial = await ImagePipeline.shared.selectionPreviewLimit(for: url, canvas: canvas, scale: backingScale)
            let (image, identity) = await ImagePipeline.shared.loadSelection(
                url, limit: initial, budget: budget, openingFile: openingStarted != nil,
                replacingPending: isReplacingPendingSelection
            )
            guard !Task.isCancelled, let self, self.generation == token else { return }
            self.stopAnimation()
            self.pendingURL = nil
            self.signature = identity
            self.currentURL = url
            self.animationDecoder = AnimationDecoder()
            self.requestedLimit = initial
            self.completedLimit = initial
            self.frameIndex = 0
            self.rotation = 0
            self.flipX = false
            self.flipY = false
            if !self.defaults.bool(forKey:"keepZoom") { self.zoomMode = .fit }
            self.isLoading = false
            if self.folderWatcher == nil && self.watchTask == nil {
                let session = self.openSession
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.openSession == session, self.folder != nil,
                          self.folderWatcher == nil, self.watchTask == nil else { return }
                    self.startWatching()
                    self.refresh()
                }
            }
            guard let image else {
                self.currentImage = nil
                self.originalWidth = 0
                self.originalHeight = 0
                self.frames = 1
                self.errorMessage = "此图片无法解码，可能已损坏或系统不支持该格式。"
                return
            }
            if let openingStarted {
                self.openingSurface = (url, openingStarted)
                PerformanceStats.shared.recordOpenPhase("open_first_image_ms", since: openingStarted)
            }
            self.selectionSurface = (ObjectIdentifier(image.image), start)
            self.rawBrowsePreview = image.isRawPreview ? image : nil
            self.apply(image)
            self.prefetchNeighbors()
            let selectionTime = (ProcessInfo.processInfo.systemUptime - start) * 1000
            PerformanceStats.shared.record("selection_ms", value: selectionTime)
            if image.frames > 1, (self.defaults.object(forKey:"autoPlay") as? Bool ?? true) { self.startAnimation() }
            else if self.zoomMode != .fit { self.refine() }
        }
    }
    func imageSubmittedToSurface() {
        if let selectionSurface, let currentImage, selectionSurface.image == ObjectIdentifier(currentImage) {
            self.selectionSurface = nil
            PerformanceStats.shared.record("selection_surface_ms", value: (ProcessInfo.processInfo.systemUptime - selectionSurface.started) * 1000)
        }
        guard let openingSurface, openingSurface.url == currentURL else { return }
        self.openingSurface = nil
        PerformanceStats.shared.recordOpenPhase("open_first_surface_ms", since: openingSurface.started)
    }
    private func apply(_ v: DecodedImage) { currentImage = v.image; originalWidth = v.width; originalHeight = v.height; frames = v.frames; frameDelay = v.delay; showingDiskPreview = v.isDiskPreview }
    func refine() {
        guard !isLoading, frames == 1, let url = currentURL, let currentImage else { return }
        let isRaw = ImagePipeline.isRawImage(url)
        let renderRaw = isRaw && zoomMode == .actual
        guard !isRaw || renderRaw else { return }
        let replaceRawPreview = renderRaw && currentImage === rawBrowsePreview?.image && refineTask == nil
        guard max(originalWidth,originalHeight) > completedLimit || replaceRawPreview else { return }
        let needed = Int(CGFloat(max(originalWidth,originalHeight)) * min(1,zoomRatio))
        let wanted = min(max(originalWidth,originalHeight), [1024,1536,2048,3072,4096,8192].first { $0 >= needed } ?? 8192)
        let replaceDiskPreview = showingDiskPreview && zoomMode != .fit && refineTask == nil
        guard wanted > requestedLimit || replaceDiskPreview || replaceRawPreview else { return }
        let target = max(wanted, completedLimit)
        requestedLimit = target
        let token = generation, budget = budget
        refineTask?.cancel(); refineTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            let image = await ImagePipeline.shared.load(url, limit: target, budget: budget, cacheResult: false, renderRaw: renderRaw)
            guard !Task.isCancelled, let self, self.generation == token else { return }
            self.refineTask = nil
            if let image { self.completedLimit = target; self.apply(image) }
            else { self.requestedLimit = self.completedLimit }
        }
    }

    func holdPreview(forZoom zoom: CGFloat) async -> CGImage? {
        guard !Task.isCancelled, !isLoading, frames == 1, let url = currentURL,
              !ImagePipeline.isRawImage(url), let currentImage else { return nil }
        let originalEdge = max(originalWidth, originalHeight)
        let needed = Int((CGFloat(originalEdge) * min(1, zoom)).rounded(.up))
        let target = min(originalEdge, 2048, needed)
        let currentEdge = max(currentImage.width, currentImage.height)
        guard target > currentEdge else { return nil }

        let token = generation
        let started = ProcessInfo.processInfo.systemUptime
        guard let decoded = await ImagePipeline.shared.load(url, limit: target, budget: budget, cacheResult: false, reuseLarger: false),
              !Task.isCancelled, generation == token, decoded.frames == 1 else { return nil }
        let image = decoded.image
        let bytes = image.bytesPerRow * image.height
        guard bytes <= 32 * 1024 * 1024, max(image.width, image.height) <= 2048 else { return nil }
        PerformanceStats.shared.record("hold_preview_decode_ms", value: (ProcessInfo.processInfo.systemUptime - started) * 1000)
        return image
    }

    private var previewViewport: (CGSize, CGFloat) {
        let screen = NSApp.keyWindow?.screen ?? NSScreen.main
        let size = NSApp.keyWindow?.contentLayoutRect.size ?? CGSize(width: 1000, height: 700)
        let canvas = CGSize(width: max(1, size.width - 24), height: max(1, size.height - 24))
        return (canvas, screen?.backingScaleFactor ?? 2)
    }

    private func prefetchNeighbors() {
        prefetchTask?.cancel()
        prefetchURL = nil
        guard (defaults.object(forKey:"prefetch") as? Bool ?? true), items.count > 1 else { return }
        let wraps = defaults.object(forKey: "wraps") as? Bool ?? true
        let indices = BrowserLogic.neighbors(index: currentIndex, count: items.count, direction: direction, wraps: wraps)
        let budget = budget
        guard let neighbor = indices.first else { return }
        let url = items[neighbor].url
        let (canvas, backingScale) = previewViewport
        prefetchURL = url
        prefetchTask = Task(priority: .utility) {
            // Keep rapid navigation from immediately starting work on neighbors that will be skipped.
            try? await Task.sleep(nanoseconds: 50_000_000)
            guard !Task.isCancelled else { return }
            let limit = await ImagePipeline.shared.selectionPreviewLimit(for: url, canvas: canvas, scale: backingScale)
            _ = await ImagePipeline.shared.load(url, limit: limit, budget: budget, allowRawFallback: false)
        }
    }
    func setCustomZoom(_ value: CGFloat) { zoomMode = .custom(min(16,max(0.05,value))); refine() }
    func zoomStep(_ direction: Int) { setCustomZoom(zoomRatio * (direction > 0 ? 1.2 : 1/1.2)) }
    func toggleZoom() { zoomMode = zoomMode == .fit ? .actual : .fit; refine() }
    func rotate(_ degrees: Double) { rotation = (rotation+degrees).truncatingRemainder(dividingBy:360) }
    func reset() { zoomMode = .fit; rotation = 0; flipX = false; flipY = false }
    func stopAnimation() { animationTask?.cancel(); animationTask = nil; playing = false }
    func toggleAnimation() { playing ? stopAnimation() : startAnimation() }
    func startAnimation() {
        guard !isLoading, frames > 1 else { return }; stopAnimation(); playing = true
        animationTask = Task { [weak self] in
            var deadline = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                if !NSApp.isActive { try? await Task.sleep(nanoseconds:250_000_000); deadline = ProcessInfo.processInfo.systemUptime; continue }
                guard let delay = self.map({$0.frameDelay / $0.speed}) else { return }
                deadline += max(0.02,delay)
                try? await Task.sleep(nanoseconds:UInt64(max(0,deadline-ProcessInfo.processInfo.systemUptime)*1e9))
                if ProcessInfo.processInfo.systemUptime-deadline > 0.25 { deadline = ProcessInfo.processInfo.systemUptime }
                guard !Task.isCancelled, let self else { return }
                await self.loadFrame((self.frameIndex+1)%self.frames)
            }
        }
    }
    func loadFrame(_ index: Int) async {
        guard !isLoading, let url = currentURL, frames > 1 else { return }; let token = generation
        let i = (index+frames)%frames
        let value = await animationDecoder.frame(url, index:i, limit:completedLimit)
        guard !Task.isCancelled, generation == token else { return }; if let value { frameIndex = i; apply(value) } else { stopAnimation() }
    }
    func stepFrame(_ delta: Int) { stopAnimation(); Task { await loadFrame(frameIndex+delta) } }
    func stopSlideshow() { slideTask?.cancel(); slideTask = nil; slideshow = false }
    func toggleSlideshow() {
        if slideshow { stopSlideshow(); return }; guard canNavigate else { return }; slideshow = true
        slideTask = Task { [weak self] in
            while !Task.isCancelled { let seconds = self.map { max(1,$0.defaults.object(forKey:"interval") as? Double ?? 3) } ?? 3; try? await Task.sleep(nanoseconds:UInt64(seconds*1e9)); guard !Task.isCancelled, let self else { return }; let old = self.currentIndex; self.next(); if old == self.currentIndex { self.stopSlideshow(); return } }
        }
    }
    func reveal() { if let currentURL { NSWorkspace.shared.activateFileViewerSelecting([currentURL]) } }
    func copyPath() { if let currentURL { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(currentURL.path,forType:.string) } }
    func copyImage() { if let currentImage { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([NSImage(cgImage:currentImage,size:.zero)]) } }
    func trash() {
        guard let url = currentURL else { return }
        if defaults.object(forKey:"confirmTrash") as? Bool ?? true { let a = NSAlert(); a.messageText = "将 \(url.lastPathComponent) 移到废纸篓？"; a.addButton(withTitle:"移到废纸篓"); a.addButton(withTitle:"取消"); guard a.runModal() == .alertFirstButtonReturn else { return } }
        do { try FileManager.default.trashItem(at:url,resultingItemURL:nil); refresh() } catch { notice = error.localizedDescription }
    }
    func rename() {
        guard let url = currentURL else { return }; let a = NSAlert(); a.messageText = "重命名图片"; let field = NSTextField(string:url.lastPathComponent); field.frame = NSRect(x:0,y:0,width:300,height:26); a.accessoryView = field; a.addButton(withTitle:"重命名"); a.addButton(withTitle:"取消"); guard a.runModal() == .alertFirstButtonReturn else { return }; let name = field.stringValue; guard !name.isEmpty, name != ".", name != "..", !name.contains("/") else { notice = "无效文件名"; return }; let target = url.deletingLastPathComponent().appendingPathComponent(name); do { try FileManager.default.moveItem(at:url,to:target); select(target); refresh() } catch { notice = error.localizedDescription }
    }
    func transfer(move: Bool) {
        guard let url = currentURL else { return }; let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; guard p.runModal() == .OK, let dir = p.url else { return }; let target = dir.appendingPathComponent(url.lastPathComponent); do { if move { try FileManager.default.moveItem(at:url,to:target); open(url:target) } else { try FileManager.default.copyItem(at:url,to:target) } } catch { notice = error.localizedDescription }
    }
    func export(_ type: UTType) {
        guard let image = currentImage, let url = currentURL else { return }; let p = NSSavePanel(); p.allowedContentTypes = [type]; p.nameFieldStringValue = url.deletingPathExtension().lastPathComponent + "." + (type.preferredFilenameExtension ?? "png"); guard p.runModal() == .OK, let target = p.url else { return }; guard target.standardizedFileURL != url.standardizedFileURL else { notice = "请选择不同文件名，避免覆盖原图"; return }; let data = NSMutableData(); guard let dest = CGImageDestinationCreateWithData(data,type.identifier as CFString,1,nil) else { notice = "不支持该导出格式"; return }; CGImageDestinationAddImage(dest,image,[kCGImageDestinationLossyCompressionQuality:0.92] as CFDictionary); guard CGImageDestinationFinalize(dest) else { notice = "导出失败"; return }; do { try (data as Data).write(to:target,options:.atomic) } catch { notice = error.localizedDescription }
    }
    func chooseComparison() { let p = NSOpenPanel(); p.allowedContentTypes = [.image]; if p.runModal() == .OK { compareURL = p.url; showCompare = true } }
}
