import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers
import ViewerLogic

struct ViewerRootView: View {
    @ObservedObject var model: ViewerModel
    var inlineToolbar = false
    @AppStorage("canvas") private var canvas = "dark"
    @AppStorage("hideControls") private var hideControls = true
    @AppStorage("thumbnailSize") private var thumbnailSize = 76.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pointerNearBottom = false
    @State private var search = ""
    @State private var format = "all"
    @State private var jump = ""
    @State private var comparison: CGImage?
    var body: some View {
        VStack(spacing:0) {
            if inlineToolbar {
                HStack {
                    Spacer()
                    toolbarButtons
                }
                .padding(.horizontal)
                .padding(.vertical, 6)
            }
            HStack(spacing:0) {
                GeometryReader { geometry in
                    ZStack(alignment:.bottom) {
                        if model.showGallery { gallery }
                        else if let image = model.currentImage { ImageSurface(model:model,image:image).contextMenu { imageContextMenu } }
                        else if model.isLoading { ProgressView().frame(maxWidth:.infinity,maxHeight:.infinity) }
                        else { emptyState }
                        if !model.hidePanels && model.currentURL != nil {
                            VStack(spacing:10) {
                                if model.showFilmstrip { filmstrip }
                                if model.frames > 1 { animationControls }
                                bottomControls
                            }
                            .padding(14)
                            .opacity(controlsVisible ? 1 : 0)
                            .allowsHitTesting(controlsVisible)
                            .accessibilityHidden(!controlsVisible)
                            .animation(reduceMotion ? nil : .easeInOut(duration:0.16), value:controlsVisible)
                        }
                    }
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .clipped()
                    .contentShape(Rectangle())
                    .modifier(ViewerHover(height: geometry.size.height) { distance in
                        let revealHeight: CGFloat = model.frames > 1 ? 112 : 68
                        let nearBottom = distance.map { $0 <= revealHeight } ?? false
                        if pointerNearBottom != nearBottom { pointerNearBottom = nearBottom }
                    })
                }
                if model.showCompare && !model.showGallery { comparisonPane }
                if model.showInfo && !model.hidePanels { InspectorView(model:model).frame(width:260).background(.regularMaterial) }
            }
        }
        .background {
            CanvasBackground(style:canvas)
                .ignoresSafeArea(.container, edges:.top)
        }
        .navigationTitle(model.currentURL?.lastPathComponent ?? "Blink")
        .modifier(ViewerToolbarBackground())
        .toolbar {
            ToolbarItemGroup(placement:.automatic) {
                if !inlineToolbar { toolbarButtons }
            }
        }
        .onDrop(of:[UTType.fileURL],isTargeted:nil) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass:URL.self) { url,_ in if let url { DispatchQueue.main.async { model.open(url:url) } } }; return true
        }
        .alert("Blink",isPresented:Binding(get:{model.notice != nil},set:{if !$0 {model.notice = nil}})) { Button("好") { model.notice = nil } } message:{ Text(model.notice ?? "") }
        .onExitCommand { model.showGallery = false; model.showCompare = false; model.hidePanels = false; model.stopSlideshow() }
    }
    @ViewBuilder private var toolbarButtons: some View {
        Button { model.chooseImage() } label:{ Label("打开",systemImage:"folder") }.help("打开图片或目录")
        Button { model.showGallery.toggle() } label:{ Image(systemName:"square.grid.2x2") }.help("网格浏览")
        Button { model.showInfo.toggle() } label:{ Image(systemName:"info.circle") }.help("图片信息")
        Menu {
            Menu("最近打开") {
                if model.recent.isEmpty { Text("暂无记录") }
                ForEach(model.recent, id:\.self) { path in
                    let url = URL(fileURLWithPath: path)
                    Button(url.lastPathComponent) { model.open(url: url) }
                }
            }
            Menu("排序") {
                Picker("排序依据", selection: $model.sortOrder) {
                    ForEach(ImageSortOrder.allCases, id:\.self) { order in
                        Text(sortLabel(order)).tag(order)
                    }
                }.onChange(of: model.sortOrder) { _ in model.refresh() }
                Toggle("升序", isOn: $model.ascending).onChange(of: model.ascending) { _ in model.refresh() }
            }
        } label: { Label("浏览选项", systemImage: "ellipsis.circle") }
    }
    private var controlsVisible: Bool {
        !hideControls || pointerNearBottom || model.showFilmstrip || model.playing || model.slideshow
    }
    @ViewBuilder private var imageContextMenu: some View {
        Button("适应窗口") { model.zoomMode = .fit }
        Button("实际像素") { model.zoomMode = .actual; model.refine() }
        Button("向左旋转") { model.rotate(-90) }
        Button("向右旋转") { model.rotate(90) }
        Divider()
        Button("复制图片") { model.copyImage() }
        Button("复制路径") { model.copyPath() }
        Button("Finder 中显示") { model.reveal() }
        Button("图片信息") { model.showInfo.toggle() }
        Divider()
        Button("移到废纸篓", role: .destructive) { model.trash() }
    }
    private func sortLabel(_ order: ImageSortOrder) -> LocalizedStringKey { switch order { case .name:return "名称"; case .size:return "大小"; case .created:return "创建时间"; case .modified:return "修改时间" } }
    private var emptyState: some View {
        VStack(spacing:14) {
            Image(systemName:model.errorMessage == nil ? "photo.on.rectangle" : "exclamationmark.triangle").font(.system(size:42,weight:.ultraLight)).foregroundStyle(.secondary)
            Text(model.errorMessage == nil ? "打开图片" : "无法显示图片").font(.title3.weight(.medium))
            Text(model.errorMessage ?? "拖入图片或文件夹，使用方向键连续浏览").font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("选择文件…") { model.chooseImage() }
            Text("⌘ O").font(.caption.monospaced()).foregroundStyle(.secondary)
        }.padding(26).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private func icon(_ symbol:String,_ help:String,_ action:@escaping ()->Void) -> some View { Button(action:action) { Image(systemName:symbol).font(.system(size:13,weight:.medium)).frame(width:24,height:24) }.buttonStyle(.plain).help(help) }
    private var bottomControls: some View {
        HStack(spacing:12) {
            icon("chevron.left","上一张") { model.previous() }.disabled(!model.canNavigate)
            Menu { Button("第一张") { model.show(index:0) }; Button("最后一张") { model.show(index:model.items.count-1) }; Button("随机") { if let i=model.items.indices.randomElement(){model.show(index:i)} }; TextField("序号",text:$jump); Button("跳转") { if let i=Int(jump){model.show(index:i-1)} } } label:{ Text(model.positionText).font(.system(size:11,design:.monospaced)) }.menuStyle(.borderlessButton).fixedSize()
            icon("chevron.right","下一张") { model.next() }.disabled(!model.canNavigate)
            Divider().frame(height:18)
            icon("minus.magnifyingglass","缩小") { model.zoomStep(-1) }
            Menu { Button("适应窗口") { model.zoomMode = .fit }; Button("实际像素") { model.zoomMode = .actual; model.refine() }; Button("适应宽度") { model.zoomMode = .width }; Button("适应高度") { model.zoomMode = .height }; ForEach([25,50,100,200,400],id:\.self) { percent in Button("\(percent)%") { model.setCustomZoom(CGFloat(percent)/100) } } } label:{ Text("\(Int(model.zoomRatio*100))%").monospacedDigit().font(.caption) }.menuStyle(.borderlessButton).fixedSize()
            icon("plus.magnifyingglass","放大") { model.zoomStep(1) }
            Divider().frame(height:18)
            icon("rectangle.split.3x1","缩略图") { model.showFilmstrip.toggle() }
            Menu {
                Button("向左旋转") { model.rotate(-90) }
                Button("向右旋转") { model.rotate(90) }
                Button(model.slideshow ? "停止幻灯片" : "播放幻灯片") { model.toggleSlideshow() }
                Divider()
                Button("Finder 中显示") { model.reveal() }
                Button("复制路径") { model.copyPath() }
                Button("复制图片") { model.copyImage() }
                Button("重命名") { model.rename() }
                Button("对比图片") { model.chooseComparison() }
                Button("移到废纸篓",role:.destructive) { model.trash() }
            } label:{ Image(systemName:"ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize().help("更多")
        }.padding(.horizontal,14).padding(.vertical,9).background(.regularMaterial,in:Capsule()).overlay(Capsule().strokeBorder(.primary.opacity(0.08))).shadow(color:.black.opacity(0.12),radius:8,y:3)
    }
    private var animationControls: some View {
        HStack(spacing:12) { icon("backward.frame","上一帧") {model.stepFrame(-1)}; icon(model.playing ? "pause.fill":"play.fill","播放/暂停") {model.toggleAnimation()}; icon("forward.frame","下一帧") {model.stepFrame(1)}; Text("\(model.frameIndex+1) / \(model.frames)").monospacedDigit(); Picker("速度",selection:$model.speed) { ForEach([0.25,0.5,1,2,4],id:\.self){Text("\($0, specifier:"%.2g")×").tag($0)} }.fixedSize(); Button("保存帧") {model.export(.png)} }.font(.caption).padding(8).background(.regularMaterial,in:Capsule())
    }
    private var filmstrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    ForEach(model.items, id: \.url) { item in
                        Button {
                            if let index = model.items.firstIndex(where: { $0.url == item.url }) {
                                model.show(index: index)
                            }
                        } label: {
                            ThumbnailCell(url: item.url, selected: item.url == selectedGalleryURL, size: thumbnailSize)
                        }
                        .buttonStyle(.plain)
                        .id(item.url)
                    }
                }
                .padding(8)
                .background(FilmstripWheelScroll(isEnabled: controlsVisible))
            }
            .frame(height: thumbnailSize + 16)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .task(id: selectedGalleryURL) {
                await Task.yield()
                guard !Task.isCancelled, let url = selectedGalleryURL else { return }
                proxy.scrollTo(url, anchor: .center)
            }
        }
    }
    private var gallery: some View {
        VStack(spacing:8) {
            HStack { TextField("搜索文件名",text:$search).textFieldStyle(.roundedBorder); Picker("格式",selection:$format) {Text("全部").tag("all"); ForEach(Array(Set(model.items.map{$0.url.pathExtension.lowercased()})).sorted(),id:\.self){Text($0.uppercased()).tag($0)} }.fixedSize(); Button("关闭") {model.showGallery=false} }.padding(12)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum:120), spacing:10)], spacing:14) {
                        ForEach(model.items.filter(matchesGalleryFilter), id: \.url) { item in
                            let selected = item.url == selectedGalleryURL
                            Button {
                                guard let index = model.items.firstIndex(where: { $0.url == item.url }) else { return }
                                if index != model.currentIndex || model.currentURL == nil {
                                    model.show(index: index)
                                }
                                model.showGallery = false
                            } label: {
                                VStack {
                                    ThumbnailCell(url: item.url, selected: selected, size: 110)
                                    Text(item.name).lineLimit(1).font(.caption)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .id(item.url)
                        }
                    }.padding(12)
                }
                .task(id: selectedGalleryURL) {
                    guard let url = selectedGalleryURL,
                          let item = model.items.first(where: { $0.url == url }) else { return }
                    if !matchesGalleryFilter(item) {
                        search = ""
                        format = "all"
                    }
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    proxy.scrollTo(url, anchor: .center)
                }
            }
        }.background(.regularMaterial)
    }
    private var selectedGalleryURL: URL? {
        model.items.indices.contains(model.currentIndex) ? model.items[model.currentIndex].url : nil
    }
    private func matchesGalleryFilter(_ item: ImageItem) -> Bool {
        (search.isEmpty || item.name.localizedCaseInsensitiveContains(search)) &&
            (format == "all" || item.url.pathExtension.lowercased() == format)
    }
    private var comparisonPane: some View {
        VStack { HStack { Text(model.compareURL?.lastPathComponent ?? "对比").lineLimit(1); Spacer(); Button {model.showCompare=false} label:{Image(systemName:"xmark.circle")} }.padding(10); if let comparison {Image(decorative:comparison,scale:1).resizable().aspectRatio(contentMode:.fit)} else {ProgressView()}; Spacer() }.frame(maxWidth:.infinity,maxHeight:.infinity).background(CanvasBackground(style:canvas)).task(id:model.compareURL) { comparison=nil; if let url=model.compareURL {comparison=await ImagePipeline.shared.load(url,limit:4096)?.image} }
    }
}

