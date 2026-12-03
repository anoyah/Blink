# Blink

[English](README.md)

Blink 是一款原生 macOS 图片查看器，适合快速翻阅文件夹、查看图片细节和播放动图。

**系统要求** · macOS 12.7 或更新版本，支持 Apple Silicon 和 Intel。

## 功能

- 用方向键浏览图片，或通过缩略图栏和网格跳转到指定图片。
- 缩放、平移、旋转和翻转图片，支持并排对比和查看 EXIF 信息。
- 播放 GIF、APNG 和幻灯片，支持逐帧浏览动图及导出当前帧。
- 通过 Finder、拖放或文件选择器打开图片，也可在设置中请求将 Blink 设为默认图片查看器。

JPEG、PNG、HEIC、WebP 和 RAW 等格式的解码能力随 macOS 版本而异。

## 安装

前往仓库的 **Releases** 页面下载已发布的 `Blink-<版本>.dmg`，打开磁盘映像后将 **Blink.app** 拖入「应用程序」。也可以从源码构建。

本地构建使用 ad-hoc 签名，未经过 Apple 公证。分发包的签名与公证状态以对应版本的发布说明为准。

## 从源码构建

需要 Xcode 16 或更新版本及 Swift 6 工具链。Blink 没有第三方 Swift Package 依赖。

```bash
make build   # 构建 dist/Blink.app
make run     # 构建并启动 Blink
make test    # 运行 ViewerLogic 测试
make check   # 运行核心测试并构建 Debug 应用
make dmg     # 生成 dist/Blink-<版本>.dmg
```

在 Xcode 中打开 `SwiftView.xcodeproj`，选择 **SwiftView → My Mac**，按 **⌘R** 运行。在 Linux 上可运行 `swift test --package-path CorePackage` 验证核心逻辑。

## 开发与反馈

请在 GitHub Issues 中报告问题，并附上 Blink 版本、macOS 版本、芯片类型和复现步骤。如果问题由特定图片触发，请附上可公开分享的样本。

- [项目结构](Docs/Architecture.md)
- [Xcode 开发指引](Docs/Xcode.md)
- [验收清单](Docs/Testing.md)
- [发布流程](Docs/Releasing.md)
- [更新记录](Docs/CHANGELOG.md)

## 许可证

Blink 采用 [MIT 许可证](LICENSE)。
