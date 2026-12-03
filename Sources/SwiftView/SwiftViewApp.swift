import Foundation
import AppKit
import SwiftUI
import Combine
import UniformTypeIdentifiers
import OSLog
import ViewerLogic

/// One model for the entire viewer session. A file event never creates a second model.
@MainActor
final class OpenFileRouter: ObservableObject {
    static let shared = OpenFileRouter()
    let model = ViewerModel()
    var requestWindow: (() -> Void)?
    private let logger = Logger(subsystem: "com.swiftview.viewer", category: "Lifecycle")
    private let routerStarted = ProcessInfo.processInfo.systemUptime
    private let windowFrameKey = "Blink.MainWindowFrame"
    private weak var window: NSWindow?
    private var fallbackWindow: NSWindow?
    private var eventGate = OpenEventGate()
    private var hasAttached = false
    private var reopening = false

    func attach(_ candidate: NSWindow) {
        guard window !== candidate else { return }
        if let existing = window, existing !== candidate {
            logger.warning("Suppressing duplicate viewer window")
            candidate.orderOut(nil)
            candidate.close()
            existing.makeKeyAndOrderFront(nil)
            return
        }
        window = candidate
        let firstWindow = !hasAttached
        hasAttached = true
        reopening = false
        candidate.isRestorable = false
        candidate.identifier = NSUserInterfaceItemIdentifier("SwiftView.MainViewer")
        candidate.styleMask.insert(.fullSizeContentView)
        candidate.titlebarAppearsTransparent = true
        candidate.titlebarSeparatorStyle = .none
        candidate.toolbarStyle = .unifiedCompact
        candidate.isMovableByWindowBackground = false
        restoreWindowFrame(candidate)
        if firstWindow { PerformanceStats.shared.recordOpenPhase("startup_window_attached_ms", since: routerStarted) }
        logger.info("Viewer window attached")
    }

    func windowClosed(_ closed: NSWindow) {
        guard window === closed else { return }
        saveWindowFrame()
        window = nil
        fallbackWindow = nil
        reopening = false
        model.suspendForClosedWindow()
        logger.info("Main viewer closed")
    }

