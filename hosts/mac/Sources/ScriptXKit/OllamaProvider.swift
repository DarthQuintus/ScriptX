import Foundation

/// Lokale KI über Ollama: fragt den Ollama-Dienst auf diesem Mac (`http://127.0.0.1:11434`).
///
/// - Kein Konto, kein Abo, kein Schlüssel; Anfragen und Bilder verlassen den Mac nicht.
/// - Ollama merkt sich keine Gespräche: ScriptX hält den Verlauf je Gespräch (`session`) im Speicher und schickt ihn mit.
///   Nach einem Neustart von ScriptX beginnt eine Rückfrage zu einem unbekannten Gespräch neu.
/// - Ohne Werkzeuge: ScriptX schickt keine `tools` mit.
final class OllamaProvider: AIProvider, @unchecked Sendable {
    let id = "ollama"
    let name = "Ollama"
    static let defaultURL = URL(string: "http://127.0.0.1:11434")!
    static let timeout: TimeInterval = 600
    /// Vorschlag für das erste Modell (klein genug für 8 GB Arbeitsspeicher, versteht Bilder)
    static let suggestedModel = "gemma3:4b"

    private let base: URL
    private let session: URLSession
    private let programs: [String]
    private let chosenModel: @Sendable () -> String?
    private let conversations = OllamaConversations()

    /// Übliche Orte: App von ollama.com, Homebrew (Apple-Chip, Intel)
    static let locations = ["/Applications/Ollama.app", "/opt/homebrew/bin/ollama", "/usr/local/bin/ollama"]

    init(base: URL = defaultURL, session: URLSession? = nil, programs: [String] = OllamaProvider.locations,
         chosenModel: @escaping @Sendable () -> String? = { AIProviders.preferredModel(for: "ollama") }) {
        self.base = base
        self.programs = programs
        self.chosenModel = chosenModel
        self.session = session ?? {
            let c = URLSessionConfiguration.ephemeral
            c.timeoutIntervalForResource = OllamaProvider.timeout
            return URLSession(configuration: c)
        }()
    }

    var setup: AIProviderSetup {
        var s = AIProviderSetup(
            program: "Ollama",
            subscription: String(localized: "kein Abo nötig", bundle: .module),
            vendor: "Ollama",
            installCommand: "open https://ollama.com/download",
            loginCommand: "ollama pull \(Self.suggestedModel)",
            loginHint: String(localized: "Lädt ein kleines Modell (etwa 3 GB), das auch Bilder versteht. Mit 8 GB Arbeitsspeicher nur kleine Modelle (3–4 Milliarden Parameter) wählen. Weitere Modelle: ollama.com/search.", bundle: .module),
            locations: Self.locations,
            guide: URL(string: "https://docs.ollama.com/macos")!)
        s.local = true
        s.loginTitle = String(localized: "Ein Modell laden", bundle: .module)
        s.startCommand = "open -a Ollama"
        return s
    }

    private var isInstalled: Bool { programs.contains { FileManager.default.fileExists(atPath: $0) } }

    // MARK: Zustand

