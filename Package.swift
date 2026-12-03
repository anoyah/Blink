// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "SwiftView", platforms: [.macOS("12.7")], products: [.executable(name: "SwiftView", targets: ["SwiftView"])], targets: [
    .target(name: "ViewerLogic", path: "CorePackage/Sources/ViewerLogic"),
    .executableTarget(name: "SwiftView", dependencies: ["ViewerLogic"], swiftSettings: [.swiftLanguageMode(.v5)], linkerSettings: [.linkedLibrary("sqlite3"), .linkedFramework("CoreServices"), .linkedFramework("QuartzCore"), .linkedFramework("AppKit"), .linkedFramework("SwiftUI"), .linkedFramework("ImageIO"), .linkedFramework("CoreGraphics"), .linkedFramework("UniformTypeIdentifiers"), .linkedFramework("QuickLookThumbnailing")]),
    .testTarget(name: "ViewerLogicTests", dependencies: ["ViewerLogic"])
])
