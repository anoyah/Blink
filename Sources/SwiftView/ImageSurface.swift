import SwiftUI
import AppKit
import CoreGraphics
import QuartzCore
import ViewerLogic

struct ImageSurface: NSViewRepresentable {
    @ObservedObject var model: ViewerModel
    let image: CGImage
    func makeNSView(context:Context) -> SurfaceView { SurfaceView(frame:.zero) }
    func updateNSView(_ view:SurfaceView, context:Context) {
        view.update(image:image, model:model)
    }
}
final class SurfaceView: NSView {
    private weak var model: ViewerModel?
    private var bitmap: CGImage?
    private let photoLayer = CALayer()
    private var qualityTask: DispatchWorkItem?
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        photoLayer.contentsGravity = .resize
        photoLayer.minificationFilter = .trilinear
        photoLayer.magnificationFilter = .linear
        layer?.addSublayer(photoLayer)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) unsupported") }
    private func interactiveQuality() {
        qualityTask?.cancel()
        photoLayer.minificationFilter = .linear
        let task = DispatchWorkItem { [weak self] in self?.photoLayer.minificationFilter = .trilinear }
        qualityTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: task)
    }
    private var scrollAccumulator: CGFloat = 0
    private var lastScrollTime: TimeInterval = 0
    private var currentURL: URL?
    private var pan = CGPoint.zero
    private var lastMode: ZoomMode = .fit
    private var lastRotation: Double = 0
    private var ratio: CGFloat = 1
    private var holdTask: DispatchWorkItem?
    private var holdPreviewTask: Task<Void, Never>?
    private var holdPreview: CGImage?
    private var holdPoint: CGPoint?
    private var holdPan = CGPoint.zero
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    func update(image:CGImage,model:ViewerModel) {
        if model.isLoading || currentURL != model.currentURL || lastMode != model.zoomMode || lastRotation != model.rotation {
            cancelHold()
        }
        if currentURL != model.currentURL || lastRotation != model.rotation || (lastMode != model.zoomMode && model.zoomMode == .fit) {pan = .zero}
        currentURL=model.currentURL; lastMode=model.zoomMode; lastRotation=model.rotation; self.model=model
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if bitmap !== image {
            bitmap = image
            if let holdPreview, max(image.width, image.height) >= max(holdPreview.width, holdPreview.height) {
                releaseHoldPreview()
            } else if holdPreview == nil {
                photoLayer.contents = image
            }
        }
        updateLayerGeometry()
        CATransaction.commit()
        if window != nil { model.imageSubmittedToSurface() }
        resizeForNewSession(model)
    }
    private func resizeForNewSession(_ model: ViewerModel) {
        guard let window, model.originalWidth > 0, model.originalHeight > 0, model.claimWindowSizing() else { return }
        guard UserDefaults.standard.bool(forKey: "autoFitWindow"), !window.styleMask.contains(.fullScreen), !window.isZoomed, !model.showInfo, !model.showCompare else { return }
        let session = model.openSession
        DispatchQueue.main.async { [weak self, weak window, weak model] in
            guard let self, let window, let model, self.window === window, model.openSession == session, !window.styleMask.contains(.fullScreen), !window.isZoomed, let screen = window.screen ?? NSScreen.main else { return }
            let visible = screen.visibleFrame.insetBy(dx: 16, dy: 16)
            let overhead = max(0, window.frame.height - window.contentLayoutRect.height)
            let size = WindowSizing.content(imageWidth: Double(model.originalWidth), imageHeight: Double(model.originalHeight), backingScale: Double(window.backingScaleFactor), maxWidth: Double(visible.width), maxHeight: Double(max(1, visible.height - overhead)))
            let old = window.frame
            var frame = CGRect(x: old.midX - size.width / 2, y: old.midY - (size.height + overhead) / 2, width: size.width, height: size.height + overhead)
            frame.origin.x = max(visible.minX, min(frame.minX, visible.maxX - frame.width))
            frame.origin.y = max(visible.minY, min(frame.minY, visible.maxY - frame.height))
            window.setFrame(frame, display: true, animate: false)
        }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        guard let window else {
            cancelHold()
            updateLayerGeometry()
            return
        }
        NotificationCenter.default.addObserver(self, selector: #selector(windowLostFocus), name: NSWindow.didResignKeyNotification, object: window)
        guard let model else { return }
        if bitmap != nil { model.imageSubmittedToSurface() }
        resizeForNewSession(model)
    }
    @objc private func windowLostFocus() { endHold() }
    override func layout() { super.layout(); updateLayerGeometry() }
    private func dimensions(_ model:ViewerModel) -> (CGFloat,CGFloat,CGFloat) {
        let scale = window?.backingScaleFactor ?? 1
        let w=CGFloat(max(1,model.originalWidth))/scale, h=CGFloat(max(1,model.originalHeight))/scale
        let swapped = Int(abs(model.rotation.rounded())) % 180 == 90
        let rw=swapped ? h:w, rh=swapped ? w:h
        let x=max(1,bounds.width-24)/rw, y=max(1,bounds.height-24)/rh
        let zoom:CGFloat
        switch model.zoomMode {case .fit:zoom=min(x,y);case .actual:zoom=1;case .width:zoom=x;case .height:zoom=y;case .custom(let v):zoom=v}
        return (w,h,zoom)
    }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); updateLayerGeometry() }
    private func updateLayerGeometry() {
        guard let model, bitmap != nil else { return }
        let (w,h,z) = dimensions(model); ratio = z
        if [.fit,.width,.height].contains(model.zoomMode), abs(model.fitRatio-z)>0.001 {
            DispatchQueue.main.async { [weak self, weak model] in
                guard let self, let model, self.model === model, [.fit,.width,.height].contains(model.zoomMode) else { return }
                let (_,_,latest) = self.dimensions(model)
                guard abs(model.fitRatio-latest)>0.001 else { return }
                model.fitRatio=latest; model.refine()
            }
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let displayZoom = holdPoint == nil ? z : max(z, min(16, z * 2))
        let displayPan = holdPoint.map { anchoredPan(at: $0, scale: displayZoom / z) } ?? pan
        photoLayer.bounds = CGRect(x:0,y:0,width:w*displayZoom,height:h*displayZoom)
        photoLayer.position = CGPoint(x: bounds.midX + displayPan.x + holdPan.x,
                                      y: bounds.midY + displayPan.y + holdPan.y)
        photoLayer.contentsScale = window?.backingScaleFactor ?? 1
        photoLayer.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(model.rotation) * .pi/180).scaledBy(x:model.flipX ? -1:1,y:model.flipY ? -1:1))
        CATransaction.commit()
    }
    override func mouseDown(with event:NSEvent) {
        window?.makeFirstResponder(self)
        if event.clickCount == 1 {
            beginHold(at: convert(event.locationInWindow, from: nil))
            return
        }
        cancelHold()
        guard event.clickCount == 2, let model else { return }
        if model.zoomMode == .fit {
            let point = convert(event.locationInWindow, from: nil)
            let target = ratio < 1 ? 1 : min(16, ratio * 2)
            guard target > ratio else { return }
            pan = anchoredPan(at: point, scale: target / max(ratio, 0.0001))
            if target == 1 {
                model.zoomMode = .actual
                model.refine()
            } else {
                model.setCustomZoom(target)
            }
        } else {
            pan = .zero
            model.zoomMode = .fit
            updateLayerGeometry()
        }
    }
    private func beginHold(at point: CGPoint) {
        holdTask?.cancel()
        guard photoLayer.frame.contains(point) else { return }
        let task = DispatchWorkItem { [weak self] in
            guard let self, self.window?.isKeyWindow == true, self.model?.isLoading == false,
                  self.ratio < 16 else { return }
            self.animateHold(to: point)
            self.loadHoldPreview()
        }
        holdTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: task)
    }

    override func mouseUp(with event: NSEvent) { endHold() }

    private func loadHoldPreview() {
        holdPreviewTask?.cancel()
        holdPreviewTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled, let model = self?.model else { return }
            let zoom = min(16, (self?.ratio ?? 1) * 2)
            guard let image = await model.holdPreview(forZoom: zoom),
                  !Task.isCancelled, let self, self.holdPoint != nil, let bitmap = self.bitmap,
                  max(image.width, image.height) > max(bitmap.width, bitmap.height) else { return }
            self.holdPreview = image
            self.setDisplayedBitmap(image)
            PerformanceStats.shared.record("hold_preview_bytes", value: Double(image.bytesPerRow * image.height))
        }
    }

    private func setDisplayedBitmap(_ image: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        photoLayer.contents = image
        CATransaction.commit()
    }

    private func releaseHoldPreview() {
        guard holdPreview != nil else { return }
        holdPreview = nil
        setDisplayedBitmap(bitmap)
        PerformanceStats.shared.record("hold_preview_released")
    }

    private func endHold() {
        holdTask?.cancel()
        holdTask = nil
        holdPreviewTask?.cancel()
        holdPreviewTask = nil
        if holdPoint != nil { animateHold(to: nil) }
        releaseHoldPreview()
    }

    private func cancelHold() {
        holdTask?.cancel()
        holdTask = nil
        holdPreviewTask?.cancel()
        holdPreviewTask = nil
        releaseHoldPreview()
        holdPoint = nil
        holdPan = .zero
        photoLayer.removeAnimation(forKey: "holdZoom")
    }

    private func animateHold(to point: CGPoint?) {
        let visibleLayer = photoLayer.presentation() ?? photoLayer
        let visibleBounds = visibleLayer.bounds
        let visiblePosition = visibleLayer.position
        holdPoint = point
        holdPan = .zero
        updateLayerGeometry()
        photoLayer.removeAnimation(forKey: "holdZoom")
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }

        let boundsAnimation = CABasicAnimation(keyPath: "bounds")
        boundsAnimation.fromValue = NSValue(rect: visibleBounds)
        boundsAnimation.toValue = NSValue(rect: photoLayer.bounds)
        boundsAnimation.duration = 0.2
        let positionAnimation = CABasicAnimation(keyPath: "position")
        positionAnimation.isAdditive = true
        positionAnimation.fromValue = NSValue(point: CGPoint(x: visiblePosition.x - photoLayer.position.x,
                                                             y: visiblePosition.y - photoLayer.position.y))
        positionAnimation.toValue = NSValue(point: .zero)
        positionAnimation.duration = 0.2
        let animation = CAAnimationGroup()
        animation.animations = [boundsAnimation, positionAnimation]
        animation.duration = 0.2
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        photoLayer.add(animation, forKey: "holdZoom")
    }

    override func mouseDragged(with event:NSEvent) {
        if holdPoint != nil {
            holdPan.x += event.deltaX
            holdPan.y += event.deltaY
            interactiveQuality()
            updateLayerGeometry()
            return
        }
        cancelHold()
        pan.x += event.deltaX; pan.y += event.deltaY; interactiveQuality(); updateLayerGeometry()
    }
    private func zoom(_ factor:CGFloat, event:NSEvent) {
        cancelHold()
        guard let model else{return}; let next=min(16,max(0.05,ratio*factor)); let point=convert(event.locationInWindow,from:nil); pan = anchoredPan(at: point, scale: next / max(ratio, 0.0001)); ratio = next; model.setCustomZoom(next); interactiveQuality(); updateLayerGeometry()
    }
    private func anchoredPan(at point: CGPoint, scale: CGFloat) -> CGPoint {
        CGPoint(x: pan.x + (point.x - bounds.midX - pan.x) * (1 - scale),
                y: pan.y + (point.y - bounds.midY - pan.y) * (1 - scale))
    }
    override func scrollWheel(with event:NSEvent) {
        guard let model else { return }
        let defaults = UserDefaults.standard
        let behavior = defaults.string(forKey: "wheelBehavior") ?? "zoom"
        let delta = event.scrollingDeltaY
        if behavior == "pan" && !event.modifierFlags.contains(.option) {
            cancelHold()
            pan.x += event.scrollingDeltaX; pan.y += delta; interactiveQuality(); updateLayerGeometry(); return
        }
        if behavior == "browse" && !event.modifierFlags.contains(.option) {
            guard event.momentumPhase.isEmpty else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastScrollTime > 0.35 { scrollAccumulator = 0 }
            lastScrollTime = now; scrollAccumulator += delta
            if abs(scrollAccumulator) >= (event.hasPreciseScrollingDeltas ? 60 : 3) {
                if scrollAccumulator > 0 { model.previous() } else { model.next() }
                scrollAccumulator = 0
            }
            return
        }
        let sensitivity = defaults.object(forKey: "wheelSensitivity") as? Double ?? 1
        if delta != 0 { zoom(exp(max(-1,min(1,delta * 0.025 * CGFloat(sensitivity)))),event:event) }
    }
    override func magnify(with event:NSEvent) {zoom(max(0.1,1+event.magnification),event:event)}
    override func keyDown(with event:NSEvent) { switch event.keyCode {case 123:model?.previous();case 124:model?.next();default:super.keyDown(with:event)} }
}
