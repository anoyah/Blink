// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "ViewerLogic", platforms: [.macOS("12.7")], products: [.library(name: "ViewerLogic", targets: ["ViewerLogic"])], targets: [.target(name: "ViewerLogic"), .testTarget(name: "ViewerLogicTests", dependencies: ["ViewerLogic"])])