    func saveWindowFrame(ifMatching candidate: NSWindow? = nil) {
        guard let window, candidate == nil || window === candidate,
              !window.styleMask.contains(.fullScreen) else { return }
        UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: windowFrameKey)
    }

    private func restoreWindowFrame(_ window: NSWindow) {
        let defaults = UserDefaults.standard
        let legacyWindowFrameKey = "Mira.MainWindowFrame"
        if let legacyFrame = defaults.string(forKey: legacyWindowFrameKey) {
            if defaults.string(forKey: windowFrameKey) == nil {
                defaults.set(legacyFrame, forKey: windowFrameKey)
            }
            defaults.removeObject(forKey: legacyWindowFrameKey)
        }
        let saved = defaults.string(forKey: windowFrameKey).map(NSRectFromString)
        let savedScreen = saved.flatMap { frame in
            NSScreen.screens.first { $0.visibleFrame.contains(NSPoint(x: frame.midX, y: frame.midY)) }
        }
        guard let screen = savedScreen ?? window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let validFrame = saved.flatMap { $0.isEmpty ? nil : $0 }
        let width = min(visible.width, max(window.minSize.width, validFrame?.width ?? (visible.width * 0.82).rounded()))
        let height = min(visible.height, max(window.minSize.height, validFrame?.height ?? (visible.height * 0.82).rounded()))
        let origin = savedScreen == nil ? nil : validFrame?.origin
        let x = min(max(origin?.x ?? (visible.midX - width / 2), visible.minX), visible.maxX - width)
        let y = min(max(origin?.y ?? (visible.midY - height / 2), visible.minY), visible.maxY - height)
        window.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }

    func present() {
        if let window {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else if hasAttached, !reopening {
            reopening = true
            if let requestWindow {
                requestWindow()
            } else {
                reopenWithAppKit()
            }
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    private func reopenWithAppKit() {
        let reopened = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 460),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        reopened.isReleasedWhenClosed = false
        reopened.title = "Blink"
        reopened.contentMinSize = NSSize(width: 680, height: 460)
        reopened.contentView = NSHostingView(rootView: ViewerWindow(router: self, inlineToolbar: true))
        fallbackWindow = reopened
        attach(reopened)
        reopened.makeKeyAndOrderFront(nil)
    }

    func receive(_ urls: [URL], source: String) {
        guard let url = urls.first(where: { $0.isFileURL })?.standardizedFileURL else { return }
        let now = ProcessInfo.processInfo.systemUptime
        logger.info("File event: \(source, privacy: .public)")
        // SwiftUI and AppKit may forward the same event. Suppress only near-simultaneous duplicates.
        if !eventGate.accept(url: url, source: source, time: now) {
            present()
            return
        }
        model.open(url: url)
        present()
    }
}

@MainActor
final class ViewerAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(self, selector: #selector(windowWillClose(_:)), name: NSWindow.willCloseNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(windowFrameDidChange(_:)), name: NSWindow.didMoveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(windowFrameDidChange(_:)), name: NSWindow.didEndLiveResizeNotification, object: nil)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        // Xcode Scheme > Run > Arguments: --open-image /absolute/path.jpg
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "--open-image"), args.indices.contains(index + 1) {
            OpenFileRouter.shared.receive([URL(fileURLWithPath: args[index + 1])], source: "CommandLine")
        }
    }
    @objc private func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow { OpenFileRouter.shared.windowClosed(window) }
    }
    @objc private func windowFrameDidChange(_ notification: Notification) {
        if let window = notification.object as? NSWindow {
            OpenFileRouter.shared.saveWindowFrame(ifMatching: window)
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        UserDefaults.standard.object(forKey: "quitAfterLastWindow") as? Bool ?? true
    }
    func applicationWillTerminate(_ notification: Notification) {
        OpenFileRouter.shared.saveWindowFrame()
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        OpenFileRouter.shared.receive(urls, source: "AppKit.openURLs")
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        OpenFileRouter.shared.present()
        return false
    }
}

@main @MainActor struct SwiftViewApp: App {
    @NSApplicationDelegateAdaptor(ViewerAppDelegate.self) private var appDelegate
    @StateObject private var router = OpenFileRouter.shared
    @AppStorage("theme") private var theme = "system"

    var body: some Scene {
        WindowGroup(id: "viewer") {
            if #available(macOS 13, *) {
                ViewerWindow(router: router)
                    .modifier(ViewerWindowActions(router: router))
            } else {
                ViewerWindow(router: router)
            }
        }
        .handlesExternalEvents(matching: ["*"])
        .commands { ViewerCommands(model: router.model) }
        Settings {
            PreferencesView()
                .preferredColorScheme(theme == "dark" ? .dark : theme == "light" ? .light : nil)

        }
    }
}

@MainActor
private struct ViewerWindow: View {
    @ObservedObject var router: OpenFileRouter
    @AppStorage("theme") private var theme = "system"
    var inlineToolbar = false

    var body: some View {
        ViewerRootView(model: router.model, inlineToolbar: inlineToolbar)
            .frame(minWidth: 680, minHeight: 460)
            .background(ViewerWindowProbe(router: router))
            .preferredColorScheme(theme == "dark" ? .dark : theme == "light" ? .light : nil)
            .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
            .onOpenURL { router.receive([$0], source: "SwiftUI.onOpenURL") }
    }
}

@available(macOS 13, *)
private struct ViewerWindowActions: ViewModifier {
    let router: OpenFileRouter
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content
            .focusedSceneObject(router.model)
            .onAppear {
                let action = openWindow
                router.requestWindow = { action(id: "viewer") }
            }
    }
}

