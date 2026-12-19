import Foundation
import ScriptXWidgetKit

/// Ein Aufruf aus einer KI-App: Antwort, Fortschritt und Abbruch laufen hierüber. Die erste Antwort zählt.
public final class ToolCall: @unchecked Sendable {
    public let id: String
    public let kind: ToolOffer.Kind
    /// Name des Werkzeugs, der Ressource oder des Prompts
    public let tool: String
    public let arguments: [String: Any]
    /// Gesetzt, wenn das Werkzeug eines Scripts gemeint ist, das die App erst starten soll.
    public let script: String?

    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private var answer: [String: Any]?
    private var cancelled = false
    private var handlers: [@Sendable () -> Void] = []
    private var lastSign = Date()
    private let onProgress: @Sendable ([String: Any]) -> Void

    init(id: String = UUID().uuidString, kind: ToolOffer.Kind = .tool, tool: String, arguments: [String: Any], script: String? = nil,
         onProgress: @escaping @Sendable ([String: Any]) -> Void = { _ in }) {
        self.id = id
        self.kind = kind
        self.tool = tool
        self.arguments = arguments
        self.script = script
        self.onProgress = onProgress
    }

    public var isCancelled: Bool { lock.withLock { cancelled } }
    public var isFinished: Bool { lock.withLock { answer != nil } }

    /// Antwort im MCP-Format (`content`, `isError`, bei Werkzeugen mit `outputSchema` auch `structuredContent`),
    /// bei Ressourcen dazu `contents`, bei Prompts `messages`.
    public func finish(_ value: [String: Any]) {
        let first = lock.withLock { () -> Bool in
            guard answer == nil else { return false }
            answer = value
            handlers = []
            return true
        }
        if first { semaphore.signal() }
    }

    public func finish(text: String) { finish(["content": [["type": "text", "text": text]], "isError": false]) }
    public func fail(_ text: String) { finish(AIToolsHost.failure(text)) }

    /// Fortschritt 0–1; verlängert auch die Wartezeit.
    public func progress(_ value: Double, _ message: String? = nil) {
        let open = lock.withLock { () -> Bool in
            lastSign = Date()
            return answer == nil
        }
        guard open else { return }
        var p: [String: Any] = ["progress": value, "total": 1]
        if let message { p["message"] = message }
        onProgress(p)
    }

    /// Läuft einmal, wenn die KI-App abbricht (oder niemand mehr wartet).
    public func onCancel(_ handler: @escaping @Sendable () -> Void) {
        let now = lock.withLock { () -> Bool in
            if cancelled { return true }
            if answer == nil { handlers.append(handler) }
            return false
        }
        if now { handler() }
    }

    func cancel(_ reason: String? = nil) {
        let run = lock.withLock { () -> [@Sendable () -> Void] in
            guard answer == nil, !cancelled else { return [] }
            cancelled = true
            defer { handlers = [] }
            return handlers
        }
        run.forEach { $0() }
        fail(reason ?? String(localized: "Der Aufruf wurde abgebrochen.", bundle: .module))
    }

    /// Wartet auf die Antwort; nil, wenn `seconds` lang weder Antwort noch Fortschritt kam.
    func wait(seconds: Double) -> [String: Any]? {
        while true {
            let left = lock.withLock { lastSign }.addingTimeInterval(seconds).timeIntervalSinceNow
            guard left > 0 else { return nil }
            if semaphore.wait(timeout: .now() + left) == .success { return lock.withLock { answer } }
        }
    }
}

/// Werkzeuge, Ressourcen und Prompts laufender Scripts (`AITools`) für KI-Apps. Ein Prozess (App oder CLI) hört dafür auf einem Socket
/// `<Ordner>/<pid>.sock`; `scriptx mcp` (`MCPServer`) fragt alle Sockets ab und reicht Aufrufe weiter.
/// Die App setzt zusätzlich `appTools`: eingebaute Werkzeuge und Scripts, die sie erst bei Bedarf startet (`ToolCatalog`).
public final class ToolRegistry: @unchecked Sendable {
    public static let shared = ToolRegistry()

    /// `~/Library/Application Support/ScriptX/MCP`; mit SCRIPTX_MCP_DIR umlenkbar (Tests, Probeläufe).
    public static var defaultDirectory: String {
        if let dir = ProcessInfo.processInfo.environment["SCRIPTX_MCP_DIR"], !dir.isEmpty { return dir }
        return WidgetStore.realHome + "/Library/Application Support/ScriptX/MCP"
    }

    /// So lange wartet ein Aufruf höchstens auf ein Lebenszeichen (Antwort oder Fortschritt).
    static let callTimeout: Double = 300

