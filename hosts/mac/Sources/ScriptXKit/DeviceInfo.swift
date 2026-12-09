import Foundation
#if canImport(AppKit)
import AppKit
#endif

/// Angaben für host.info.device (→ Device im Script). Einmal beim Start der Engine ermittelt.
enum DeviceInfo {
    static func current() -> [String: Any] {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        var version = "\(v.majorVersion).\(v.minorVersion)"
        if v.patchVersion > 0 { version += ".\(v.patchVersion)" }
        var info: [String: Any] = [
            "name": Host.current().localizedName ?? ProcessInfo.processInfo.hostName,
            "model": "Mac",
            "systemName": "macOS",
            "systemVersion": version,
            "kind": "mac",
        ]
        #if canImport(AppKit)
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            info["screen"] = [
                "width": screen.frame.width,
                "height": screen.frame.height,
                "scale": screen.backingScaleFactor,
            ]
        }
        #endif
        return info
    }
}
