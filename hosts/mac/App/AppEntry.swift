import ScriptXKit

/// Einstieg der App. `ScriptX mcp` (so startet eine KI-App den MCP-Server, siehe Einstellungen › KI) läuft ohne Fenster
/// und ohne App-Zustand: nur die Werkzeuge laufender Scripts weiterreichen, bis die KI-App die Verbindung schließt.
@main
enum AppEntry {
    static func main() {
        if CommandLine.arguments.dropFirst().first == "mcp" { MCPServer.runStdio() }
        ScriptXApp.main()
    }
}
