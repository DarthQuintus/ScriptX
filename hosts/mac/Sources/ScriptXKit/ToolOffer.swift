import Foundation

/// Was ein Script KI-Apps anbietet (`AITools`), je Art eine Liste im MCP-Format. Ressourcen tragen noch keine Adresse (`uri`):
/// Die vergibt erst `MCPServer`, denn nur er kennt die Angebote aller Scripts.
public struct ToolOffer {
    public enum Kind: String, CaseIterable, Sendable {
        case tool, resource, prompt

        /// Name der Liste in MCP (`tools/list`, `notifications/tools/list_changed`) und in der Antwort darauf
        var list: String { rawValue + "s" }
        /// Feld in `subscriptions/listen` (neue Fassung), mit dem eine KI-App Änderungen dieser Liste bestellt
        var subscription: String { list + "ListChanged" }
    }

    public var tools: [[String: Any]]
    public var resources: [[String: Any]]
    public var prompts: [[String: Any]]

    public init(tools: [[String: Any]] = [], resources: [[String: Any]] = [], prompts: [[String: Any]] = []) {
        self.tools = tools
        self.resources = resources
        self.prompts = prompts
    }

    /// Aus einer Nachricht oder Datei; fehlende Listen sind leer.
    init(_ o: [String: Any]) {
        func list(_ kind: Kind) -> [[String: Any]] { o[kind.list] as? [[String: Any]] ?? [] }
        self.init(tools: list(.tool), resources: list(.resource), prompts: list(.prompt))
    }

    public subscript(kind: Kind) -> [[String: Any]] {
        switch kind {
        case .tool: return tools
        case .resource: return resources
        case .prompt: return prompts
        }
    }

    public var isEmpty: Bool { tools.isEmpty && resources.isEmpty && prompts.isEmpty }

    var dictionary: [String: Any] { ["tools": tools, "resources": resources, "prompts": prompts] }

    public func names(_ kind: Kind) -> [String] { self[kind].compactMap { $0["name"] as? String } }

    func contains(_ kind: Kind, _ name: String) -> Bool { names(kind).contains(name) }
}
