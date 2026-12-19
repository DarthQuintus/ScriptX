import Foundation

/// Fassungen des MCP-Protokolls, die ScriptX als Server (`MCPServer`) und als Client (`MCPConnection`) spricht.
/// Ab 2026-07-28 gibt es kein `initialize` mehr: Jede Anfrage trägt Fassung und Fähigkeiten in `_meta`, Antworten tragen `resultType`.
enum MCPProtocol {
    static let modern = "2026-07-28"
    /// Fassungen mit `initialize`, neueste zuerst
    static let legacy = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    static let versionKey = "io.modelcontextprotocol/protocolVersion"
    static let capabilitiesKey = "io.modelcontextprotocol/clientCapabilities"
    static let clientKey = "io.modelcontextprotocol/clientInfo"
    static let serverKey = "io.modelcontextprotocol/serverInfo"
    static let subscriptionKey = "io.modelcontextprotocol/subscriptionId"

    static let unsupportedVersion = -32022
    static let methodNotFound = -32601
    static let invalidParams = -32602
    /// Unbekannte Ressource in den alten Fassungen; die neue nimmt `invalidParams`
    static let legacyResourceNotFound = -32002
    /// Fehler, die nur Server der neuen Fassung senden (Kopfzeilen, fehlende Fähigkeit, Fassung)
    static let modernErrors = -32022 ... -32020
}
