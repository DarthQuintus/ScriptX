import Foundation

/// Rückfrage, bevor ein Script einen MCP-Server nutzt: Der Server arbeitet mit den Rechten (und oft Schlüsseln) des Nutzers.
public enum MCPPermission {
    /// Setzt die App; nil = ohne Rückfrage (CLI: dort startet der Nutzer das Script selbst).
    /// `done` genau einmal, auf beliebigem Thread; true = erlaubt.
    public nonisolated(unsafe) static var ask: (@Sendable (_ script: String, _ server: String, _ command: String, _ done: @escaping @Sendable (Bool) -> Void) -> Void)?
}

/// Verbindung zu einem MCP-Server: startet ihn als Unterprozess und spricht JSON-RPC 2.0, eine Nachricht je Zeile (stdio).
final class MCPConnection: @unchecked Sendable {
    typealias Object = UncheckedBox<[String: Any]>

    /// Manche Server lädt `npx` beim ersten Mal erst herunter.
    var startTimeout: TimeInterval = 120
    var callTimeout: TimeInterval = 300

    private let name: String
    private let process: Process
    private let input = Pipe()
    private let lock = NSLock()
    private let writer = DispatchQueue(label: "scriptx.mcp.client.write")
    private var waiting: [Int: CheckedContinuation<Object, Error>] = [:]
    private var nextID = 1
    private var closed = false
    private var errorText = Data()

    init(name: String, process: Process) {
        self.name = name
        self.process = process
    }

    var isOpen: Bool { lock.withLock { !closed } }