    typealias Invoke = @Sendable (ToolCall) -> Void
    public typealias OpenHandler = @Sendable (_ script: String, _ name: String, _ offer: ToolOffer) -> Void

    private struct Entry {
        let id: String
        let script: String
        let name: String
        var offer: ToolOffer
        let invoke: Invoke
        let close: @Sendable () -> Void
    }

    let directory: String
    private let lock = NSLock()
    private var entries: [Entry] = []
    private var calls: [String: ToolCall] = [:]
    private var server: LocalSocketServer?
    private var appTools: (@Sendable (ToolCall) -> Void)?
    private var openHandler: OpenHandler?

    init(directory: String = ToolRegistry.defaultDirectory) {
        self.directory = directory
    }

    var socketPath: String { directory + "/\(getpid()).sock" }

    var isListening: Bool { lock.withLock { server != nil } }

    private func listen() throws { // nur mit gehaltener Sperre
        guard server == nil else { return }
        server = try LocalSocketServer(path: socketPath) { [weak self] request, progress in
            self?.handle(request, progress: progress) ?? ["error": "beendet"]
        }
    }

    private func stopIfUnused() {
        let stopped = lock.withLock { () -> LocalSocketServer? in
            guard entries.isEmpty, appTools == nil else { return nil }
            defer { server = nil }
            return server
        }
        stopped?.stop()
    }

    func add(id: String, script: String = "", name: String, offer: ToolOffer, close: @escaping @Sendable () -> Void = {},
             invoke: @escaping Invoke) throws {
        let notify = try lock.withLock { () -> OpenHandler? in
            try listen()
            entries.append(Entry(id: id, script: script.isEmpty ? name : script, name: name, offer: offer, invoke: invoke, close: close))
            return openHandler
        }
        notify?(script.isEmpty ? name : script, name, offer)
    }

    func update(id: String, offer: ToolOffer) {
        let (entry, notify) = lock.withLock { () -> (Entry?, OpenHandler?) in
            guard let i = entries.firstIndex(where: { $0.id == id }) else { return (nil, nil) }
            entries[i].offer = offer
            return (entries[i], openHandler)
        }
        if let entry { notify?(entry.script, entry.name, offer) }
    }

    func remove(id: String) {
        lock.withLock { entries.removeAll { $0.id == id } }
        stopIfUnused()
    }

    // MARK: Für die App

    /// Eingebaute Werkzeuge und Scripts auf Abruf; nil = keine. Solange gesetzt, hört der Socket auch ohne laufendes Script.
    public func setAppTools(_ handler: (@Sendable (ToolCall) -> Void)?) throws {
        try lock.withLock {
            if handler != nil { try listen() }
            appTools = handler
        }
        stopIfUnused()
    }

    /// Meldet jedes Öffnen und Ändern von Werkzeugen (beliebiger Thread).
    public func onOpen(_ handler: @escaping OpenHandler) {
        lock.withLock { openHandler = handler }
    }

    /// Stellt ein Script dieses Prozesses gerade Werkzeuge bereit?
    public func isOpen(script: String) -> Bool { lock.withLock { entries.contains { $0.script == script } } }

    /// Reicht den Aufruf an das laufende Script weiter; false, wenn es dieses Werkzeug (noch) nicht anbietet.
    public func forward(_ call: ToolCall, toScript script: String) -> Bool {
        let entry = lock.withLock {
            entries.first { $0.script == script && $0.offer.contains(call.kind, call.tool) }
        }
        entry?.invoke(call)
        return entry != nil
    }

    /// Schließt die Werkzeuge eines Scripts wie `tools.close()` – sein Lauf endet dann, wenn sonst nichts mehr offen ist.
    public func close(script: String) {
        lock.withLock { entries.filter { $0.script == script } }.forEach { $0.close() }
    }

    // MARK: Anfragen über den Socket

    func handle(_ request: [String: Any], progress: @escaping @Sendable ([String: Any]) -> Void = { _ in }) -> [String: Any] {
        switch request["op"] as? String {
        case "list":
            return lock.withLock {
                ["servers": entries.map { $0.offer.dictionary.merging(["id": $0.id, "script": $0.script, "name": $0.name]) { $1 } },
                 "app": appTools != nil]
            }
        case "call":
            guard let id = request["server"] as? String, let tool = request["tool"] as? String else { return ["error": "server und tool nötig"] }
            guard let entry = lock.withLock({ entries.first { $0.id == id } }) else {
                return ["gone": true, "error": String(localized: "Die Werkzeuge sind nicht mehr bereit (Script beendet).", bundle: .module)]
            }
            return run(request, tool, script: nil, progress, entry.invoke)
        case "app":
            guard let tool = request["tool"] as? String else { return ["error": "tool nötig"] }
            guard let handler = lock.withLock({ appTools }) else {
                return ["error": String(localized: "Dieses Werkzeug ist in ScriptX ausgeschaltet.", bundle: .module)]
            }
            return run(request, tool, script: request["script"] as? String, progress, handler)
        case "cancel":
            guard let call = (request["call"] as? String).flatMap({ id in lock.withLock { calls[id] } }) else { return ["found": false] }
            call.cancel()
            return ["found": true]
        default:
            return ["error": "Unbekannte Anfrage"]
        }
    }

