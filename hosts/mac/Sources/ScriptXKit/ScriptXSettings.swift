import Foundation

/// Einstellungen, die auch der Terminal-Befehl kennt: Er liest sie aus den Einstellungen der App.
public enum ScriptXSettings {
    public static let folderKey = "icloudRoot"
    public static let bookmarksKey = "fileBookmarks"
    public static let httpExceptionsKey = "httpExceptions"
    static let mcpServersKey = "mcpServers"
    static let appID = "local.scriptx.mac"

    /// In der App die eigenen Einstellungen, im Terminal die der App.
    private static var store: UserDefaults {
        Bundle.main.bundleIdentifier == nil ? UserDefaults(suiteName: appID) ?? .standard : .standard
    }

    /// Gewählter Scripts-Ordner; nil = Scriptable-Ordner in iCloud Drive.
    public static var scriptsFolder: String? {
        get { store.string(forKey: folderKey).flatMap { $0.isEmpty ? nil : $0 } }
        set { store.set(newValue, forKey: folderKey) }
    }

    /// Lesezeichen für FileManager.bookmarkedPath(name): Name → Pfad.
    public static var bookmarks: [String: String] {
        get { store.dictionary(forKey: bookmarksKey) as? [String: String] ?? [:] }
        set { store.set(newValue, forKey: bookmarksKey) }
    }

    /// Domains, von denen Scripts unverschlüsselt (HTTP) laden dürfen. Trägt nur der Nutzer ein (Einstellungen › Sicherheit).
    public static var httpExceptions: [String] {
        get { (store.stringArray(forKey: httpExceptionsKey) ?? []).compactMap(PlainHTTP.normalize) }
        set { store.set(Array(Set(newValue.compactMap(PlainHTTP.normalize))).sorted(), forKey: httpExceptionsKey) }
    }

    /// MCP-Server für Scripts (`MCPClient`). Trägt nur der Nutzer ein (Einstellungen › KI); geändert wird über `MCPServers`.
    static var mcpServers: [MCPServerConfig] {
        get { (store.array(forKey: mcpServersKey) as? [[String: Any]] ?? []).compactMap(MCPServerConfig.init) }
        set { store.set(newValue.map(\.dictionary), forKey: mcpServersKey) }
    }

    /// Domain aus einer Eingabe („http://www.beispiel.de/seite“ → „beispiel.de“); nil = keine Domain.
    public static func httpDomain(from input: String) -> String? { PlainHTTP.normalize(input) }
}