/// Attach to the exact viewer window, rather than searching arbitrary NSApp.windows.
@MainActor
private struct ViewerWindowProbe: NSViewRepresentable {
    let router: OpenFileRouter
    func makeNSView(context: Context) -> Probe {
        let view = Probe()
        view.router = router
        return view
    }
    func updateNSView(_ nsView: Probe, context: Context) { nsView.router = router }
    final class Probe: NSView {
        weak var router: OpenFileRouter?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                self.router?.attach(window)
            }
        }
    }
}

@MainActor
private struct ViewerCommands: Commands {
    var model: ViewerModel?

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("打开图片或目录…") { model?.chooseImage() }
                .keyboardShortcut("o")
                .disabled(model == nil)
        }
        CommandMenu("浏览") {
            Button("上一张") { model?.previous() }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("下一张") { model?.next() }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("首张") { model?.show(index: 0) }.keyboardShortcut(.home, modifiers: [])
            Button("末张") { if let model { model.show(index: model.items.count - 1) } }.keyboardShortcut(.end, modifiers: [])
            Button("随机") { if let model, let i = model.items.indices.randomElement() { model.show(index: i) } }
            Divider()
            Button("缩略图") { model?.showFilmstrip.toggle() }.keyboardShortcut("t", modifiers: [])
            Button("网格") { model?.showGallery.toggle() }.keyboardShortcut("g", modifiers: [])
            Button("隐藏面板") { model?.hidePanels.toggle() }.keyboardShortcut(.tab, modifiers: [])
            Button("图片信息") { model?.showInfo.toggle() }.keyboardShortcut("i")
            Button("播放 / 暂停") {
                if let model {
                    if model.frames > 1 { model.toggleAnimation() } else { model.toggleSlideshow() }
                }
            }.keyboardShortcut(.space, modifiers: [])
        }
        CommandMenu("图像") {
            Button("适应窗口") { model?.zoomMode = .fit }.keyboardShortcut("0", modifiers: [])
            Button("实际像素") { model?.zoomMode = .actual; model?.refine() }.keyboardShortcut("1", modifiers: [])
            Button("适应宽度") { model?.zoomMode = .width; model?.refine() }.keyboardShortcut("2", modifiers: [])
            Button("适应高度") { model?.zoomMode = .height; model?.refine() }.keyboardShortcut("3", modifiers: [])
            Button("放大") { model?.zoomStep(1) }.keyboardShortcut("+")
            Button("缩小") { model?.zoomStep(-1) }.keyboardShortcut("-")
            Button("左旋转") { model?.rotate(-90) }.keyboardShortcut("l")
            Button("右旋转") { model?.rotate(90) }.keyboardShortcut("r")
            Button("水平翻转") { model?.flipX.toggle() }.keyboardShortcut("h", modifiers: [])
            Button("垂直翻转") { model?.flipY.toggle() }.keyboardShortcut("v", modifiers: [])
            Button("重置") { model?.reset() }
            Button("对比图片…") { model?.chooseComparison() }
        }
        CommandMenu("文件操作") {
            Button("Finder 中显示") { model?.reveal() }.keyboardShortcut("f", modifiers: [.command, .shift])
            Button("复制图片") { model?.copyImage() }
            Button("复制路径") { model?.copyPath() }.keyboardShortcut("c", modifiers: [.command, .shift])
            Button("重命名…") { model?.rename() }
            Button("复制到…") { model?.transfer(move: false) }
            Button("移动到…") { model?.transfer(move: true) }
            Button("移到废纸篓…") { model?.trash() }.keyboardShortcut(.delete, modifiers: .command)
            Divider()
            Button("导出当前显示 PNG…") { model?.export(.png) }
            Button("导出当前显示 JPEG…") { model?.export(.jpeg) }
            Button("导出当前显示 HEIC…") { model?.export(.heic) }
        }
    }
}
