import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple KI: das kleine Sprachmodell von Apple Intelligence im System (ab macOS 26, Framework FoundationModels).
///
/// - Kein Konto, kein Abo, nichts verlässt den Mac. Das Modell ist klein (etwa 4000 Token je Gespräch) und taugt für kurze Aufgaben.
/// - Als einziger Anbieter ruft es Werkzeuge des Scripts auf (`ai.tools`): Jeder Aufruf geht über `AIRequest.callTool` ans Script.
/// - Keine Bilder. Den Verlauf hält ScriptX im Speicher (wie bei Ollama); je Anfrage entsteht eine neue Sitzung aus dem
///   bisherigen Verlauf, damit sie die aktuellen Werkzeuge dieser Anfrage bekommt.
final class AppleIntelligenceProvider: AIProvider, @unchecked Sendable {
    let id = "apple"
    let name = "Apple Intelligence"
    var supportsTools: Bool { true }
    static let settingsURL = "x-apple.systempreferences:com.apple.Siri-Settings.extension"

    private let conversations = AppleConversations()

    var setup: AIProviderSetup {
        var s = AIProviderSetup(
            program: "Apple Intelligence",
            subscription: String(localized: "kein Abo nötig", bundle: .module),
            vendor: "Apple",
            installCommand: "",
            loginCommand: Self.settingsURL,
            loginHint: String(localized: "In den Systemeinstellungen unter „Apple Intelligence & Siri“ einschalten. Danach lädt macOS das Modell; das kann eine Weile dauern.", bundle: .module),
            locations: [],
            guide: URL(string: "https://support.apple.com/121115")!)
        s.local = true
        s.builtIn = true
        s.loginTitle = String(localized: "Apple Intelligence einschalten", bundle: .module)
        return s
    }

    func status() -> AIProviderStatus {
        var status = AIProviderStatus(id: id, name: name)
        #if canImport(FoundationModels)
        guard #available(macOS 26.0, *) else {
            status.fail(.notInstalled, "Apple Intelligence braucht macOS 26 oder neuer.")
            return status
        }
        switch SystemLanguageModel.default.availability {
        case .available:
            break
        case .unavailable(.deviceNotEligible):
            status.fail(.notInstalled, "Dieser Mac unterstützt Apple Intelligence nicht.")
        case .unavailable(.appleIntelligenceNotEnabled):
            status.fail(.notLoggedIn, "Apple Intelligence ist ausgeschaltet (Systemeinstellungen › Apple Intelligence & Siri).")
        case .unavailable(.modelNotReady):
            status.fail(.noModel, "Das Modell von Apple Intelligence ist noch nicht geladen. Später erneut versuchen.")
        @unknown default:
            status.fail(.broken, "Apple Intelligence ist nicht verfügbar.")
        }
        #else
        status.fail(.notInstalled, "Apple Intelligence braucht macOS 26 oder neuer.")
        #endif
        return status
    }

    func ask(_ request: AIRequest, onText: @escaping @Sendable (String) -> Void,
             done: @escaping @Sendable (AIResult) -> Void) -> AITask {
        let task = AsyncAITask(done: done)
        let status = status()
        guard status.reason == nil else {
            task.finish(.failure(WireError("login_required", raw: status.reason ?? "")))
            return task
        }
        guard request.images.isEmpty else {
            task.finish(.failure(WireError("invalid_params", "Apple Intelligence nimmt keine Bilder an.")))
            return task
        }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            guard let model = Self.model(request.model) else {
                task.finish(.failure(WireError("invalid_params", "Apple Intelligence kennt das Modell „\(request.model ?? "")“ nicht (null, \"general\" oder \"contentTagging\").")))
                return task
            }
            let tools: [any Tool]
            do {
                tools = try request.tools.map { spec in
                    let call = request.callTool
                    return ScriptTool(name: spec.name, description: spec.description,
                                      parameters: try AppleSchema.make(spec.schema, name: spec.name)) { json in
                        guard let call else { throw CancellationError() }
                        return try await call(spec.name, json)
                    }
                }
            } catch {
                task.finish(.failure(WireError("invalid_params", "Apple Intelligence versteht das JSON-Schema der Werkzeuge nicht: \(error.localizedDescription)")))
                return task
            }
            let conversations = conversations
            let id = request.session.flatMap { conversations.has($0) ? $0 : nil } ?? UUID().uuidString
            let ready = request
            task.run(Task {
                do {
                    let session: LanguageModelSession
                    if let transcript = conversations.transcript(id) as? Transcript {
                        session = LanguageModelSession(model: model, tools: tools, transcript: transcript)
                    } else {
                        session = LanguageModelSession(model: model, tools: tools,
                                                       instructions: ready.instructions ?? "Antworte auf Deutsch.")
                    }
                    var text = ""
                    for try await snapshot in session.streamResponse(to: ready.prompt) {
                        let now = snapshot.content
                        if now.count > text.count, now.hasPrefix(text) {
                            onText(String(now.dropFirst(text.count)))
                        }
                        text = now
                    }
                    conversations.set(id, session.transcript)
                    return .success(["text": text, "session": id, "model": ready.model ?? "general", "limits": NSNull()] as [String: Any])
                } catch {
                    return .failure(Self.wire(error))
                }
            })
            return task
        }
        #endif
        task.finish(.failure(WireError("login_required", "Apple Intelligence braucht macOS 26 oder neuer.")))
        return task
    }
}

