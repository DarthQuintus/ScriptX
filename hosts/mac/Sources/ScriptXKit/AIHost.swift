import Foundation

/// Eine KI-Anfrage (ai.ask der Host-Schnittstelle).
struct AIRequest: Sendable {
    struct Image: Sendable {
        let mediaType: String
        let data: String
    }

    let prompt: String
    var instructions: String?
    var model: String?
    var images: [Image] = []
    /// Kennung eines früheren Gesprächs, das fortgesetzt wird.
    var session: String?
    /// Werkzeuge des Scripts (nur Anbieter mit `supportsTools`)
    var tools: [AITool] = []
    /// Ruft ein Werkzeug im Script auf: (Name, Argumente als JSON) → Antwort als Text. Setzt `AIHost`.
    var callTool: (@Sendable (String, String) async throws -> String)?
}

/// Werkzeug, das ein Script der KI mitgibt (`ai.tools`).
struct AITool: Sendable {
    let name: String
    let description: String
    /// JSON-Schema der Argumente (type "object") als JSON
    let parameters: Data

    var schema: [String: Any] { (try? JSONSerialization.jsonObject(with: parameters)) as? [String: Any] ?? ["type": "object"] }
}

/// Wo ein Anbieter bei der Einrichtung steht (Einstellungen der App).
public enum AIProviderState: String, Sendable, Equatable {
    case ready
    /// Programm nicht gefunden
    case notInstalled
    /// Programm da, aber nicht angemeldet
    case notLoggedIn
    /// Angemeldet, aber nicht über ein Abo (z. B. API-Schlüssel) – wird nicht genutzt
    case wrongLogin
    /// Programm lässt sich nicht starten
    case broken
    /// Installiert, aber der Dienst läuft nicht (Ollama)
    case notRunning
    /// Läuft, aber kein Modell geladen (Ollama)
    case noModel
}

/// Zustand eines Anbieters (ai.providers).
public struct AIProviderStatus: Sendable {
    public let id: String
    public let name: String
    public var state: AIProviderState = .ready
    /// Abo, z. B. „pro“.
    public var plan: String?
    /// Was fehlt (für Script-Autoren, deutsch); nil = einsatzbereit.
    public var reason: String?
    /// Gefundenes Programm
    public var location: String?
    /// Lokal vorhandene Modelle (nur bei lokalen Anbietern wie Ollama)
    public var models: [String] = []

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    mutating func fail(_ state: AIProviderState, _ reason: String) {
        self.state = state
        self.reason = reason
    }

    func dictionary(preferred: Bool, tools: Bool = false) -> [String: Any] {
        ["id": id, "name": name, "available": reason == nil, "plan": plan ?? NSNull(), "reason": reason ?? NSNull(), "preferred": preferred,
         "models": models, "tools": tools]
    }
}

/// Was der Nutzer tun muss, damit ein Anbieter läuft. Jeder Anbieter bringt seine eigene Anleitung mit.
public struct AIProviderSetup: Sendable {
    /// Programm, das ScriptX startet, z. B. „Claude Code“
    public let program: String
    /// Nötiges Abo, z. B. „Claude Pro oder Max“
    public let subscription: String
    /// Wohin die Anfragen gehen, z. B. „Anthropic“
    public let vendor: String
    /// Befehl fürs Terminal zum Installieren
    public let installCommand: String
    /// Befehl fürs Terminal zum Anmelden
    public let loginCommand: String
    /// Hinweis zum Anmelden (Abo statt API-Schlüssel)
    public let loginHint: String
    /// Orte, an denen ScriptX das Programm sucht
    public let locations: [String]
    /// Anleitung des Herstellers
    public let guide: URL
    /// Läuft auf dem Mac (nichts geht ins Internet, kein Abo)
    public var local = false
    /// Überschrift des Anmelde-Schritts; nil = „Mit dem Abo anmelden“
    public var loginTitle: String?
    /// Befehl zum Starten des Dienstes (Zustand `notRunning`)
    public var startCommand: String?
    /// Teil des Systems (Apple KI): nichts zu installieren; `loginCommand` ist dann eine Adresse der Systemeinstellungen
    public var builtIn = false
}

/// Fehler einer KI-Anfrage aus der App (Probeanfrage in den Einstellungen).
public struct AIProviderError: LocalizedError, Sendable {
    public let code: String
    public let message: String
    public var errorDescription: String? { message }
}

/// Die eingebauten KI-Anbieter – für die Scripts (`AIHost`) und für die Einrichtung in der App.
public enum AIProviders {
    /// Reihenfolge = Anzeige; der erste ist die Vorgabe von `new AI()`.
    static let all: [AIProvider] = [ClaudeCodeProvider(), CodexProvider(), OllamaProvider(), AppleIntelligenceProvider()]

