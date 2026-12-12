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
}

/// Zustand eines Anbieters (ai.providers).
struct AIProviderStatus: Sendable {
    let id: String
    let name: String
    /// Abo, z. B. „pro“.
    var plan: String?
    /// Was fehlt; nil = einsatzbereit.
    var reason: String?

    var dictionary: [String: Any] {
        ["id": id, "name": name, "available": reason == nil, "plan": plan ?? NSNull(), "reason": reason ?? NSNull()]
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
    /// Blockiert kurz (startet ggf. ein Programm).
    func status() -> AIProviderStatus
    /// `done` kommt genau einmal, auch nach dem Abbrechen.
    func ask(_ request: AIRequest, onText: @escaping @Sendable (String) -> Void, done: @escaping @Sendable (AIResult) -> Void) -> AITask
}

/// Rückfrage, bevor ein Script die KI nutzt – Anfragen laufen über das Abo des Nutzers.
public enum AIPermission {
    /// Setzt die App; nil = ohne Rückfrage (CLI: dort startet der Nutzer das Script selbst).
    /// `done` genau einmal, auf beliebigem Thread; true = erlaubt.
    public nonisolated(unsafe) static var ask: (@Sendable (_ script: String, _ done: @escaping @Sendable (Bool) -> Void) -> Void)?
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
    private let lock = NSLock()
    private var tasks: [String: AITask] = [:]
    /// Anfragen zwischen Annahme und Start des Anbieters
    private var starting: Set<String> = []

    init(providers: [AIProvider] = [ClaudeCodeProvider()]) {
        self.providers = providers
    }

    func call(_ name: String, _ p: [String: Any], emit: @escaping @Sendable (String, [String: Any]) -> Void,
              done: @escaping @Sendable (AIResult) -> Void) {
        if name == "ai.providers" {
            done(.success(["providers": providers.map { $0.status().dictionary }]))
            return
        }
        guard let id = p["id"] as? String, let prompt = p["prompt"] as? String else {
            done(.failure(WireError("invalid_params", "id und prompt nötig")))
            return
        }
        let wanted = p["provider"] as? String ?? "claude"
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
        let ready = request
        lock.withLock { _ = starting.insert(id) }
        guard let consent = AIPermission.ask, let script = scriptName else {
            start(provider, request, id: id, emit: emit, done: done)
            return
        }
        consent(script) { [weak self] allowed in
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
        let task = provider.ask(request, onText: { emit("ai.delta", ["id": id, "text": $0]) }, done: { [weak self] result in
            self?.lock.withLock {
                self?.starting.remove(id)
                self?.tasks[id] = nil
            }
            done(result)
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
    }

    /// Am Ende eines Laufs: nichts weiterrechnen lassen, es kostet Kontingent.
    func cancelAll() {
        let all = lock.withLock { () -> [AITask] in
            starting.removeAll()
            return Array(tasks.values)
        }
        all.forEach { $0.cancel() }
    }
}
