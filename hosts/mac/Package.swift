// swift-tools-version: 6.0
// ScriptX – Mac-Hülle. Vor dem ersten Build: python3 tools/bundle.py (oder tools/build-mac.sh).
import PackageDescription

let package = Package(
    name: "ScriptX",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ScriptXApp", targets: ["ScriptXApp"]),
        .executable(name: "scriptx", targets: ["scriptx"]),
        .library(name: "ScriptXKit", targets: ["ScriptXKit"]),
    ],
    targets: [
        .target(name: "ScriptXKit"),
        .executableTarget(name: "ScriptXApp", dependencies: ["ScriptXKit"]),
        .executableTarget(name: "scriptx", dependencies: ["ScriptXKit"]),
        .testTarget(name: "ScriptXKitTests", dependencies: ["ScriptXKit"]),
    ],
    swiftLanguageModes: [.v5]
)