    public struct Entry: Identifiable, Sendable {
        public let id: String
        public let name: String
        public let setup: AIProviderSetup
    }

    public static var list: [Entry] { all.map { Entry(id: $0.id, name: $0.name, setup: $0.setup) } }

    static let preferredKey = "aiProvider"

    /// Gewähltes Modell je Anbieter (nur lokale Anbieter: Auswahl in Einstellungen › KI); nil = Vorgabe des Anbieters.
    public static func preferredModel(for id: String) -> String? {
        UserDefaults.standard.string(forKey: "aiModel." + id)
    }

    public static func setPreferredModel(_ model: String?, for id: String) {
        UserDefaults.standard.set(model, forKey: "aiModel." + id)
    }

    /// Vom Nutzer gewählter Anbieter für `new AI()` ohne Angabe; ohne Wahl der erste.
    /// Ist er nicht bereit, schlagen Anfragen fehl – kein Ausweichen auf einen anderen Hersteller.
    public static var preferredID: String {
        get { preferred(UserDefaults.standard.string(forKey: preferredKey), in: all) }
        set { UserDefaults.standard.set(newValue, forKey: preferredKey) }
    }

    static func preferred(_ stored: String?, in providers: [AIProvider]) -> String {
        if let stored, providers.contains(where: { $0.id == stored }) { return stored }
        return providers.first?.id ?? "claude"
    }

    /// Prüft Installation und Anmeldung; startet dazu ggf. ein Programm, daher nicht auf dem Haupt-Thread.
    public static func status(of id: String) async -> AIProviderStatus? {
        guard let provider = all.first(where: { $0.id == id }) else { return nil }
        return await Task.detached { provider.status() }.value
    }

    /// Kurze Probeanfrage über das Abo; liefert die Antwort.
    public static func test(_ id: String) async throws -> String {
        guard let provider = all.first(where: { $0.id == id }) else {
            throw AIProviderError(code: "invalid_params", message: "Unbekannter KI-Anbieter: \(id)")
        }
        return try await test(provider)
    }

    static func test(_ provider: AIProvider) async throws -> String {
        var request = AIRequest(prompt: "Antworte nur mit dem Wort: OK")
        request.instructions = "Antworte so kurz wie möglich."
        let ready = request
        let running = RunningAITask()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<String, Error>) in
                running.set(provider.ask(ready, onText: { _ in }, done: { result in
                    switch result {
                    case .success(let value):
                        let text = (value as? [String: Any])?["text"] as? String ?? ""
                        c.resume(returning: text.trimmingCharacters(in: .whitespacesAndNewlines))
                    case .failure(let error as WireError):
                        c.resume(throwing: AIProviderError(code: error.code, message: error.message))
                    case .failure(let error):
                        c.resume(throwing: AIProviderError(code: "host_error", message: error.localizedDescription))
                    }
                }))
            }
        } onCancel: {
            running.cancel()
        }
    }
}

/// Merkt sich eine Anfrage, damit ein Abbruch sie auch erreicht, wenn er vor dem Start kommt.
private final class RunningAITask: @unchecked Sendable {
    private let lock = NSLock()
    private var task: AITask?
    private var cancelled = false

    func set(_ t: AITask) {
        let stop = lock.withLock { () -> Bool in
            task = t
            return cancelled
        }
        if stop { t.cancel() }
    }

    func cancel() {
        lock.withLock { () -> AITask? in
            cancelled = true
            return task
        }?.cancel()
    }
}

typealias AIResult = Result<Any?, Error>

/// Laufende Anfrage; `cancel()` darf mehrfach und von jedem Thread kommen.
protocol AITask: AnyObject, Sendable {
    func cancel()
}

/// Ein KI-Anbieter, der über das Abo des Nutzers läuft – nie über API-Schlüssel.
protocol AIProvider: Sendable {
    var id: String { get }
    var name: String { get }
    var setup: AIProviderSetup { get }
    /// Blockiert kurz (startet ggf. ein Programm).
    func status() -> AIProviderStatus
    /// Kann Werkzeuge des Scripts aufrufen (`ai.tools`); Vorgabe: nein.
    var supportsTools: Bool { get }
    /// `done` kommt genau einmal, auch nach dem Abbrechen.
    func ask(_ request: AIRequest, onText: @escaping @Sendable (String) -> Void, done: @escaping @Sendable (AIResult) -> Void) -> AITask
}

extension AIProvider {
    var supportsTools: Bool { false }
}