    /// Startet den Server und handelt das Protokoll aus.
    func open() async throws {
        let output = Pipe(), errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        // Beendet sich der Server, soll das Schreiben fehlschlagen statt ScriptX mit SIGPIPE zu beenden.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        do { try process.run() } catch {
            throw WireError("host_error", "Der MCP-Server „\(name)“ lässt sich nicht starten: \(error.localizedDescription)")
        }
        DispatchQueue.global(qos: .utility).async { [self] in
            while true {
                let chunk = errors.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                lock.withLock { errorText = Data((errorText + chunk).suffix(2000)) }
            }
        }
        DispatchQueue.global(qos: .userInitiated).async { [self] in read(output.fileHandleForReading) }
        let answer = try await request("initialize", [
            "protocolVersion": MCPServer.protocolVersions[0],
            "capabilities": [String: Any](),
            "clientInfo": ["name": "ScriptX", "version": HostDispatcher.hostVersion],
        ], timeout: startTimeout).value
        let version = answer["protocolVersion"] as? String ?? ""
        guard MCPServer.protocolVersions.contains(version) else {
            throw WireError("host_error", "Der MCP-Server „\(name)“ spricht eine unbekannte Protokollfassung (\(version)).")
        }
        send(["jsonrpc": "2.0", "method": "notifications/initialized"])
    }

    func listTools() async throws -> UncheckedBox<[[String: Any]]> {
        var tools: [[String: Any]] = []
        var cursor: String?
        // Grenze, falls ein Server nie mit dem Blättern aufhört
        for _ in 0..<100 {
            let page = try await request("tools/list", cursor.map { ["cursor": $0] } ?? [:], timeout: callTimeout).value
            tools += page["tools"] as? [[String: Any]] ?? []
            cursor = page["nextCursor"] as? String
            if cursor == nil { break }
        }
        return UncheckedBox(value: tools)
    }

    func callTool(_ tool: String, _ arguments: Object) async throws -> Object {
        try await request("tools/call", ["name": tool, "arguments": arguments.value], timeout: callTimeout)
    }

    /// Beendet den Server: erst die Eingabe schließen, dann nachhelfen. Offene Anfragen enden mit `cancelled`.
    func close() {
        finish(WireError("cancelled", "Verbindung zum MCP-Server „\(name)“ beendet"))
        writer.async { [self] in
            try? input.fileHandleForWriting.close()
        }
        let box = UncheckedBox(value: process)
        let queue = DispatchQueue.global(qos: .utility)
        queue.asyncAfter(deadline: .now() + 1) { if box.value.isRunning { box.value.terminate() } }
        queue.asyncAfter(deadline: .now() + 4) { if box.value.isRunning { kill(box.value.processIdentifier, SIGKILL) } }
    }

    // MARK: Nachrichten

    private func request(_ method: String, _ params: [String: Any], timeout: TimeInterval) async throws -> Object {
        let id = lock.withLock { () -> Int in
            defer { nextID += 1 }
            return nextID
        }
        let message = UncheckedBox(value: ["jsonrpc": "2.0", "id": id, "method": method, "params": params] as [String: Any])
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Object, Error>) in
                let open = lock.withLock { () -> Bool in
                    guard !closed, !Task.isCancelled else { return false }
                    waiting[id] = c
                    return true
                }
                guard open else {
                    c.resume(throwing: Task.isCancelled ? WireError("cancelled", "Abgebrochen") : endedError())
                    return
                }
                send(message.value)
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                    guard let self else { return }
                    self.giveUp(id, WireError("host_error", "Der MCP-Server „\(self.name)“ hat nach \(Int(timeout)) Sekunden nicht geantwortet."))
                }
            }
        } onCancel: {
            giveUp(id, WireError("cancelled", "Abgebrochen"))
        }
    }

    /// Wartet nicht länger auf eine Antwort und sagt es dem Server.
    private func giveUp(_ id: Int, _ error: Error) {
        guard let c = lock.withLock({ waiting.removeValue(forKey: id) }) else { return }
        send(["jsonrpc": "2.0", "method": "notifications/cancelled", "params": ["requestId": id]])
        c.resume(throwing: error)
    }

    private func send(_ message: [String: Any]) {
        let data = Data((MCPServer.encode(message) + "\n").utf8)
        // Schreiben kann warten, wenn der Server nicht liest: nie den Aufrufer aufhalten.
        writer.async { [self] in
            guard isOpen else { return }
            try? input.fileHandleForWriting.write(contentsOf: data)
        }
    }

    private func read(_ handle: FileHandle) {
        var buffer = Data()
        while true {
            let chunk = handle.availableData
            if chunk.isEmpty { break }
            buffer.append(chunk)
            while let nl = buffer.firstIndex(of: 0x0A) {
                receive(buffer.subdata(in: buffer.startIndex..<nl))
                buffer.removeSubrange(buffer.startIndex...nl)
            }
        }
        // Ausgabe zu Ende: Der Server ist beendet. Kurz warten, damit seine letzte Meldung noch ankommt.
        Thread.sleep(forTimeInterval: 0.1)
        finish(endedError())
    }

    private func receive(_ line: Data) {
        // Was kein JSON ist (Meldungen, die eigentlich auf stderr gehören), wird übergangen.
        guard let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return }
        if let method = message["method"] as? String {
            // Anfragen des Servers: nur ping; ScriptX bietet ihm sonst nichts an. Mitteilungen brauchen keine Antwort.
            guard let id = message["id"] else { return }
            send(method == "ping" ? ["jsonrpc": "2.0", "id": id, "result": [String: Any]()]
                : ["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Method not found: \(method)"]])
            return
        }
        guard let id = (message["id"] as? NSNumber)?.intValue, let c = lock.withLock({ waiting.removeValue(forKey: id) }) else { return }
        if let error = message["error"] as? [String: Any] {
            c.resume(throwing: WireError("host_error", "MCP-Server „\(name)“: \(error["message"] as? String ?? "?")"))
        } else {
            c.resume(returning: UncheckedBox(value: message["result"] as? [String: Any] ?? [:]))
        }
    }

    private func endedError() -> WireError {
        let detail = String(decoding: lock.withLock { errorText }, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).suffix(300)
        return detail.isEmpty ? WireError("host_error", "Der MCP-Server „\(name)“ hat sich beendet.")
            : WireError("host_error", "Der MCP-Server „\(name)“ hat sich beendet: \(String(detail))")
    }

    private func finish(_ error: Error) {
        let open = lock.withLock { () -> [CheckedContinuation<Object, Error>] in
            closed = true
            defer { waiting.removeAll() }
            return Array(waiting.values)
        }
        open.forEach { $0.resume(throwing: error) }
    }
}

/// Setzt mcp.* um: höchstens eine Verbindung je Server und Lauf, nach Zustimmung des Nutzers.
final class MCPClientHost: @unchecked Sendable {
    private struct Entry {
        let id: UUID
        let task: Task<MCPConnection, Error>
    }

    private let servers: @Sendable () -> [MCPServerConfig]
    private let secrets: SecretStore
    private let folder: String
    private let lock = NSLock()
    private var connections: [String: Entry] = [:]
    private var script = ""
    private var ended = false
    var onLog: @Sendable (LogEntry) -> Void = { _ in }

