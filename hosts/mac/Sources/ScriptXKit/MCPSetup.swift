import Foundation
import ScriptXWidgetKit

/// Eintrag des MCP-Servers von ScriptX in KI-Apps: Claude-App (Datei `claude_desktop_config.json`), Claude Code und Codex
/// (dort trägt der Nutzer den angezeigten Befehl selbst ein). Geändert wird nur auf ausdrücklichen Wunsch des Nutzers.
public enum MCPSetup {
    /// Name des Servers in den KI-Apps.
    public static let serverName = "scriptx"

    /// Programm, das die KI-App startet, mit Argumenten. In der App deren eigene Programmdatei (`ScriptX mcp`).
    public static var command: (path: String, arguments: [String]) {
        (Bundle.main.executablePath ?? CommandLine.arguments[0], ["mcp"])
    }

    /// Einstellungsdatei der Claude-App.
    public static var claudeConfigURL: URL {
        let home = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] ?? WidgetStore.realHome
        return URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")
    }

    /// Ist die Claude-App installiert (bzw. hat sie schon einmal Einstellungen angelegt)?
    public static func claudeAppFound(config: URL = claudeConfigURL) -> Bool {
        FileManager.default.fileExists(atPath: config.deletingLastPathComponent().path)
    }

    /// Steht ScriptX schon in der Claude-App, und mit diesem Programm?
    public static func claudeEntry(config: URL = claudeConfigURL) -> (present: Bool, current: Bool) {
        guard let data = try? Data(contentsOf: config),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entry = (root["mcpServers"] as? [String: Any])?[serverName] as? [String: Any] else { return (false, false) }
        let current = entry["command"] as? String == command.path && entry["args"] as? [String] == command.arguments
        return (true, current)
    }

    /// Trägt ScriptX in die Claude-App ein (oder aktualisiert den Eintrag). Alles andere in der Datei bleibt;
    /// vorher wird sie als `….scriptx-backup` gesichert. Die Claude-App liest die Datei beim nächsten Start.
    public static func addToClaude(config: URL = claudeConfigURL) throws {
        try changeClaude(config: config) { servers in
            servers[serverName] = ["command": command.path, "args": command.arguments]
        }
    }

    public static func removeFromClaude(config: URL = claudeConfigURL) throws {
        try changeClaude(config: config) { servers in servers[serverName] = nil }
    }

    private static func changeClaude(config: URL, _ change: (inout [String: Any]) -> Void) throws {
        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: config) {
            guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: config.path])
            }
            root = parsed
            let backup = config.appendingPathExtension("scriptx-backup")
            try? FileManager.default.removeItem(at: backup)
            try data.write(to: backup)
        } else {
            try FileManager.default.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        var servers = root["mcpServers"] as? [String: Any] ?? [:]
        change(&servers)
        root["mcpServers"] = servers
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: config, options: .atomic)
    }

    /// Befehl für das Terminal: trägt ScriptX in Claude Code ein (für alle Projekte).
    public static var claudeCodeCommand: String {
        "claude mcp add --scope user \(serverName) -- \(shellQuote(command.path)) \(command.arguments.joined(separator: " "))"
    }

    /// Abschnitt für `~/.codex/config.toml`.
    public static var codexSnippet: String {
        let args = command.arguments.map { "\"\($0)\"" }.joined(separator: ", ")
        return "[mcp_servers.\(serverName)]\ncommand = \"\(command.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\"\nargs = [\(args)]"
    }

    static func shellQuote(_ s: String) -> String {
        s.range(of: "^[A-Za-z0-9_./-]+$", options: .regularExpression) != nil ? s : "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