/// Rückfrage, bevor ein Script die KI nutzt – Anfragen laufen über das Abo des Nutzers.
public enum AIPermission {
    /// Setzt die App; nil = ohne Rückfrage (CLI: dort startet der Nutzer das Script selbst).
    /// `local`: Anbieter läuft auf dem Mac (kein Abo, nichts verlässt den Rechner).
    /// `done` genau einmal, auf beliebigem Thread; true = erlaubt.
    public nonisolated(unsafe) static var ask: (@Sendable (_ script: String, _ provider: String, _ local: Bool, _ done: @escaping @Sendable (Bool) -> Void) -> Void)?
}

/// Setzt ai.* um und kennt die laufenden Anfragen eines Script-Laufs.
final class AIHost: @unchecked Sendable {
    /// Name des laufenden Scripts (für die Rückfrage); setzt die Engine.
    var scriptName: String? {
        get { lock.withLock { _scriptName } }
        set { lock.withLock { _scriptName = newValue } }
    }
    private var _scriptName: String?
    private let providers: [AIProvider]
    /// Gewählter Anbieter (gespeicherte Wahl); wird bei jeder Anfrage neu gelesen.
    private let chosen: @Sendable () -> String?
    private let lock = NSLock()
    private var tasks: [String: AITask] = [:]
    /// Anfragen zwischen Annahme und Start des Anbieters
    private var starting: Set<String> = []

    init(providers: [AIProvider] = AIProviders.all,
         chosen: @escaping @Sendable () -> String? = { UserDefaults.standard.string(forKey: AIProviders.preferredKey) }) {
        self.providers = providers
        self.chosen = chosen
    }

    private var preferredID: String { AIProviders.preferred(chosen(), in: providers) }

    func call(_ name: String, _ p: [String: Any], emit: @escaping @Sendable (String, [String: Any]) -> Void,
              done: @escaping @Sendable (AIResult) -> Void) {
        if name == "ai.providers" {
            let preferred = preferredID
            done(.success(["providers": providers.map { $0.status().dictionary(preferred: $0.id == preferred, tools: $0.supportsTools) }]))
            return
        }
        guard let id = p["id"] as? String, let prompt = p["prompt"] as? String else {
            done(.failure(WireError("invalid_params", "id und prompt nötig")))
            return
        }
        let wanted = p["provider"] as? String ?? preferredID
        guard let provider = providers.first(where: { $0.id == wanted }) else {
            done(.failure(WireError("invalid_params", "Unbekannter KI-Anbieter: \(wanted)")))
            return
        }
        var request = AIRequest(prompt: prompt)
        request.instructions = p["instructions"] as? String
        request.model = p["model"] as? String
        request.session = p["session"] as? String
        request.images = (p["images"] as? [[String: Any]] ?? []).compactMap {
            guard let type = $0["mediaType"] as? String, let data = $0["data"] as? String else { return nil }
            return AIRequest.Image(mediaType: type, data: data)
        }
        request.tools = (p["tools"] as? [[String: Any]] ?? []).compactMap {
            guard let name = $0["name"] as? String else { return nil }
            let schema = $0["parameters"] as? [String: Any] ?? ["type": "object"]
            return AITool(name: name, description: $0["description"] as? String ?? "",
                          parameters: (try? JSONSerialization.data(withJSONObject: schema)) ?? Data("{}".utf8))
        }
        if !request.tools.isEmpty {
            guard provider.supportsTools else {
                done(.failure(WireError("invalid_params", "\(provider.name) kann keine Werkzeuge aufrufen. ai.tools leeren oder einen Anbieter mit Werkzeugen wählen (AI.providers(): tools).")))
                return
            }
            request.callTool = { [weak self] tool, json in
                guard let self else { throw CancellationError() }
                return try await self.callTool(request: id, tool: tool, json: json, emit: emit)
            }
        }
        let ready = request
        lock.withLock { _ = starting.insert(id) }
        guard let consent = AIPermission.ask, let script = scriptName else {
            start(provider, request, id: id, emit: emit, done: done)
            return
        }
        consent(script, provider.name, provider.setup.local) { [weak self] allowed in
            guard let self else { return }
            // Inzwischen abgebrochen (Lauf zu Ende)? Dann nichts mehr starten.
            guard self.lock.withLock({ self.starting.contains(id) }) else {
                done(.failure(WireError("cancelled", "KI-Anfrage abgebrochen")))
                return
            }
            guard allowed else {
                self.lock.withLock { _ = self.starting.remove(id) }
                done(.failure(WireError("cancelled", "KI für „\(script)“ nicht erlaubt. Erlauben: beim nächsten Lauf zustimmen oder in den Einstellungen von ScriptX.")))
                return
            }
            self.start(provider, ready, id: id, emit: emit, done: done)
        }
    }