    init(servers: @escaping @Sendable () -> [MCPServerConfig] = { ScriptXSettings.mcpServers },
         secrets: SecretStore = MCPServers.secrets, folder: String = MCPServers.folder) {
        self.servers = servers
        self.secrets = secrets
        self.folder = folder
    }

    func startRun(script: String) {
        lock.withLock {
            self.script = script
            ended = false
        }
    }

    func call(_ method: String, _ p: [String: Any], done: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        if method == "mcp.servers" {
            done(.success(["servers": servers().map(\.name)]))
            return
        }
        guard let server = p["server"] as? String else { done(.failure(WireError("invalid_params", "Parameter fehlt: \("server")"))); return }
        let tool = p["tool"] as? String
        if method == "mcp.callTool" && tool == nil { done(.failure(WireError("invalid_params", "Parameter fehlt: \("tool")"))); return }
        let arguments = UncheckedBox(value: p["arguments"] as? [String: Any] ?? [:])
        Task {
            let started = Date()
            var result: Result<Any?, Error>
            do {
                let connection = try await connection(to: server)
                if let tool {
                    result = .success(try await connection.callTool(tool, arguments).value)
                } else {
                    result = .success(["tools": try await connection.listTools().value])
                }
            } catch is CancellationError {
                result = .failure(WireError("cancelled", "Abgebrochen"))
            } catch {
                result = .failure(error)
            }
            let ms = Int((Date().timeIntervalSince(started) * 1000).rounded())
            var line = "MCP \(server): \(tool ?? "tools/list")"
            if case .failure(let e) = result { line += " → " + ((e as? WireError)?.message ?? e.localizedDescription) }
            onLog(LogEntry(level: .network, text: line + " · \(ms) ms"))
            done(result)
        }
    }

    private func connection(to server: String) async throws -> MCPConnection {
        // Beim zweiten Versuch ist eine inzwischen beendete Verbindung ausgetragen.
        for _ in 0..<2 {
            let entry = try lock.withLock { () throws -> Entry in
                guard !ended else { throw CancellationError() }
                if let known = connections[server] { return known }
                let script = script
                let entry = Entry(id: UUID(), task: Task { try await self.connect(server, script: script) })
                connections[server] = entry
                return entry
            }
            do {
                let connection = try await entry.task.value
                if connection.isOpen { return connection }
                forget(server, entry)
            } catch {
                forget(server, entry)
                throw error
            }
        }
        throw WireError("host_error", "Der MCP-Server „\(server)“ hat sich beendet.")
    }

    private func forget(_ server: String, _ entry: Entry) {
        lock.withLock { if connections[server]?.id == entry.id { connections[server] = nil } }
    }

    private func connect(_ server: String, script: String) async throws -> MCPConnection {
        guard let config = servers().first(where: { $0.name == server }) else {
            throw WireError("not_found", "Der MCP-Server „\(server)“ ist nicht eingetragen (Einstellungen › KI › MCP-Server für Scripts).")
        }
        if let ask = MCPPermission.ask {
            let allowed = await withCheckedContinuation { c in ask(script, server, config.command) { c.resume(returning: $0) } }
            try Task.checkCancellation()
            guard allowed else {
                throw WireError("cancelled", "MCP-Server „\(server)“ für „\(script)“ nicht erlaubt. Erlauben: beim nächsten Lauf zustimmen.")
            }
            // Während der Rückfrage geändert? Dann gilt die Zustimmung nicht für den neuen Befehl.
            guard servers().contains(config) else { throw WireError("cancelled", "Abgebrochen") }
        }
        let connection = try await MCPServers.connect(config, secrets: secrets, folder: folder)
        if Task.isCancelled {
            connection.close()
            throw CancellationError()
        }
        return connection
    }

    func close(_ server: String) {
        lock.withLock { connections.removeValue(forKey: server) }.map(Self.stop)
    }

    /// Ende des Laufs: alle Server beenden; was noch startet oder auf den Nutzer wartet, startet nicht mehr.
    func endRun() {
        let all = lock.withLock { () -> [Entry] in
            ended = true
            defer { connections.removeAll() }
            return Array(connections.values)
        }
        all.forEach(Self.stop)
    }

    private static func stop(_ entry: Entry) {
        entry.task.cancel()
        Task { (try? await entry.task.value)?.close() }
    }
}
