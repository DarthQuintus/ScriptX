import Foundation

/// Adressen, die ScriptX versteht. `scriptable://…` (fest in Scripts eingetragen) gilt genauso wie `scriptx://…`:
///   scriptx:///run/<Name>?a=b       Script starten (args.queryParameters)
///   scriptx://run?scriptName=<Name> dito
///   scriptx:///open/<Name>          Script in ScriptX zeigen
///   scriptx://x-callback/<id>/<success|error|cancel>  Rücksprung eines CallbackURL-Aufrufs
public enum ScriptXLink: Equatable, Sendable {
    case run(script: String, parameters: [String: String])
    case open(script: String)
    case callback(id: String, status: String, parameters: [String: String])

    public init?(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "scriptx" || scheme == "scriptable",
              let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        var parts = c.path.split(separator: "/").map(String.init)
        if let host = c.host, !host.isEmpty { parts.insert(host, at: 0) }
        var query: [String: String] = [:]
        for item in c.queryItems ?? [] { query[item.name] = item.value ?? "" }

        switch parts.first {
        case "run", "open":
            // Ein Name mit „/“ wäre ein Pfad und wird nicht angenommen.
            guard parts.count <= 2, let name = parts.count == 2 ? parts[1] : query["scriptName"], !name.isEmpty else { return nil }
            query["scriptName"] = nil
            let toEditor = query.removeValue(forKey: "openEditor") == "true"
            self = parts[0] == "open" || toEditor ? .open(script: name) : .run(script: name, parameters: query)
        case "x-callback":
            guard scheme == "scriptx", parts.count == 3 else { return nil }
            self = .callback(id: parts[1], status: parts[2], parameters: query)
        default:
            return nil
        }
    }

    /// URL zum Öffnen; Scriptable-Adressen werden auf ScriptX umgelenkt.
    public static func url(for string: String) -> URL? {
        guard let url = URL(string: string) else { return nil }
        guard url.scheme?.lowercased() == "scriptable", ScriptXLink(url) != nil else { return url }
        return URL(string: "scriptx" + string.dropFirst("scriptable".count))
    }
}
