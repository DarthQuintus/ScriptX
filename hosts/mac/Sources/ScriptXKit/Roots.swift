import Foundation

/// Die vier Datei-Wurzeln der Host-Schnittstelle (fs.roots).
public struct ScriptXRoots: Sendable, Equatable {
    public var icloud: String
    public var local: String
    public var cache: String
    public var temp: String

    public init(icloud: String, local: String, cache: String, temp: String) {
        self.icloud = icloud
        self.local = local
        self.cache = cache
        self.temp = temp
    }

    /// Ordner, in dem Scriptable auf iPad/iPhone seine Scripts in iCloud Drive ablegt.
    public static var scriptableICloudFolder: String {
        NSHomeDirectory() + "/Library/Mobile Documents/iCloud~dk~simonbs~Scriptable/Documents"
    }

    /// Ordner für Scripts ohne Scriptable – nur auf diesem Mac.
    public static var ownFolder: String { NSHomeDirectory() + "/ScriptX" }

    /// Gibt es den Scripts-Ordner (noch)?
    public var folderExists: Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: icloud, isDirectory: &dir) && dir.boolValue
    }

    /// Ist es der Scriptable-Ordner in iCloud Drive, den iPhone und iPad mitbenutzen?
    public var isScriptableFolder: Bool { icloud == Self.clean(Self.scriptableICloudFolder) }

    /// Vorrang: Argument → Umgebungsvariable SCRIPTX_ICLOUD → Einstellung „icloudRoot“ → Scriptable-Ordner.
    /// Der Ordner ist bewusst einstellbar (z. B. für Linux mit rclone/Syncthing oder für Tests).
    public static func standard(icloudOverride: String? = nil) -> ScriptXRoots {
        let home = NSHomeDirectory()
        let icloud = icloudOverride
            ?? ProcessInfo.processInfo.environment["SCRIPTX_ICLOUD"]
            ?? ScriptXSettings.scriptsFolder
            ?? scriptableICloudFolder
        return ScriptXRoots(
            icloud: Self.clean(icloud),
            local: home + "/Library/Application Support/ScriptX/Documents",
            cache: home + "/Library/Caches/ScriptX",
            temp: Self.clean(NSTemporaryDirectory()) + "/ScriptX"
        )
    }

    /// Legt die eigenen Ordner an (nicht den iCloud-Ordner – der gehört Scriptable).
    public func createOwnDirectories() {
        for dir in [local, cache, temp] {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        }
    }

    /// Pfad eines Scripts im Scripts-Ordner; nil, wenn es das Script nicht gibt oder der Name ein Pfad wäre.
    public func scriptPath(named name: String) -> String? {
        guard !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else { return nil }
        let path = icloud + "/" + (name.hasSuffix(".js") ? name : name + ".js")
        return FileManager.default.fileExists(atPath: path) ? path : nil
    }

    /// Namen aller Scripts im Scripts-Ordner (ohne sie zu lesen).
    public func scriptNames() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: icloud)) ?? []
        return files.filter { $0.hasSuffix(".js") && !$0.hasPrefix(".") }.map { String($0.dropLast(3)) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var dictionary: [String: Any] {
        ["icloud": icloud, "local": local, "cache": cache, "temp": temp]
    }

    public static func clean(_ path: String) -> String {
        var p = (path as NSString).expandingTildeInPath
        if !p.hasPrefix("/") { p = FileManager.default.currentDirectoryPath + "/" + p }
        let std = (p as NSString).standardizingPath
        return std.count > 1 && std.hasSuffix("/") ? String(std.dropLast()) : std
    }
}
