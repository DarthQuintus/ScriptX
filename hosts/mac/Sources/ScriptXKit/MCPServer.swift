import Foundation

/// MCP-Server über stdio (`scriptx mcp`, in der App `ScriptX mcp`): stellt die Werkzeuge aller gerade laufenden
/// Scripts (`AITools`) einer KI-App bereit (Claude-App, Claude Code, Codex). Die Scripts laufen in anderen Prozessen
/// (App oder CLI); dieser Server findet sie über die Sockets in `ToolRegistry.defaultDirectory`.
/// Protokoll: JSON-RPC 2.0, eine Nachricht je Zeile (MCP „stdio transport“).
public final class MCPServer: @unchecked Sendable {
    static let protocolVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]

    struct Exposed {
        let socket: String
        let server: String
        let tool: String
        let definition: [String: Any]
    }

    let directory: String
    private let send: @Sendable (String) -> Void
    private let lock = NSLock()
    private var exposed: [String: Exposed] = [:]
    private var order: [String] = []
    private var signature = ""
    private var initialized = false
    private let work = DispatchQueue(label: "scriptx.mcp.calls", attributes: .concurrent)

    public init(directory: String = ToolRegistry.defaultDirectory, send: @escaping @Sendable (String) -> Void) {
        self.directory = directory
        self.send = send
    }

    // MARK: stdio

    /// Läuft, bis die Standardeingabe endet; beendet dann den Prozess.
    public static func runStdio() -> Never {
        signal(SIGPIPE, SIG_IGN)
        let out = NSLock()
        let server = MCPServer { line in
            out.withLock {
                FileHandle.standardOutput.write(Data((line + "\n").utf8))
            }
        }
        // Werkzeuge kommen und gehen mit den Scripts: regelmäßig nachsehen und die KI-App benachrichtigen.
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "scriptx.mcp.watch"))
        timer.schedule(deadline: .now() + 2, repeating: 2)
        timer.setEventHandler { server.checkForChanges() }
        timer.resume()
        while let line = readLine(strippingNewline: true) {
            server.handle(line: line)
        }
        server.waitForOpenRequests()
        exit(0)
    }

    // MARK: Nachrichten

    public func handle(line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        guard let message = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8)) as? [String: Any] else {
            reply(id: NSNull(), error: (-32700, "Parse error"))
            return
        }
        guard let method = message["method"] as? String else { return } // Antworten der KI-App brauchen wir nicht
        let id = message["id"]
        let params = message["params"] as? [String: Any] ?? [:]
        guard let id else {
            if method == "notifications/initialized" { lock.withLock { initialized = true } }
            return
        }
        switch method {
        case "initialize":
            let wanted = params["protocolVersion"] as? String ?? ""
            reply(id: id, result: [
                "protocolVersion": Self.protocolVersions.contains(wanted) ? wanted : Self.protocolVersions[0],
                "capabilities": ["tools": ["listChanged": true]],
                "serverInfo": ["name": "scriptx", "title": "ScriptX", "version": HostDispatcher.hostVersion],
                "instructions": Self.instructions,
            ])
        case "ping":
            reply(id: id, result: [:])
        case "tools/list":
            work.async { self.reply(id: id, result: ["tools": self.refresh()]) }
        case "tools/call":
            guard let name = params["name"] as? String else {
                reply(id: id, error: (-32602, "name fehlt"))
                return
            }
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            work.async { self.reply(id: id, result: self.call(name, arguments)) }
        default:
            reply(id: id, error: (-32601, "Method not found: \(method)"))
        }
    }

    /// Wartet, bis alle angenommenen Anfragen beantwortet sind (Eingabe zu Ende).
    func waitForOpenRequests() {
        work.sync(flags: .barrier) {}
    }

    static var instructions: String {
        String(localized: "Werkzeuge von Scripts, die gerade in ScriptX laufen. Die Liste ändert sich, wenn Scripts starten oder enden.", bundle: .module)
    }

    // MARK: Werkzeuge

    /// Fragt alle Sockets ab und baut die Werkzeugliste neu.
    @discardableResult
    func refresh() -> [[String: Any]] {
        var found: [String: Exposed] = [:]
        var names: [String] = []
        for socket in sockets() {
            guard let answer = try? LocalSocket.request(socket, ["op": "list"], timeout: 3),
                  let servers = answer["servers"] as? [[String: Any]] else { continue }
            for server in servers {
                guard let id = server["id"] as? String else { continue }
                let scriptName = server["name"] as? String ?? ""
                for tool in server["tools"] as? [[String: Any]] ?? [] {
                    guard let original = tool["name"] as? String else { continue }
                    // Gleiche Namen aus zwei Scripts: das spätere bekommt eine Nummer.
                    var name = original
                    var n = 2
                    while found[name] != nil {
                        name = String("\(original.prefix(60))_\(n)")
                        n += 1
                    }
                    var definition = tool
                    definition["name"] = name
                    let description = tool["description"] as? String ?? ""
                    let origin = String(localized: "aus dem ScriptX-Script „\(scriptName)“", bundle: .module)
                    definition["description"] = description.isEmpty ? origin : "\(description) (\(origin))"
                    found[name] = Exposed(socket: socket, server: id, tool: original, definition: definition)
                    names.append(name)
                }
            }
        }
        let list = names.compactMap { found[$0]?.definition }
        let sig = Self.signature(list)
        lock.withLock {
            exposed = found
            order = names
            signature = sig
        }
        return list
    }

    /// Hat sich die Liste geändert, erfährt es die KI-App (notifications/tools/list_changed).
    func checkForChanges() {
        let before = lock.withLock { signature }
        let after = Self.signature(refresh())
        if before != after && lock.withLock({ initialized }) {
            send(Self.encode(["jsonrpc": "2.0", "method": "notifications/tools/list_changed"]))
        }
    }

    func call(_ name: String, _ arguments: [String: Any]) -> [String: Any] {
        var target = lock.withLock { exposed[name] }
        if target == nil {
            refresh()
            target = lock.withLock { exposed[name] }
        }
        guard let target else {
            return AIToolsHost.failure(String(localized: "Werkzeug „\(name)“ gibt es nicht (mehr). Läuft das Script noch?", bundle: .module))
        }
        do {
            let answer = try LocalSocket.request(target.socket, ["op": "call", "server": target.server, "tool": target.tool, "arguments": arguments],
                                                 timeout: ToolRegistry.callTimeout + 10)
            if let error = answer["error"] as? String { return AIToolsHost.failure(error) }
            return ["content": answer["content"] as? [Any] ?? [], "isError": (answer["isError"] as? Bool) ?? false]
        } catch {
            return AIToolsHost.failure(String(localized: "ScriptX ist nicht erreichbar: \(String(describing: error))", bundle: .module))
        }
    }

    /// Sockets laufender Prozesse; Überbleibsel beendeter Prozesse werden entfernt.
    func sockets() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
        return files.filter { $0.hasSuffix(".sock") }.sorted().compactMap { file in
            let path = directory + "/" + file
            if let pid = Int32(file.dropLast(5)), kill(pid, 0) != 0, errno == ESRCH {
                unlink(path)
                return nil
            }
            return path
        }
    }

    static func signature(_ list: [[String: Any]]) -> String {
        (try? JSONSerialization.data(withJSONObject: list, options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    // MARK: JSON-RPC

    private func reply(id: Any, result: [String: Any]) {
        send(Self.encode(["jsonrpc": "2.0", "id": id, "result": result]))
    }

    private func reply(id: Any, error: (Int, String)) {
        send(Self.encode(["jsonrpc": "2.0", "id": id, "error": ["code": error.0, "message": error.1]]))
    }

    static func encode(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}