private struct ViewerToolbarBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 13, *) {
            content.toolbarBackground(.hidden, for: .windowToolbar)
        } else {
            content
        }
    }
}

private struct ViewerHover: ViewModifier {
    let height: CGFloat
    let onDistanceFromBottom: (CGFloat?) -> Void

    func body(content: Content) -> some View {
        if #available(macOS 13, *) {
            content.onContinuousHover { phase in
                switch phase {
                case .active(let point): onDistanceFromBottom(height - point.y)
                case .ended: onDistanceFromBottom(nil)
                }
            }
        } else {
            content.background(PointerTrackingView(onDistanceFromBottom: onDistanceFromBottom))
        }
    }
}

private struct FilmstripWheelScroll: NSViewRepresentable {
    let isEnabled: Bool

    func makeNSView(context: Context) -> WheelView { WheelView() }

    func updateNSView(_ view: WheelView, context: Context) {
        view.isEnabled = isEnabled
    }

    final class WheelView: NSView {
        var isEnabled = false
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, self.scrollHorizontally(using: event) else { return event }
                return nil
            }
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }

        private func scrollHorizontally(using event: NSEvent) -> Bool {
            guard let window, event.window === window,
                  abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) else { return false }
            let step: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 12
            return scrollHorizontally(by: -event.scrollingDeltaY * step, at: event.locationInWindow)
        }

        func scrollHorizontally(by distance: CGFloat, at windowPoint: NSPoint) -> Bool {
            guard isEnabled, let scroll = enclosingScrollView else { return false }
            let clip = scroll.contentView
            let point = clip.convert(windowPoint, from: nil)
            guard clip.bounds.contains(point), let document = scroll.documentView,
                  document.frame.width > clip.bounds.width else { return false }

            var bounds = clip.bounds
            bounds.origin.x += distance
            clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
            scroll.reflectScrolledClipView(clip)
            return true
        }
    }
}

