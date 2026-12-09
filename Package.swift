// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ExteraPlugins",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [.library(name: "ExteraPlugins", targets: ["ExteraPlugins"])],
    targets: [
        .target(name: "ExteraPlugins", exclude: ["BUILD"], linkerSettings: [.linkedFramework("JavaScriptCore")]),
        .testTarget(name: "ExteraPluginsTests", dependencies: ["ExteraPlugins"])
    ]
)
