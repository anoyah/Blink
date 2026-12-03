# Blink

Blink 是一款原生 macOS 图片查看器，适合快速翻阅文件夹、查看大图细节和播放动图。Blink is a native macOS image viewer for browsing folders, inspecting images, and playing animations.

**系统要求** · macOS 12.7 或更新版本，支持 Apple Silicon 和 Intel。

## 功能

- 用方向键翻页，通过缩略图栏或网格定位图片。
- 缩放、平移、旋转和翻转图片，支持双图对比和 EXIF 查看。
- 播放 GIF、APNG 和幻灯片，支持逐帧查看及导出当前帧。
- 从 Finder、拖放或文件选择器打开图片，也可以在设置中请求将 Blink 设为默认查看器。

JPEG、PNG、HEIC、WebP 和 RAW 等格式的解码能力随 macOS 版本而异。

## 安装

GitHub Release 发布后，在仓库的 **Releases** 页面下载 `Blink-<版本>.dmg`，打开后将 **Blink.app** 拖入「应用程序」。也可以从源码构建。

当前本地 DMG 使用 ad-hoc 签名，未经过 Apple 公证。分发包的签名和公证状态以 Release 说明为准。

## 从源码构建

需要安装带 Swift 6 工具链的 Xcode 16 或更新版本。应用没有第三方 Swift Package 依赖。

```bash
make build   # 构建 dist/Blink.app
make run     # 构建并打开 Blink
make test    # 运行 ViewerLogic 核心测试
make check   # 运行核心测试并构建 Debug 应用
make dmg     # 生成 dist/Blink-<版本>.dmg
```

在 Xcode 中打开 `SwiftView.xcodeproj`，选择 **SwiftView → My Mac**，按 **⌘R** 运行。Linux 可运行 `swift test --package-path CorePackage` 验证核心逻辑。

## 开发与反馈

遇到问题可以在 GitHub Issues 报告，附上 Blink 版本、macOS 版本、芯片类型和复现步骤。若问题与图片相关，请提供可公开分享的样本。

- [项目结构](Docs/Architecture.md)
- [Xcode 开发指引](Docs/Xcode.md)
- [验收清单](Docs/Testing.md)
- [发布流程](Docs/Releasing.md)
- [更新记录](Docs/CHANGELOG.md)

## 许可证

项目采用 [MIT 许可证](LICENSE)。