#if canImport(FoundationModels)
@available(macOS 26.0, *)
extension AppleIntelligenceProvider {
    static func model(_ name: String?) -> SystemLanguageModel? {
        switch name {
        case nil, "default", "general": return .default
        case "contentTagging": return SystemLanguageModel(useCase: .contentTagging)
        default: return nil
        }
    }

    /// Fehler des Frameworks → Fehlercodes der Host-Schnittstelle.
    static func wire(_ error: Error) -> WireError {
        if let wire = error as? WireError { return wire }
        if error is CancellationError { return WireError("cancelled", "Abgebrochen") }
        if let e = error as? LanguageModelSession.ToolCallError {
            if e.underlyingError is CancellationError { return WireError("cancelled", "Abgebrochen") }
            return WireError("host_error", "Werkzeug „\(e.tool.name)“: \(e.underlyingError.localizedDescription)")
        }
        let tooLong = WireError("limit_reached", "Das Gespräch ist für Apple Intelligence zu lang. Mit ai.reset() neu beginnen.")
        let refused = WireError("refused", "Apple Intelligence lehnt die Anfrage ab.")
        let language = WireError("invalid_params", "Apple Intelligence unterstützt diese Sprache nicht.")
        if #available(macOS 27.0, *) {
            if let e = error as? LanguageModelError {
                switch e {
                case .contextSizeExceeded: return tooLong
                case .guardrailViolation, .refusal: return refused
                case .rateLimited: return WireError("limit_reached", "Apple Intelligence ist gerade ausgelastet. Später erneut versuchen.")
                case .unsupportedLanguageOrLocale: return language
                default: break
                }
            }
            if let e = error as? SystemLanguageModel.Error, case .assetsUnavailable = e {
                return WireError("login_required", "Das Modell von Apple Intelligence ist nicht verfügbar. Später erneut versuchen.")
            }
        }
        if let e = error as? LanguageModelSession.GenerationError {
            switch e {
            case .exceededContextWindowSize: return tooLong
            case .guardrailViolation, .refusal: return refused
            case .rateLimited: return WireError("limit_reached", "Apple Intelligence ist gerade ausgelastet. Später erneut versuchen.")
            case .unsupportedLanguageOrLocale: return language
            case .assetsUnavailable:
                return WireError("login_required", "Das Modell von Apple Intelligence ist nicht verfügbar. Später erneut versuchen.")
            default: break
            }
        }
        return WireError("host_error", "Apple Intelligence meldet: \(error.localizedDescription)")
    }
}