    private func start(_ provider: AIProvider, _ request: AIRequest, id: String, emit: @escaping @Sendable (String, [String: Any]) -> Void,
                       done: @escaping @Sendable (AIResult) -> Void) {
        let providerID = provider.id
        let task = provider.ask(request, onText: { emit("ai.delta", ["id": id, "text": $0]) }, done: { [weak self] result in
            self?.lock.withLock {
                self?.starting.remove(id)
                self?.tasks[id] = nil
            }
            self?.failToolCalls(of: id)
            // Wer geantwortet hat: Rückfragen des Scripts bleiben bei diesem Anbieter
            done(result.map { value in
                guard var answer = value as? [String: Any] else { return value }
                answer["provider"] = providerID
                return answer
            })
        })
        // Schon fertig oder inzwischen abgebrochen? Dann nicht mehr merken.
        let keep = lock.withLock { () -> Bool in
            guard starting.remove(id) != nil else { return false }
            tasks[id] = task
            return true
        }
        if !keep { task.cancel() }
    }

    func cancel(_ id: String) {
        lock.withLock { () -> AITask? in
            starting.remove(id)
            return tasks[id]
        }?.cancel()
        failToolCalls(of: id)
    }

    // MARK: Werkzeuge des Scripts

    /// So lange wartet ein Werkzeugaufruf höchstens aufs Script.
    var toolTimeout: TimeInterval = 300
    private var toolCalls: [String: (request: String, done: CheckedContinuation<String, Error>)] = [:]

    /// Reicht den Aufruf der KI als Ereignis ai.tool ans Script und wartet auf ai.toolResult.
    private func callTool(request id: String, tool: String, json: String,
                          emit: @escaping @Sendable (String, [String: Any]) -> Void) async throws -> String {
        let call = UUID().uuidString
        let arguments = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
        let timeout = toolTimeout
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<String, Error>) in
                let open = lock.withLock { () -> Bool in
                    guard !Task.isCancelled, tasks[id] != nil || starting.contains(id) else { return false }
                    toolCalls[call] = (id, c)
                    return true
                }
                guard open else {
                    c.resume(throwing: CancellationError())
                    return
                }
                emit("ai.tool", ["id": id, "call": call, "tool": tool, "arguments": arguments])
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                    self?.finishTool(call, .failure(WireError("host_error", "Das Werkzeug „\(tool)“ hat nach \(Int(timeout / 60)) Minuten nicht geantwortet.")))
                }
            }
        } onCancel: { [weak self] in
            self?.finishTool(call, .failure(CancellationError()))
        }
    }

    /// Antwort des Scripts (ai.toolResult). Ein Fehler geht als Text an die KI, damit sie darauf eingehen kann.
    func toolResult(call: String, text: String, isError: Bool) {
        finishTool(call, .success(isError ? "Fehler: " + text : text))
    }

    private func finishTool(_ call: String, _ result: Result<String, Error>) {
        lock.withLock { toolCalls.removeValue(forKey: call) }?.done.resume(with: result)
    }

    private func failToolCalls(of id: String) {
        let open = lock.withLock { () -> [CheckedContinuation<String, Error>] in
            let calls = toolCalls.filter { $0.value.request == id }
            calls.keys.forEach { toolCalls[$0] = nil }
            return calls.values.map(\.done)
        }
        open.forEach { $0.resume(throwing: CancellationError()) }
    }

    /// Am Ende eines Laufs: nichts weiterrechnen lassen, es kostet Kontingent.
    func cancelAll() {
        let all = lock.withLock { () -> [AITask] in
            starting.removeAll()
            return Array(tasks.values)
        }
        all.forEach { $0.cancel() }
        let calls = lock.withLock { () -> [CheckedContinuation<String, Error>] in
            defer { toolCalls.removeAll() }
            return toolCalls.values.map(\.done)
        }
        calls.forEach { $0.resume(throwing: CancellationError()) }
    }
}

/// Anfrage, die als Swift-Task läuft (Ollama, Apple KI); Abbrechen beendet den Task (Ollama: schließt die Verbindung).
final class AsyncAITask: AITask, @unchecked Sendable {
    private let lock = NSLock()
    private var done: (@Sendable (AIResult) -> Void)?
    private var task: Task<Void, Never>?

    init(done: @escaping @Sendable (AIResult) -> Void) {
        self.done = done
    }

    func run(_ work: Task<AIResult, Never>) {
        let watcher = Task { [weak self] in
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            self?.finish(result)
        }
        let cancelled = lock.withLock { () -> Bool in
            task = watcher
            return done == nil
        }
        if cancelled { watcher.cancel() }
    }

    func finish(_ result: AIResult) {
        let d = lock.withLock { () -> (@Sendable (AIResult) -> Void)? in
            defer { done = nil }
            return done
        }
        d?(result)
    }

    func abort(_ error: Error) {
        finish(.failure(error))
        lock.withLock { task }?.cancel()
    }

    func cancel() { abort(WireError("cancelled", "Abgebrochen")) }
}


