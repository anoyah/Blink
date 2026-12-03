import Foundation
import CoreServices
import Darwin

// FSEvents catches child-file writes as well as directory structural changes.
// Retain the callback box until the stream has been stopped and invalidated.
final class FolderWatcher {
    private final class CallbackBox {
        let root: String
        let changed: () -> Void
        init(root: String, changed: @escaping () -> Void) { self.root = root; self.changed = changed }
    }
    private let box: CallbackBox
    private var stream: FSEventStreamRef?
    private var fallback: DispatchSourceFileSystemObject?
    init?(url: URL, changed: @escaping () -> Void) {
        box = CallbackBox(root: url.resolvingSymlinksInPath().standardizedFileURL.path, changed: changed)
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(box).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer)
        if let candidate = FSEventStreamCreate(nil, { _, info, count, paths, eventFlags, _ in
            guard let info else { return }
            let box = Unmanaged<CallbackBox>.fromOpaque(info).takeUnretainedValue()
            let values = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as NSArray
            for i in 0..<count {
                let flags = eventFlags[i]
                let rescan = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged | kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagKernelDropped)
                if flags & rescan != 0 { box.changed(); return }
                guard let path = values[i] as? String else { continue }
                if path == box.root || (path as NSString).deletingLastPathComponent == box.root { box.changed(); return }
            }
        }, &context, [box.root] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.2, flags) {
            FSEventStreamSetDispatchQueue(candidate, .main)
            if FSEventStreamStart(candidate) { stream = candidate; return }
            FSEventStreamInvalidate(candidate); FSEventStreamRelease(candidate)
        }
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete, .attrib, .extend, .revoke], queue: .main)
        source.setEventHandler(handler: changed)
        source.setCancelHandler { close(fd) }
        fallback = source; source.resume()
    }
    deinit {
        if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }
        fallback?.cancel()
    }
}