    private func run(_ request: [String: Any], _ tool: String, script: String?, _ progress: @escaping @Sendable ([String: Any]) -> Void,
                     _ invoke: Invoke) -> [String: Any] {
        let kind = (request["kind"] as? String).flatMap(ToolOffer.Kind.init) ?? .tool
        let call = ToolCall(id: request["call"] as? String ?? UUID().uuidString, kind: kind, tool: tool,
                            arguments: request["arguments"] as? [String: Any] ?? [:], script: script, onProgress: progress)
        lock.withLock { calls[call.id] = call }
        defer { lock.withLock { calls[call.id] = nil } }
        invoke(call)
        if let answer = call.wait(seconds: Self.callTimeout) { return answer }
        let message = String(localized: "Das Script hat nicht rechtzeitig geantwortet.", bundle: .module)
        call.cancel(message)
        return ["error": message]
    }
}

/// Host-Aufrufe `tools.*` eines Laufs (siehe docs/host-api.md, Abschnitt „tools“).
final class AIToolsHost: @unchecked Sendable {
    private let registry: ToolRegistry
    private let lock = NSLock()
    /// Kennung im Kern → Kennung beim Register (eindeutig über alle Läufe des Prozesses)
    private var served: [String: String] = [:]
    private var waiters: [String: @Sendable (Result<Any?, Error>) -> Void] = [:]
    /// Offene Aufrufe: Kennung → (Kern-Kennung, Antwort)
    private var calls: [String: (server: String, call: ToolCall)] = [:]
    /// Script dieses Laufs; setzt die Engine.
    var scriptName = ""
    var onLog: @Sendable (LogEntry) -> Void = { _ in }

    init(registry: ToolRegistry = .shared) {
        self.registry = registry
    }

    func open(_ p: [String: Any], emit: @escaping @Sendable (String, [String: Any]) -> Void) throws {
        guard let id = p["id"] as? String else { throw WireError("invalid_params", "id fehlt") }
        let name = p["name"] as? String ?? ""
        let offer = try Self.offer(p)
        let global = UUID().uuidString
        let invoke: ToolRegistry.Invoke = { [weak self] call in
            guard let self, self.lock.withLock({ () -> Bool in
                guard self.served[id] != nil else { return false }
                self.calls[call.id] = (id, call)
                return true
            }) else {
                call.fail(Self.closedMessage)
                return
            }
            self.onLog(LogEntry(level: .network, text: Self.describe(call)))
            emit("tools.call", ["id": id, "call": call.id, "kind": call.kind.rawValue, "tool": call.tool, "arguments": call.arguments])
            call.onCancel { [weak self] in
                guard let self, self.lock.withLock({ self.calls.removeValue(forKey: call.id) }) != nil else { return }
                self.onLog(LogEntry(level: .network, text: String(localized: "Aufruf von „\(call.tool)“ abgebrochen", bundle: .module)))
                emit("tools.cancel", ["id": id, "call": call.id])
            }
        }
        // Vor dem Anmelden eintragen: Ein Aufruf kann sofort kommen.
        lock.withLock { served[id] = global }
        do {
            try registry.add(id: global, script: scriptName, name: name, offer: offer, close: { [weak self] in self?.close(id) }, invoke: invoke)
        } catch {
            lock.withLock { served[id] = nil }
            throw WireError("host_error", raw: String(describing: error))
        }
    }

    func update(_ p: [String: Any]) throws {
        guard let id = p["id"] as? String, let global = lock.withLock({ served[id] }) else {
            throw WireError("invalid_params", "Diese Werkzeuge sind nicht bereit.")
        }
        registry.update(id: global, offer: try Self.offer(p))
    }