    /// Modelle, die Ollama anbietet; nil = Dienst nicht erreichbar.
    private func models(timeout: TimeInterval = 3) -> [String]? {
        var request = URLRequest(url: base.appendingPathComponent("api/tags"))
        request.timeoutInterval = timeout
        let result = LockedValue<[String]?>(nil)
        let wait = DispatchSemaphore(value: 0)
        session.dataTask(with: request) { data, response, _ in
            defer { wait.signal() }
            guard (response as? HTTPURLResponse)?.statusCode == 200, let data,
                  let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
            let list = (o["models"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String ?? $0["model"] as? String }
            // Embedding-Modelle können nicht antworten
            result.set(list.filter { !$0.lowercased().contains("embed") })
        }.resume()
        wait.wait()
        return result.value
    }

    func status() -> AIProviderStatus {
        var status = AIProviderStatus(id: id, name: name)
        guard let models = models() else {
            if isInstalled {
                status.fail(.notRunning, "Ollama läuft nicht. Die Ollama-App öffnen oder im Terminal „ollama serve“ ausführen.")
            } else {
                status.fail(.notInstalled, "Ollama ist nicht installiert.")
            }
            return status
        }
        status.location = base.absoluteString
        status.models = models
        if models.isEmpty {
            status.fail(.noModel, "Ollama hat noch kein Modell. Im Terminal z. B. „ollama pull \(Self.suggestedModel)“ ausführen.")
        }
        return status
    }

    /// Gewünschtes Modell unter den vorhandenen finden („llama3.2“ = „llama3.2:latest“).
    static func pick(_ wanted: String?, chosen: String?, from models: [String]) -> String? {
        func find(_ name: String) -> String? { models.first { $0 == name || $0 == name + ":latest" } }
        if let wanted { return find(wanted) }
        if let chosen, let m = find(chosen) { return m }
        return models.first
    }

    // MARK: Anfrage

    func ask(_ request: AIRequest, onText: @escaping @Sendable (String) -> Void,
             done: @escaping @Sendable (AIResult) -> Void) -> AITask {
        let task = OllamaTask(done: done)
        let status = status()
        guard status.reason == nil else {
            task.finish(.failure(WireError("login_required", raw: status.reason ?? "")))
            return task
        }
        guard let model = Self.pick(request.model, chosen: chosenModel(), from: status.models) else {
            let wanted = request.model ?? ""
            task.finish(.failure(WireError("invalid_params", "Das Modell „\(wanted)“ ist in Ollama nicht geladen. Im Terminal „ollama pull \(wanted)“ ausführen.")))
            return task
        }
        let id = request.session.flatMap { conversations.has($0) ? $0 : nil } ?? UUID().uuidString
        let history = conversations.messages(id)
        var user: [String: Any] = ["role": "user", "content": request.prompt]
        if !request.images.isEmpty { user["images"] = request.images.map(\.data) }
        let system: [String: Any] = ["role": "system", "content": request.instructions ?? "Antworte auf Deutsch."]
        let body: [String: Any] = ["model": model, "messages": [system] + history + [user], "stream": true]
        var http = URLRequest(url: base.appendingPathComponent("api/chat"))
        http.httpMethod = "POST"
        http.setValue("application/json", forHTTPHeaderField: "Content-Type")
        http.httpBody = try? JSONSerialization.data(withJSONObject: body)
        // Das erste Laden eines Modells kann dauern
        http.timeoutInterval = 300
        let request = UncheckedBox(value: http)
        let userMessage = UncheckedBox(value: user)
        let conversations = conversations
        let session = session
        task.run(Task {
            do {
                let (bytes, response) = try await session.bytes(for: request.value)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard code == 200 else {
                    var raw = Data()
                    for try await byte in bytes { raw.append(byte) }
                    return .failure(Self.failure(Self.errorText(raw) ?? "HTTP \(code)"))
                }
                var text = ""
                for try await line in bytes.lines {
                    guard let o = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { continue }
                    if let error = o["error"] as? String { return .failure(Self.failure(error)) }
                    if let piece = (o["message"] as? [String: Any])?["content"] as? String, !piece.isEmpty {
                        text += piece
                        onText(piece)
                    }
                    if o["done"] as? Bool == true {
                        conversations.add(id, [userMessage.value, ["role": "assistant", "content": text]])
                        return .success(["text": text, "session": id, "model": model, "limits": NSNull()] as [String: Any])
                    }
                }
                return .failure(WireError("host_error", "Ollama hat die Antwort abgebrochen."))
            } catch is CancellationError {
                return .failure(WireError("cancelled", "Abgebrochen"))
            } catch let error as URLError where error.code == .cancelled {
                return .failure(WireError("cancelled", "Abgebrochen"))
            } catch let error as URLError where [.cannotConnectToHost, .networkConnectionLost, .cannotFindHost].contains(error.code) {
                return .failure(WireError("login_required", "Ollama läuft nicht mehr. Die Ollama-App öffnen oder im Terminal „ollama serve“ ausführen."))
            } catch {
                return .failure(WireError("host_error", "Ollama meldet: \(error.localizedDescription)"))
            }
        })
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.timeout) { [weak task] in
            task?.abort(WireError("host_error", "Ollama hat nach \(Int(Self.timeout / 60)) Minuten nicht geantwortet."))
        }
        return task
    }

    static func errorText(_ data: Data) -> String? {
        ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["error"] as? String
    }

    static func failure(_ message: String) -> WireError {
        if message.lowercased().contains("not found") {
            return WireError("invalid_params", "Ollama kennt das Modell nicht: \(message)")
        }
        return WireError("host_error", "Ollama meldet: \(message)")
    }
}

/// Gesprächsverläufe für Rückfragen (Ollama selbst merkt sich nichts); die ältesten fallen weg.
private final class OllamaConversations: @unchecked Sendable {
    static let limit = 20
    private let lock = NSLock()
    private var store: [String: [[String: Any]]] = [:]
    private var order: [String] = []

    func has(_ id: String) -> Bool { lock.withLock { store[id] != nil } }
    func messages(_ id: String) -> [[String: Any]] { lock.withLock { store[id] ?? [] } }

    func add(_ id: String, _ messages: [[String: Any]]) {
        lock.withLock {
            store[id, default: []] += messages
            order.removeAll { $0 == id }
            order.append(id)
            while order.count > Self.limit { store[order.removeFirst()] = nil }
        }
    }
}

/// Eine laufende Anfrage an Ollama; Abbrechen schließt die Verbindung, Ollama hört dann auf zu rechnen.
private final class OllamaTask: AITask, @unchecked Sendable {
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

private final class LockedValue<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: T
    init(_ v: T) { stored = v }
    var value: T { lock.withLock { stored } }
    func set(_ v: T) { lock.withLock { stored = v } }
}
