import Foundation
import ScriptXWidgetKit

/// Werkzeuge laufender Scripts (`AITools`) für KI-Apps. Ein Prozess (App oder CLI) hört dafür auf einem Socket
/// `<Ordner>/<pid>.sock`; `scriptx mcp` (`MCPServer`) fragt alle Sockets ab und reicht Aufrufe weiter.
public final class ToolRegistry: @unchecked Sendable {
    public static let shared = ToolRegistry()

    /// `~/Library/Application Support/ScriptX/MCP`; mit SCRIPTX_MCP_DIR umlenkbar (Tests, Probeläufe).
    public static var defaultDirectory: String {
        if let dir = ProcessInfo.processInfo.environment["SCRIPTX_MCP_DIR"], !dir.isEmpty { return dir }
        return WidgetStore.realHome + "/Library/Application Support/ScriptX/MCP"
    }

    /// So lange wartet ein Aufruf höchstens auf das Script.
    static let callTimeout: Double = 300

    typealias Reply = @Sendable ([String: Any]) -> Void
    typealias Invoke = @Sendable (_ tool: String, _ arguments: [String: Any], _ reply: @escaping Reply) -> Void

    private struct Entry {
        let id: String
        let name: String
        var tools: [[String: Any]]
        let invoke: Invoke
    }

    let directory: String
    private let lock = NSLock()
    private var entries: [Entry] = []
    private var server: LocalSocketServer?

    init(directory: String = ToolRegistry.defaultDirectory) {
        self.directory = directory
    }

    var socketPath: String { directory + "/\(getpid()).sock" }

    var isListening: Bool { lock.withLock { server != nil } }

    func add(id: String, name: String, tools: [[String: Any]], invoke: @escaping Invoke) throws {
        try lock.withLock {
            if server == nil {
                server = try LocalSocketServer(path: socketPath) { [weak self] in self?.handle($0) ?? ["error": "beendet"] }
            }
            entries.append(Entry(id: id, name: name, tools: tools, invoke: invoke))
        }
    }

    func update(id: String, tools: [[String: Any]]) {
        lock.withLock {
            if let i = entries.firstIndex(where: { $0.id == id }) { entries[i].tools = tools }
        }
    }

    func remove(id: String) {
        let stopped = lock.withLock { () -> LocalSocketServer? in
            entries.removeAll { $0.id == id }
            guard entries.isEmpty, let s = server else { return nil }
            server = nil
            return s
        }
        stopped?.stop()
    }

    // MARK: Anfragen über den Socket

    func handle(_ request: [String: Any]) -> [String: Any] {
        switch request["op"] as? String {
        case "list":
            let list = lock.withLock { entries.map { ["id": $0.id, "name": $0.name, "tools": $0.tools] as [String: Any] } }
            return ["servers": list]
        case "call":
            guard let id = request["server"] as? String, let tool = request["tool"] as? String else { return ["error": "server und tool nötig"] }
            guard let entry = lock.withLock({ entries.first { $0.id == id } }) else {
                return ["error": String(localized: "Die Werkzeuge sind nicht mehr bereit (Script beendet).", bundle: .module)]
            }
            let box = ReplyBox()
            entry.invoke(tool, request["arguments"] as? [String: Any] ?? [:]) { box.set($0) }
            guard let answer = box.wait(seconds: Self.callTimeout) else {
                return ["error": String(localized: "Das Script hat nicht rechtzeitig geantwortet.", bundle: .module)]
            }
            return answer
        default:
            return ["error": "Unbekannte Anfrage"]
        }
    }
}

/// Wartet auf genau eine Antwort; spätere werden verworfen.
private final class ReplyBox: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var value: [String: Any]?

    func set(_ v: [String: Any]) {
        let first = lock.withLock { () -> Bool in
            guard value == nil else { return false }
            value = v
            return true
        }
        if first { semaphore.signal() }
    }

    func wait(seconds: Double) -> [String: Any]? {
        guard semaphore.wait(timeout: .now() + seconds) == .success else { return nil }
        return lock.withLock { value }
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
    private var calls: [String: (server: String, reply: ToolRegistry.Reply)] = [:]
    var onLog: @Sendable (LogEntry) -> Void = { _ in }

    init(registry: ToolRegistry = .shared) {
        self.registry = registry
    }

    func open(_ p: [String: Any], emit: @escaping @Sendable (String, [String: Any]) -> Void) throws {
        guard let id = p["id"] as? String else { throw WireError("invalid_params", "id fehlt") }
        let name = p["name"] as? String ?? ""
        let tools = try Self.tools(p)
        let global = UUID().uuidString
        let invoke: ToolRegistry.Invoke = { [weak self] tool, arguments, reply in
            guard let self else { reply(Self.failure(String(localized: "Die Werkzeuge sind nicht mehr bereit (Script beendet).", bundle: .module))); return }
            let call = UUID().uuidString
            self.lock.withLock { self.calls[call] = (id, reply) }
            self.onLog(LogEntry(level: .network, text: String(localized: "KI-App ruft Werkzeug „\(tool)“ auf", bundle: .module)))
            emit("tools.call", ["id": id, "call": call, "tool": tool, "arguments": arguments])
        }
        do {
            try registry.add(id: global, name: name, tools: tools, invoke: invoke)
        } catch {
            throw WireError("host_error", raw: String(describing: error))
        }
        lock.withLock { served[id] = global }
    }

    func update(_ p: [String: Any]) throws {
        guard let id = p["id"] as? String, let global = lock.withLock({ served[id] }) else {
            throw WireError("invalid_params", "Diese Werkzeuge sind nicht bereit.")
        }
        registry.update(id: global, tools: try Self.tools(p))
    }

    func result(_ p: [String: Any]) {
        guard let call = p["call"] as? String, let open = lock.withLock({ calls.removeValue(forKey: call) }) else { return }
        open.reply(["content": p["content"] as? [Any] ?? [], "isError": (p["isError"] as? Bool) ?? false])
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
        let (global, waiter, open) = lock.withLock { () -> (String?, (@Sendable (Result<Any?, Error>) -> Void)?, [ToolRegistry.Reply]) in
            let open = calls.filter { $0.value.server == id }
            open.keys.forEach { calls[$0] = nil }
            return (served.removeValue(forKey: id), waiters.removeValue(forKey: id), open.values.map(\.reply))
        }
        if let global { registry.remove(id: global) }
        open.forEach { $0(Self.failure(String(localized: "Die Werkzeuge sind nicht mehr bereit (Script beendet).", bundle: .module))) }
        waiter?(.success(nil))
    }

    /// Ende des Laufs: alle Werkzeuge abmelden.
    func closeAll() {
        lock.withLock { Array(served.keys) }.forEach(close)
    }

    static func failure(_ text: String) -> [String: Any] {
        ["content": [["type": "text", "text": text]], "isError": true]
    }

    /// Werkzeugliste prüfen und ins MCP-Format bringen (`parameters` → `inputSchema`).
    static func tools(_ p: [String: Any]) throws -> [[String: Any]] {
        guard let list = p["tools"] as? [[String: Any]] else { throw WireError("invalid_params", "tools fehlt") }
        return try list.map { t in
            guard let name = t["name"] as? String, name.range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) != nil else {
                throw WireError("invalid_params", "Ungültiger Werkzeugname")
            }
            return [
                "name": name,
                "description": t["description"] as? String ?? "",
                "inputSchema": t["parameters"] as? [String: Any] ?? ["type": "object", "properties": [String: Any]()],
            ]
        }
    }
}
