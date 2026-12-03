# 更新记录

## 2.3.0

- 应用更名为 Blink，最低部署版本为 macOS 12.7。
- 设置页按用途分组，新增画布预览、滑块数值和操作反馈。
- 支持打开图片时按图像尺寸调整窗口，并恢复上次使用的窗口位置和尺寸。
- 鼠标滚轮可用于缩放、切换图片或平移。画布右键菜单提供常用图片操作。

## 2.0.0 Performance Preview

Based on 1.2.1. Existing viewer UI, commands and quit preference retained; new association settings tab and performance statistics copy action.

- CALayer-backed image rendering; geometry transforms and interaction interpolation; Retina layout.
- Dynamic initial preview size, deferred initial directory scan/watcher, bounded directional prefetch, cancellation-aware priority lane waiters, larger cached decode reuse, cache lookup before lane acquisition.
- SQLite thumbnail index, bounded asynchronous encoding/write queue, JPEG for opaque bitmaps and PNG otherwise, access-time eviction (256 MiB threshold, 192 MiB target).
- Separate per-selection animated ImageIO source and six-frame/16 MiB FIFO cache, monotonic playback timing and inactive-app pause.
- Default viewer requests for eight common types and status lookup; system may request consent.
- Selection/decode timing and cache hit/miss counters, existing signposts; core report script and 11 core tests including actual 10,000-entry directory and 100,000 navigation steps.

## Limits / pending
- macOS SDK build, runtime and UI regression tests not executed here. Swift frontend parse only for app.
- Existing DispatchSource watcher and 60-second reconciliation retained; FSEvents not implemented. Finder window reuse routing unchanged.
- Cache budgets remain soft and separate for main/thumbnail/animation caches, not a strict global process cap. No true region decode or Metal backend. Existing 8192px limit remains.
- Timing measures selection through model update, not process launch to screen presentation. No automated GUI cold-start, real image flip stress or peak RSS measurement of viewer. Core report includes test process resource usage on macOS only.
- Thumbnail SQLite index has no crash reconciliation; old v2 cache files are removed only when clearing cache. Disk budget covers indexed v3 entries only.
- ImageIO active calls cannot be interrupted; queued lane waiters can cancel. No full cross-lane priority promotion or guarantee of GPU performance.
- Animation cache is per selection FIFO, not globally budgeted; inactive app pause is polling, not visibility-based. Format decoding/animation compositing depends on OS.

## 2.1.0 Preview
- FSEvents with directory-source fallback; filter to immediate folder and rescan events.
- Invalidate stale image generations when changing folders, recompute deferred fit geometry.
- Recover missing/orphan thumbnail index entries at database open; validate cache paths.
- Add cache hit rate, mean/max timing and process peak RSS reporting.
- Add standalone ImageIO codec benchmark with generated JPEG or supplied images.
- Preserve UI and existing system integration. No new third-party dependencies.
- Linux core regression: 11 tests passed. macOS full build, real codec benchmark and runtime validation pending. SQLite corruption recovery, GUI launch and true region decoding remain pending.


## 2.1.1
- Fix Swift property-wrapper declarations by separating multi-variable `@Published` properties.
- Rename custom `SortOrder` to `ImageSortOrder` to avoid Foundation name ambiguity.


## 2.1.2 compile fix

Convert AppKit CGFloat window dimensions and backing scale explicitly to Double before calling DecodePolicy.previewLimit. This resolves the reported CGFloat? to Double? type mismatch without changing the decode sizing policy.

## 2.1.3 — Finder 打开事件与窗口复用修复

- 将 Finder 文档打开事件集中交由 `NSApplicationDelegate.application(_:openFiles:)` 处理。
- 增加 `OpenFileRouter`，解决文件事件早于 SwiftUI 首窗口创建时丢失的问题。
- Finder 再次打开文件时优先复用已存在的 ViewerModel，不再仅依赖 `WindowGroup.onOpenURL` 创建空白窗口。
- 应用重新激活时恢复现有可见窗口。
- 完善常见图片 UTType 的 Info.plist 声明；默认应用仍需用户在系统中明确授权/设置。


### 2.1.4 — 单窗口 Finder 打开修复
- 默认浏览窗口由 `WindowGroup` 改为固定 ID 的 `Window` 场景，避免 Finder 打开文件时自动创建额外空白浏览窗口。
- 同时实现 `application(_:openFile:)` 与 `application(_:openFiles:)`，兼容 LaunchServices 单文件和批量文件打开回调。
- 文件事件先于窗口模型初始化到达时暂存，模型注册后再交付。
- 默认双击图片复用当前浏览窗口；保留最后窗口关闭退出设置。
- 此版本以单窗口作为默认浏览模式；显式多窗口能力暂不提供，后续可通过独立“新建窗口”命令重新加入。

## 2.1.5 — Xcode 导入与 SwiftUI/AppKit 编译修复

- 补齐 SwiftViewApp.swift 的 Foundation、AppKit、SwiftUI、UniformTypeIdentifiers 导入。
- ViewerWindow 显式标注为 @MainActor，匹配 ViewerModel 的主线程隔离要求。
- 保留 2.1.4 的单窗口 Scene 与 Finder 文件打开路由。

## 2.1.7 — Launch and Finder routing stabilization
- Retain WindowGroup for macOS 13 startup; share exactly one browser model and disable the implicit New Window command.
- Route AppKit open URLs and SwiftUI onOpenURL through one gate; deduplicate nearby cross-callback deliveries.
- Attach to the actual browser NSWindow; reject extra browser windows, disable its restoration, and explicitly activate the application for Xcode runs.
- Stop browser tasks when the primary window closes. Preserve the default quit-after-last-window preference.
- Remove `open -n` from make run. Keep the app bundle identifier stable; request single-instance behavior in its Info.plist.
- Add lifecycle logging and two portable routing tests. No image engine or UI redesign.
- macOS SDK compilation and window/Finder behavior remain unverified in this Linux environment.

## 2.2.0
- Native Xcode macOS application target and shared scheme; local ViewerLogic package.
- Preserve bundle identity and document types via Config/Info.plist.
- Xcode-based build scripts, core test commands and optional --open-image debug launch argument.
- Existing window router and UI retained; macOS verification pending.

## 2.3.0
- 新增可选的 Retina 感知窗口尺寸自适应及窗口位置恢复。
- 新增滚轮模式、灵敏度设置及画布右键菜单。
- 新增窗口尺寸策略测试，保留 2.2.0 Xcode 工程和现有解码缓存模块。
