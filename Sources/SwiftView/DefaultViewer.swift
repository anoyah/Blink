import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct DefaultViewerSettings: View {
    @State private var status = ""
    @State private var busy = false
    private let types: [UTType] = ["jpg","png","gif","tiff","bmp","heic","webp","avif"].compactMap { UTType(filenameExtension:$0) }
    var body: some View {
        SettingsGroup("默认图片查看器") {
            Text("建议先将 Blink 安装到「应用程序」文件夹。更改关联时，系统可能要求确认。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("设为默认图片查看器") {
                    busy = true
                    Task { @MainActor in
                        var failures: [String] = []
                        for type in types {
                            do {
                                try await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: type)
                            } catch {
                                failures.append(type.identifier)
                            }
                        }
                        status = failures.isEmpty
                            ? NSLocalizedString("已提交更改，点击「检查默认应用」查看结果。", comment: "")
                            : String(format: NSLocalizedString("未能更新：%@", comment: ""), failures.joined(separator: ", "))
                        busy = false
                    }
                }
                .buttonStyle(.borderedProminent)
                Button("检查默认应用") {
                    status = types.map { type in
                        let app = NSWorkspace.shared.urlForApplication(toOpen: type)?.deletingPathExtension().lastPathComponent
                            ?? NSLocalizedString("未知", comment: "")
                        return "\(type.preferredFilenameExtension ?? type.identifier): \(app)"
                    }.joined(separator: "\n")
                }
            }
            .disabled(busy)
            if busy {
                ProgressView("正在请求更改…").controlSize(.small)
            } else if !status.isEmpty {
                Divider()
                Text(status)
                    .font(.callout)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
