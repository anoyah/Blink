import SwiftUI
import AppKit

private enum AppLanguage: String {
    case system
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    private static let defaultsKey = "AppleLanguages"

    static var saved: Self {
        guard let identifier = Bundle.main.bundleIdentifier,
              let languages = UserDefaults.standard.persistentDomain(forName: identifier)?[defaultsKey] as? [String],
              let language = languages.first else { return .system }
        return Self(rawValue: language) ?? .system
    }

    func save() {
        if self == .system {
            UserDefaults.standard.removeObject(forKey: Self.defaultsKey)
        } else {
            UserDefaults.standard.set([rawValue], forKey: Self.defaultsKey)
        }
    }
}

struct PreferencesView: View {
    private static let launchLanguage = AppLanguage.saved

    @AppStorage("theme") private var theme = "system"
    @AppStorage("canvas") private var canvas = "dark"
    @AppStorage("wraps") private var wraps = true
    @AppStorage("keepZoom") private var keepZoom = false
    @AppStorage("autoPlay") private var autoPlay = true
    @AppStorage("interval") private var interval = 3.0
    @AppStorage("cacheMB") private var cacheMB = 128
    @AppStorage("hideControls") private var hideControls = true
    @AppStorage("thumbnailSize") private var thumbnailSize = 76.0
    @AppStorage("confirmTrash") private var confirmTrash = true
    @AppStorage("prefetch") private var prefetch = true
    @AppStorage("quitAfterLastWindow") private var quitAfterLastWindow = true
    @AppStorage("autoFitWindow") private var autoFitWindow = false
    @AppStorage("wheelBehavior") private var wheelBehavior = "zoom"
    @AppStorage("wheelSensitivity") private var wheelSensitivity = 1.0
    @State private var language = AppLanguage.saved
    @State private var performanceStatus: LocalizedStringKey?
    @State private var clearingCache = false

    var body: some View {
        TabView {
            appearance.tabItem { Label("外观", systemImage: "paintbrush") }
            browsing.tabItem { Label("浏览", systemImage: "photo") }
            interaction.tabItem { Label("交互", systemImage: "cursorarrow.motionlines") }
            performance.tabItem { Label("性能", systemImage: "speedometer") }
            SettingsPane { DefaultViewerSettings() }
                .tabItem { Label("文件关联", systemImage: "link") }
            about.tabItem { Label("关于", systemImage: "info.circle") }
        }
        .frame(width: 520, height: 320)
    }

    private var appearance: some View {
        SettingsPane {
            SettingsGroup("显示") {
                settingRow("语言") {
                    Picker("语言", selection: $language) {
                        Text("跟随系统").tag(AppLanguage.system)
                        Text(verbatim: "简体中文").tag(AppLanguage.simplifiedChinese)
                        Text(verbatim: "English").tag(AppLanguage.english)
                    }
                    .labelsHidden()
                    .fixedSize()
                    .onChange(of: language) { $0.save() }
                }
                if language != Self.launchLanguage {
                    Text("退出并重新打开 Blink 后，语言更改才会生效。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                settingRow("主题") {
                    Picker("主题", selection: $theme) {
                        Text("跟随系统").tag("system")
                        Text("浅色").tag("light")
                        Text("深色").tag("dark")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                settingRow("画布") {
                    CanvasBackground(style: canvas)
                        .frame(width: 24, height: 16)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.primary.opacity(0.16)))
                        .accessibilityHidden(true)
                    Picker("画布", selection: $canvas) {
                        Text("中性灰").tag("dark")
                        Text("黑色").tag("black")
                        Text("白色").tag("white")
                        Text("棋盘格").tag("checker")
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            Divider()
            SettingsGroup("查看窗口") {
                toggleRow("自动隐藏底部工具栏", isOn: $hideControls)
                toggleRow("打开图片时自适应窗口大小", isOn: $autoFitWindow)
                sliderRow("缩略图大小", value: $thumbnailSize, range: 56...120, step: 4) {
                    Text("\(Int(thumbnailSize)) px")
                }
            }
        }
    }

    private var browsing: some View {
        SettingsPane {
            SettingsGroup("图片切换") {
                toggleRow("循环浏览", isOn: $wraps)
                toggleRow("切换图片时保持缩放", isOn: $keepZoom)
            }
            Divider()
            SettingsGroup("播放") {
                toggleRow("自动播放动态图片", isOn: $autoPlay)
                sliderRow("幻灯片间隔", value: $interval, range: 1...20, step: 1) {
                    Text("\(Int(interval)) 秒")
                }
            }
            Divider()
            SettingsGroup("窗口与文件") {
                toggleRow("关闭最后一个窗口时退出软件", isOn: $quitAfterLastWindow)
                toggleRow("移到废纸篓前确认", isOn: $confirmTrash)
            }
        }
    }

    private var interaction: some View {
        SettingsPane {
            SettingsGroup("鼠标与触控板") {
                settingRow("鼠标滚轮") {
                    Picker("鼠标滚轮", selection: $wheelBehavior) {
                        Text("缩放图片").tag("zoom")
                        Text("切换图片").tag("browse")
                        Text("平移图片").tag("pan")
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                sliderRow("缩放灵敏度", value: $wheelSensitivity, range: 0.5...2, step: 0.1) {
                    Text("\(wheelSensitivity, specifier: "%.1f")×")
                }
                Text("Option + 滚轮始终缩放；触控板捏合不受影响。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var performance: some View {
        SettingsPane {
            SettingsGroup("缓存与预加载") {
                settingRow("图片缓存预算") {
                    Picker("图片缓存预算", selection: $cacheMB) {
                        ForEach([64, 128, 256, 512], id: \.self) { Text("\($0) MB").tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                toggleRow("预加载相邻图片", isOn: $prefetch)
                settingRow("磁盘预览与缩略图") {
                    Button("清除缓存") {
                        clearingCache = true
                        performanceStatus = "正在清除缓存…"
                        Task { @MainActor in
                            await ImagePipeline.thumbnails.clearDiskCache()
                            clearingCache = false
                            performanceStatus = "缓存清理完成"
                        }
                    }
                    .disabled(clearingCache)
                    .accessibilityLabel("清除磁盘预览与缩略图缓存")
                }
            }
            Divider()
            SettingsGroup("诊断") {
                Button("复制性能统计") {
                    NSPasteboard.general.clearContents()
                    if NSPasteboard.general.setString(PerformanceStats.shared.report(), forType: .string) {
                        performanceStatus = "性能统计已复制"
                    } else {
                        performanceStatus = "无法复制性能统计"
                    }
                }
            }
            if let performanceStatus {
                Text(performanceStatus)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var about: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
                .accessibilityHidden(true)
            Text("Blink").font(.title2.weight(.semibold))
            if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                Text("版本 \(version)").foregroundStyle(.secondary)
            }
            Text("macOS 12.7+").font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func settingRow<Control: View>(
        _ title: LocalizedStringKey,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(spacing: 10) {
            Text(title).accessibilityHidden(true)
            Spacer(minLength: 12)
            control()
        }
        .frame(minHeight: 24)
    }

    private func toggleRow(_ title: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        settingRow(title) {
            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .fixedSize()
        }
    }

    private func sliderRow(
        _ title: LocalizedStringKey,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        readout: () -> Text
    ) -> some View {
        settingRow(title) {
            Slider(value: value, in: range, step: step) { Text(title) }
                .labelsHidden()
                .frame(width: 168)
                .accessibilityValue(readout())
            readout()
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }
}

private struct SettingsPane<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
        }
    }
}

struct SettingsGroup<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}