/// Werkzeug eines Scripts für das Modell; die Argumente kommen als JSON ans Script.
@available(macOS 26.0, *)
struct ScriptTool: Tool {
    typealias Arguments = GeneratedContent
    typealias Output = String

    let name: String
    let description: String
    let parameters: GenerationSchema
    let run: @Sendable (String) async throws -> String

    func call(arguments: GeneratedContent) async throws -> String {
        try await run(arguments.jsonString)
    }
}

/// Übersetzt ein JSON-Schema (wie bei MCP) in ein Schema für das Modell.
/// Unterstützt: object (properties, required), string (enum), integer, number, boolean, array (items, minItems, maxItems).
/// Unbekanntes wird zu Text.
@available(macOS 26.0, *)
enum AppleSchema {
    static func make(_ schema: [String: Any], name: String) throws -> GenerationSchema {
        try GenerationSchema(root: node(schema, name: name), dependencies: [])
    }

    static func node(_ s: [String: Any], name: String) -> DynamicGenerationSchema {
        let description = s["description"] as? String
        if let choices = s["enum"] as? [Any], !choices.isEmpty {
            return DynamicGenerationSchema(name: name, description: description, anyOf: choices.map { "\($0)" })
        }
        switch type(of: s) {
        case "string": return DynamicGenerationSchema(type: String.self)
        case "integer": return DynamicGenerationSchema(type: Int.self)
        case "number": return DynamicGenerationSchema(type: Double.self)
        case "boolean": return DynamicGenerationSchema(type: Bool.self)
        case "array":
            let items = s["items"] as? [String: Any] ?? ["type": "string"]
            return DynamicGenerationSchema(arrayOf: node(items, name: name + "_item"),
                                           minimumElements: s["minItems"] as? Int, maximumElements: s["maxItems"] as? Int)
        case "object":
            let properties = s["properties"] as? [String: Any] ?? [:]
            let required = s["required"] as? [String] ?? []
            // Reihenfolge: erst die Pflichtfelder wie angegeben, dann der Rest nach Namen
            let keys = required.filter { properties[$0] != nil } + properties.keys.filter { !required.contains($0) }.sorted()
            return DynamicGenerationSchema(name: name, description: description, properties: keys.map { key in
                let sub = properties[key] as? [String: Any] ?? [:]
                return DynamicGenerationSchema.Property(name: key, description: sub["description"] as? String,
                                                        schema: node(sub, name: name + "_" + key),
                                                        isOptional: !required.contains(key) || isNullable(sub))
            })
        default:
            return DynamicGenerationSchema(type: String.self)
        }
    }

    /// "type" als Text oder Liste (["string", "null"]); ohne Angabe: object, wenn es properties gibt.
    private static func type(of s: [String: Any]) -> String {
        if let t = s["type"] as? String { return t }
        if let list = s["type"] as? [String], let t = list.first(where: { $0 != "null" }) { return t }
        return s["properties"] != nil ? "object" : "string"
    }

    private static func isNullable(_ s: [String: Any]) -> Bool {
        (s["type"] as? [String])?.contains("null") ?? false
    }
}
#endif

/// Gesprächsverläufe (Transcript) je Kennung; die ältesten fallen weg.
private final class AppleConversations: @unchecked Sendable {
    static let limit = 20
    private let lock = NSLock()
    private var store: [String: Any] = [:]
    private var order: [String] = []

    func has(_ id: String) -> Bool { lock.withLock { store[id] != nil } }
    func transcript(_ id: String) -> Any? { lock.withLock { store[id] } }

    func set(_ id: String, _ transcript: Any) {
        lock.withLock {
            store[id] = transcript
            order.removeAll { $0 == id }
            order.append(id)
            while order.count > Self.limit { store[order.removeFirst()] = nil }
        }
    }
}
