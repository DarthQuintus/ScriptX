import Foundation

/// Was KI-Apps auch dann sehen, wenn gerade kein Script läuft: eingebaute Werkzeuge und Scripts, die ScriptX bei Bedarf startet.
/// Die App schreibt die Liste neben die Sockets, `scriptx mcp` liest sie – auch wenn ScriptX noch gar nicht läuft.
/// Sie dient nur der Anzeige: Ob ein Aufruf erlaubt ist, prüft die App bei jedem Aufruf selbst.
public struct ToolCatalog {
    /// Werkzeuge eines Scripts im MCP-Format, wie es sie beim letzten Lauf angeboten hat.
    public struct Script {
        public var script: String
        public var name: String
        public var tools: [[String: Any]]

        public init(script: String, name: String, tools: [[String: Any]]) {
            self.script = script
            self.name = name
            self.tools = tools
        }

        public init?(_ o: [String: Any]) {
            guard let script = o["script"] as? String, let tools = o["tools"] as? [[String: Any]] else { return nil }
            self.init(script: script, name: o["name"] as? String ?? script, tools: tools)
        }

        public var dictionary: [String: Any] { ["script": script, "name": name, "tools": tools] }
    }

    public var builtin: Set<BuiltinTool.Group>
    public var scripts: [Script]
    public var isEmpty: Bool { builtin.isEmpty && scripts.isEmpty }

    public init(builtin: Set<BuiltinTool.Group> = [], scripts: [Script] = []) {
        self.builtin = builtin
        self.scripts = scripts
    }

    static func file(_ directory: String) -> URL { URL(fileURLWithPath: directory + "/catalog.json") }

    public static func read(directory: String = ToolRegistry.defaultDirectory) -> ToolCatalog {
        guard let data = try? Data(contentsOf: file(directory)),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return ToolCatalog() }
        return ToolCatalog(builtin: Set((o["builtin"] as? [String] ?? []).compactMap(BuiltinTool.Group.init)),
                           scripts: (o["scripts"] as? [[String: Any]] ?? []).compactMap(Script.init))
    }

    public func write(directory: String = ToolRegistry.defaultDirectory) throws {
        let url = Self.file(directory)
        if isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let object: [String: Any] = ["builtin": builtin.map(\.rawValue).sorted(), "scripts": scripts.map(\.dictionary)]
        try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]).write(to: url, options: .atomic)
    }
}

/// Eingebaute Werkzeuge der App (ausgeführt von `AppTools` in der App). Jede Gruppe schaltet der Nutzer einzeln ein.
public enum BuiltinTool: String, CaseIterable, Sendable {
    case listScripts = "scriptx_list_scripts"
    case readScript = "scriptx_read_script"
    case apiReference = "scriptx_api_reference"
    case runScript = "scriptx_run_script"
    case previewWidget = "scriptx_preview_widget"
    case readConsole = "scriptx_read_console"
    case proposeScript = "scriptx_propose_script"

    public enum Group: String, CaseIterable, Sendable { case read, run, write }

    public var group: Group {
        switch self {
        case .listScripts, .readScript, .apiReference: return .read
        case .runScript, .previewWidget, .readConsole: return .run
        case .proposeScript: return .write
        }
    }

    private var description: String {
        switch self {
        case .listScripts:
            return String(localized: "Listet die Scripts im Scripts-Ordner von ScriptX (Scriptable-kompatible JavaScript-Scripts auf dem Mac).", bundle: .module)
        case .readScript:
            return String(localized: "Liefert den Quelltext eines Scripts.", bundle: .module)
        case .apiReference:
            return String(localized: "Schlägt in der Scriptable-API nach, wie ScriptX sie kennt. Ohne query: alle Klassen. query \"ScriptX\" liefert die Anleitung zu den Extras von ScriptX. Vor dem Schreiben eines Scripts nutzen, statt Methoden zu raten.", bundle: .module)
        case .runScript:
            return String(localized: "Führt ein Script aus und liefert Ergebnis, Konsole und Fehler mit Zeilennummer. Beim ersten Mal und nach jeder Änderung des Scripts fragt ScriptX den Nutzer. Läuft das Script nach timeout Sekunden noch, läuft es weiter; die Konsole liefert dann scriptx_read_console.", bundle: .module)
        case .previewWidget:
            return String(localized: "Führt ein Script als Widget aus und liefert ein Bild des Widgets und die Konsole. Fragt den Nutzer wie scriptx_run_script.", bundle: .module)
        case .readConsole:
            return String(localized: "Liefert Konsole und Ergebnis des letzten Laufs eines Scripts.", bundle: .module)
        case .proposeScript:
            return String(localized: "Schlägt den vollständigen neuen Quelltext eines Scripts vor (neu oder geändert). Der Nutzer sieht die Änderungen in ScriptX und entscheidet; erst dann wird gesichert. Bei vorhandenen Scripts vorher lesen und die Kopfzeilen (icon-color …) behalten. Der Ordner ist oft mit iPhone und iPad geteilt.", bundle: .module)
        }
    }

    private var properties: [String: Any] {
        func text(_ s: String) -> [String: Any] { ["type": "string", "description": s] }
        let name = text(String(localized: "Name des Scripts, ohne .js", bundle: .module))
        switch self {
        case .listScripts: return [:]
        case .readScript, .readConsole: return ["name": name]
        case .apiReference:
            return ["query": text(String(localized: "Klasse, Methode oder Suchwort, z. B. ListWidget oder addText", bundle: .module))]
        case .runScript:
            return ["name": name,
                    "parameter": text(String(localized: "Text für args.shortcutParameter", bundle: .module)),
                    "query": ["type": "object", "additionalProperties": ["type": "string"],
                              "description": String(localized: "Werte für args.queryParameters", bundle: .module)] as [String: Any],
                    "timeout": ["type": "number", "minimum": 1, "maximum": 240,
                                "description": String(localized: "Höchste Wartezeit in Sekunden (Vorgabe 60)", bundle: .module)] as [String: Any]]
        case .previewWidget:
            return ["name": name,
                    "family": ["type": "string", "enum": ["small", "medium", "large", "extraLarge", "accessoryCircular", "accessoryRectangular", "accessoryInline"],
                               "description": String(localized: "Größe des Widgets (Vorgabe medium)", bundle: .module)] as [String: Any],
                    "parameter": text(String(localized: "Text für args.widgetParameter", bundle: .module)),
                    "dark": ["type": "boolean", "description": String(localized: "Im Dunkelmodus zeichnen", bundle: .module)] as [String: Any]]
        case .proposeScript:
            return ["name": name,
                    "code": text(String(localized: "Vollständiger Quelltext", bundle: .module)),
                    "summary": text(String(localized: "Ein bis zwei Sätze für den Nutzer: was sich ändert und warum", bundle: .module))]
        }
    }

    private var required: [String] {
        switch self {
        case .listScripts, .apiReference: return []
        case .readScript, .readConsole, .runScript, .previewWidget: return ["name"]
        case .proposeScript: return ["name", "code", "summary"]
        }
    }

    /// Eintrag für `tools/list`.
    public var definition: [String: Any] {
        // Ausführen kann alles Mögliche anrichten, ein Vorschlag nichts ohne den Nutzer.
        let readOnly = group == .read || self == .readConsole
        return [
            "name": rawValue, "description": description,
            "inputSchema": ["type": "object", "properties": properties, "required": required] as [String: Any],
            "annotations": AIToolsHost.annotations(readOnly: readOnly, destructive: readOnly ? nil : group == .run) ?? [:],
        ]
    }
}