private struct PointerTrackingView: NSViewRepresentable {
    let onDistanceFromBottom: (CGFloat?) -> Void

    func makeNSView(context: Context) -> TrackingView { TrackingView() }

    func updateNSView(_ view: TrackingView, context: Context) {
        view.onDistanceFromBottom = onDistanceFromBottom
    }

    final class TrackingView: NSView {
        var onDistanceFromBottom: ((CGFloat?) -> Void)?
        private var pointerArea: NSTrackingArea?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let pointerArea { removeTrackingArea(pointerArea) }
            let area = NSTrackingArea(
                rect: .zero,
                options: [.activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            pointerArea = area
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
        override func mouseMoved(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            onDistanceFromBottom?(point.y - bounds.minY)
        }
        override func mouseExited(with event: NSEvent) { onDistanceFromBottom?(nil) }
    }
}
struct CanvasBackground: View {
    let style:String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        switch style {
        case "checker":
            Canvas { context, size in
                let step: CGFloat = 16
                for y in 0..<Int(ceil(size.height / step)) {
                    for x in 0..<Int(ceil(size.width / step)) {
                        let rect = CGRect(x: CGFloat(x) * step, y: CGFloat(y) * step, width: step, height: step)
                        context.fill(Path(rect), with: .color(Color(white: (x + y).isMultiple(of: 2) ? 0.60 : 0.78)))
                    }
                }
            }
        case "white":
            Color.white
        case "black":
            Color.black
        default:
            Color(white: colorScheme == .dark ? 0.14 : 0.90)
        }
    }
}
struct ThumbnailCell: View {
    let url:URL; let selected:Bool; let size:Double
    @State private var image:CGImage?
    var body:some View { ZStack { RoundedRectangle(cornerRadius:6).fill(.primary.opacity(0.06)); if let image {Image(decorative:image,scale:1).resizable().aspectRatio(contentMode:.fit).padding(3)} else {Image(systemName:"photo").foregroundStyle(.secondary)} }.frame(width:size,height:size).clipShape(RoundedRectangle(cornerRadius:6)).overlay(RoundedRectangle(cornerRadius:6).strokeBorder(selected ? Color.accentColor:.clear,lineWidth:2)).task(id:url){image=nil; let value=await ImagePipeline.thumbnails.thumbnail(url); if !Task.isCancelled {image=value} } }
}
