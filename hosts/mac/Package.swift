// swift-tools-version: 6.0
// ScriptX – Mac-Hülle. Vor dem ersten Build: python3 tools/bundle.py (oder tools/build-mac.sh).
// App und Widget-Erweiterung baut das Xcode-Projekt ScriptX.xcodeproj (es nutzt die Bibliotheken dieses Pakets);
// das Paket selbst enthält Bibliotheken, die CLI und die Tests.
import PackageDescription

let package = Package(
    name: "ScriptX",
    defaultLocalization: "de",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "scriptx", targets: ["scriptx"]),
        .library(name: "ScriptXKit", targets: ["ScriptXKit"]),
        .library(name: "ScriptXWidgetKit", targets: ["ScriptXWidgetKit"]),
    ],
    targets: [
        // Widget-Baum, SwiftUI-Renderer und Ablage – ohne JavaScriptCore, auch für die Widget-Erweiterung
        .target(name: "ScriptXWidgetKit", resources: [.process("Localizable.xcstrings")]),
        .target(name: "ScriptXKit", dependencies: ["ScriptXWidgetKit"], resources: [.process("Localizable.xcstrings"), .copy("KeyTransfer.js")]),
        .executableTarget(name: "scriptx", dependencies: ["ScriptXKit"]),
        .testTarget(name: "ScriptXKitTests", dependencies: ["ScriptXKit", "ScriptXWidgetKit"]),
    ],
    swiftLanguageModes: [.v5]
)