    func result(_ p: [String: Any]) {
        guard let call = p["call"] as? String, let open = lock.withLock({ calls.removeValue(forKey: call) }) else { return }
        var answer: [String: Any] = ["content": p["content"] as? [Any] ?? [], "isError": (p["isError"] as? Bool) ?? false]
        answer["structuredContent"] = p["structuredContent"] as? [String: Any]
        answer["contents"] = p["contents"] as? [[String: Any]]
        answer["messages"] = p["messages"] as? [[String: Any]]
        open.call.finish(answer)
    }

    func progress(_ p: [String: Any]) {
        guard let call = p["call"] as? String, let open = lock.withLock({ calls[call] }) else { return }
        open.call.progress((p["progress"] as? NSNumber)?.doubleValue ?? 0, p["message"] as? String)
    }

    private static func describe(_ call: ToolCall) -> String {
        switch call.kind {
        case .tool: return String(localized: "KI-App ruft Werkzeug „\(call.tool)“ auf", bundle: .module)
        case .resource: return String(localized: "KI-App liest Ressource „\(call.tool)“", bundle: .module)
        case .prompt: return String(localized: "KI-App holt Prompt „\(call.tool)“", bundle: .module)
        }
    }

    private static var closedMessage: String {
        String(localized: "Die Werkzeuge sind nicht mehr bereit (Script beendet).", bundle: .module)
    }

    func wait(_ id: String, done: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        let isOpen = lock.withLock { () -> Bool in
            guard served[id] != nil else { return false }
            waiters[id] = done
            return true
        }
        if !isOpen { done(.success(nil)) }
    }

    func close(_ id: String) {
        let (global, waiter, open) = lock.withLock { () -> (String?, (@Sendable (Result<Any?, Error>) -> Void)?, [ToolCall]) in
            let open = calls.filter { $0.value.server == id }
            open.keys.forEach { calls[$0] = nil }
            return (served.removeValue(forKey: id), waiters.removeValue(forKey: id), open.values.map(\.call))
        }
        if let global { registry.remove(id: global) }
        open.forEach { $0.fail(Self.closedMessage) }
        waiter?(.success(nil))
    }

    /// Ende des Laufs: alle Werkzeuge abmelden.
    func closeAll() {
        lock.withLock { Array(served.keys) }.forEach(close)
    }

    static func failure(_ text: String) -> [String: Any] {
        ["content": [["type": "text", "text": text]], "isError": true]
    }

    /// MCP-Hinweise für die KI-App („nur lesend“, „kann etwas zerstören“); ohne Angabe keine.
    static func annotations(readOnly: Bool?, destructive: Bool?) -> [String: Any]? {
        var a: [String: Any] = [:]
        if let readOnly { a["readOnlyHint"] = readOnly }
        if let destructive { a["destructiveHint"] = destructive }
        return a.isEmpty ? nil : a
    }

    /// Angaben aus `tools.open`/`tools.update` prüfen und ins MCP-Format bringen.
    static func offer(_ p: [String: Any]) throws -> ToolOffer {
        ToolOffer(tools: try tools(p), resources: try described(p, .resource, extra: ["mimeType"]), prompts: try described(p, .prompt, extra: ["arguments"]))
    }

    private static func name(_ o: [String: Any]) throws -> String {
        guard let name = o["name"] as? String, name.range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) != nil else {
            throw WireError("invalid_params", "Ungültiger Werkzeugname")
        }
        return name
    }

    /// Ressourcen und Prompts: Name, dazu Titel, Beschreibung und `extra`, soweit angegeben.
    private static func described(_ p: [String: Any], _ kind: ToolOffer.Kind, extra: [String]) throws -> [[String: Any]] {
        try (p[kind.list] as? [[String: Any]] ?? []).map { o in
            var definition: [String: Any] = ["name": try name(o), "description": o["description"] as? String ?? ""]
            for key in ["title"] + extra {
                if let value = o[key], !(value is NSNull) { definition[key] = value }
            }
            return definition
        }
    }

    /// Werkzeugliste prüfen und ins MCP-Format bringen (`parameters` → `inputSchema`, `returns` → `outputSchema`).
    static func tools(_ p: [String: Any]) throws -> [[String: Any]] {
        guard let list = p["tools"] as? [[String: Any]] else { throw WireError("invalid_params", "tools fehlt") }
        return try list.map { t in
            var definition: [String: Any] = [
                "name": try name(t),
                "description": t["description"] as? String ?? "",
                "inputSchema": t["parameters"] as? [String: Any] ?? ["type": "object", "properties": [String: Any]()],
            ]
            definition["outputSchema"] = t["returns"] as? [String: Any]
            if let hints = annotations(readOnly: t["readOnly"] as? Bool, destructive: t["destructive"] as? Bool) { definition["annotations"] = hints }
            return definition
        }
    }
}
