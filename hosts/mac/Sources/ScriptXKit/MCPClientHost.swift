import Foundation

/// Rückfrage, bevor ein Script einen MCP-Server nutzt: Der Server arbeitet mit den Rechten (und oft Schlüsseln) des Nutzers.
public enum MCPPermission {
    /// Setzt die App; nil = ohne Rückfrage (CLI: dort startet der Nutzer das Script selbst).
    /// `done` genau einmal, auf beliebigem Thread; true = erlaubt.
    public nonisolated(unsafe) static var ask: (@Sendable (_ script: String, _ server: String, _ command: String, _ done: @escaping @Sendable (Bool) -> Void) -> Void)?
}

/// Verbindung zu einem MCP-Server: startet ihn als Unterprozess und spricht JSON-RPC 2.0, eine Nachricht je Zeile (stdio).
/// Beim Öffnen zeigt sich, ob der Server die neue Protokollfassung (`MCPProtocol.modern`) oder eine alte mit `initialize` spricht.
final class MCPConnection: @unchecked Sendable {
    typealias Object = UncheckedBox<[String: Any]>
    typealias Progress = @Sendable ([String: Any]) -> Void

    /// Fehlerantwort des Servers (JSON-RPC)
    private struct RPCError: Error {
        let code: Int
        let message: String
        let supported: [String]
    }

    /// Der Server hat sich auf die Anfrage nach der neuen Fassung hin beendet: noch einmal starten, nur mit `initialize`.
    struct ProbeEnded: Error {}

    private struct Waiting {
        let continuation: CheckedContinuation<Object, Error>
        let timeout: TimeInterval
        let onProgress: Progress?
        var lastSign = Date()
    }

    /// Manche Server lädt `npx` beim ersten Mal erst herunter.
    var startTimeout: TimeInterval = 120
    /// So lange wartet ein Aufruf auf ein Lebenszeichen (Antwort oder Fortschritt).
    var callTimeout: TimeInterval = 300
    /// Schweigt der Server so lange zur neuen Fassung, fragt ScriptX zusätzlich mit `initialize`.
    var probeTimeout: TimeInterval = 5

    private let name: String
    private let process: Process
    private let input = Pipe()
    private let lock = NSLock()
    private let writer = DispatchQueue(label: "scriptx.mcp.client.write")
    private var waiting: [Int: Waiting] = [:]
    private var modern = false
    private var nextID = 1
    private var closed = false
    private var errorText = Data()

    init(name: String, process: Process) {
        self.name = name
        self.process = process
    }

    var isOpen: Bool { lock.withLock { !closed } }

    /// Spricht der Server eine alte Fassung mit `initialize`?
    var isLegacy: Bool { lock.withLock { !modern } }

    /// Startet den Server und handelt das Protokoll aus. `probe`: erst nach der neuen Fassung fragen.
    func open(probe: Bool = true) async throws {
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
        if probe { try await negotiate() } else { try finishHandshake(try await wrap { try await self.handshake() }) }
    }

    private enum Step {
        case discover(Result<Object, Error>)
        case quiet
        case initialize(Result<Object, Error>)
    }

    /// Fragt mit `server/discover` nach der neuen Fassung. Ein Fehler heißt: alter Server, also `initialize`. Manche alten Server
    /// schweigen stattdessen (oder laden noch); dann laufen beide Anfragen, und die erste brauchbare Antwort zählt.
    private func negotiate() async throws {
        let (steps, feed) = AsyncStream.makeStream(of: Step.self)
        var tasks: [Task<Void, Never>] = [
            Task { _ = feed.yield(.discover(await Self.result { try await self.rpc("server/discover", self.modernParams([:]), timeout: self.startTimeout) })) },
            Task { [probeTimeout] in
                try? await Task.sleep(nanoseconds: UInt64(probeTimeout * 1_000_000_000))
                _ = feed.yield(.quiet)
            },
        ]
        defer { tasks.forEach { $0.cancel() } }
        var initializing = false
        var discovering = true
        var failure: Error?
        func initialize() {
            guard !initializing else { return }
            initializing = true
            tasks.append(Task { _ = feed.yield(.initialize(await Self.result { try await self.handshake() })) })
        }
        func useShared(_ versions: [String]) throws {
            if versions.contains(MCPProtocol.modern) {
                lock.withLock { modern = true }
            } else if versions.contains(where: MCPProtocol.legacy.contains) {
                initialize()
            } else {
                throw unknownVersion(versions.joined(separator: ", "))
            }
        }
        for await step in steps {
            switch step {
            case .discover(.success(let answer)):
                discovering = false
                try useShared(answer.value["supportedVersions"] as? [String] ?? [])
                if !isLegacy { return }
                if let failure { throw failure }
            case .discover(.failure(let error)):
                discovering = false
                if let e = error as? RPCError {
                    if e.code == MCPProtocol.unsupportedVersion {
                        // Kennt er die neue Fassung doch nicht, bleibt nur eine alte.
                        try useShared(e.supported.filter { $0 != MCPProtocol.modern })
                    } else if MCPProtocol.modernErrors.contains(e.code) {
                        throw describe(e)
                    }
                } else if !Task.isCancelled, !isOpen, !initializing {
                    throw ProbeEnded()
                }
                if let failure { throw failure }
                initialize()
            case .quiet:
                if discovering { initialize() }
            case .initialize(.success(let answer)):
                try finishHandshake(answer)
                return
            case .initialize(.failure(let error)):
                // Ein neuer Server lehnt `initialize` ab; seine Antwort auf `server/discover` kann noch kommen.
                failure = describe(error)
                if !discovering || !(error is RPCError) { throw describe(error) }
            }
        }
        throw CancellationError()
    }

    private static func result(_ body: () async throws -> Object) async -> Result<Object, Error> {
        do { return .success(try await body()) } catch { return .failure(error) }
    }

    private func handshake() async throws -> Object {
        try await rpc("initialize", [
            "protocolVersion": MCPProtocol.legacy[0],
            "capabilities": [String: Any](),
            "clientInfo": Self.clientInfo,
        ], timeout: startTimeout)
    }

    private func finishHandshake(_ answer: Object) throws {
        let version = answer.value["protocolVersion"] as? String ?? ""
        guard MCPProtocol.legacy.contains(version) else { throw unknownVersion(version) }
        send(["jsonrpc": "2.0", "method": "notifications/initialized"])
    }

    private func unknownVersion(_ version: String) -> WireError {
        WireError("host_error", "Der MCP-Server „\(name)“ spricht eine unbekannte Protokollfassung (\(version)).")
    }

    private static var clientInfo: [String: Any] { ["name": "ScriptX", "version": HostDispatcher.hostVersion] }

    /// Ergänzt, was die neue Fassung an jeder Anfrage verlangt.
    private func modernParams(_ params: [String: Any]) -> [String: Any] {
        var p = params
        p["_meta"] = (params["_meta"] as? [String: Any] ?? [:]).merging([
            MCPProtocol.versionKey: MCPProtocol.modern,
            MCPProtocol.clientKey: Self.clientInfo,
            MCPProtocol.capabilitiesKey: [String: Any](),
        ]) { $1 }
        return p
    }

    func listTools() async throws -> UncheckedBox<[[String: Any]]> { try await list("tools/list", "tools") }

    /// Ressourcen, Vorlagen und Prompts bietet nicht jeder Server an: Kennt er die Anfrage nicht, ist die Liste leer.
    func listOptional(_ method: String, _ field: String) async throws -> UncheckedBox<[[String: Any]]> {
        try await list(method, field, optional: true)
    }

    private func list(_ method: String, _ field: String, optional: Bool = false) async throws -> UncheckedBox<[[String: Any]]> {
        var items: [[String: Any]] = []
        var cursor: String?
        // Grenze, falls ein Server nie mit dem Blättern aufhört
        for _ in 0..<100 {
            let params = UncheckedBox(value: withProtocol(cursor.map { ["cursor": $0] } ?? [:]))
            let page: [String: Any]
            do {
                page = try await rpc(method, params.value, timeout: callTimeout).value
            } catch let e as RPCError where optional && e.code == MCPProtocol.methodNotFound {
                break
            } catch { throw describe(error) }
            items += page[field] as? [[String: Any]] ?? []
            cursor = page["nextCursor"] as? String
            if cursor == nil { break }
        }
        return UncheckedBox(value: items)
    }

    func callTool(_ tool: String, _ arguments: Object, onProgress: Progress? = nil) async throws -> Object {
        try await complete("tools/call", UncheckedBox(value: ["name": tool, "arguments": arguments.value]), name: tool, onProgress: onProgress)
    }

    func readResource(_ uri: String) async throws -> Object {
        try await complete("resources/read", UncheckedBox(value: ["uri": uri]), name: uri) { e in
            guard [MCPProtocol.legacyResourceNotFound, MCPProtocol.invalidParams].contains(e.code) else { return nil }
            return WireError("not_found", "MCP-Server „\(self.name)“: \(e.message)")
        }
    }

    func getPrompt(_ prompt: String, _ arguments: Object) async throws -> Object {
        try await complete("prompts/get", UncheckedBox(value: ["name": prompt, "arguments": arguments.value]), name: prompt)
    }

    /// Anfrage, auf die der Server in der neuen Fassung auch mit „noch einmal“ antworten darf. `failure` übersetzt besondere Fehler.
    private func complete(_ method: String, _ start: Object, name: String, onProgress: Progress? = nil,
                          failure: (RPCError) -> WireError? = { _ in nil }) async throws -> Object {
        var params = start.value
        for _ in 0..<10 {
            let p = UncheckedBox(value: withProtocol(params))
            let answer: Object
            do {
                answer = try await rpc(method, p.value, timeout: callTimeout, onProgress: onProgress ?? { _ in })
            } catch {
                throw (error as? RPCError).flatMap(failure) ?? describe(error)
            }
            guard let type = answer.value["resultType"] as? String, type != "complete" else { return answer }
            // „input_required“ ohne Fragen heißt nur: mit dieser Kennung noch einmal anfragen.
            guard type == "input_required", (answer.value["inputRequests"] as? [String: Any] ?? [:]).isEmpty,
                  let state = answer.value["requestState"] as? String else { break }
            params["requestState"] = state
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        throw WireError("host_error", "„\(name)“ braucht Rückfragen, die ScriptX nicht unterstützt.")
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

    private func withProtocol(_ params: [String: Any]) -> [String: Any] { isLegacy ? params : modernParams(params) }

    private func wrap(_ body: () async throws -> Object) async throws -> Object {
        do { return try await body() } catch { throw describe(error) }
    }

    private func describe(_ error: Error) -> Error {
        guard let e = error as? RPCError else { return error }
        return WireError("host_error", "MCP-Server „\(name)“: \(e.message)")
    }

    /// `onProgress` gesetzt = der Server darf Fortschritt melden; jede Meldung verlängert die Wartezeit.
    private func rpc(_ method: String, _ params: [String: Any], timeout: TimeInterval, onProgress: Progress? = nil) async throws -> Object {
        let id = lock.withLock { () -> Int in
            defer { nextID += 1 }
            return nextID
        }
        var params = params
        if onProgress != nil { params["_meta"] = (params["_meta"] as? [String: Any] ?? [:]).merging(["progressToken": id]) { $1 } }
        let message = UncheckedBox(value: ["jsonrpc": "2.0", "id": id, "method": method, "params": params] as [String: Any])
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Object, Error>) in
                let open = lock.withLock { () -> Bool in
                    guard !closed, !Task.isCancelled else { return false }
                    waiting[id] = Waiting(continuation: c, timeout: timeout, onProgress: onProgress)
                    return true
                }
                guard open else {
                    c.resume(throwing: Task.isCancelled ? WireError("cancelled", "Abgebrochen") : endedError())
                    return
                }
                send(message.value)
                watch(id, after: timeout)
            }
        } onCancel: {
            giveUp(id, WireError("cancelled", "Abgebrochen"))
        }
    }

    /// Gibt auf, wenn seit dem letzten Lebenszeichen die Wartezeit um ist.
    private func watch(_ id: Int, after seconds: TimeInterval) {
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, let w = self.lock.withLock({ self.waiting[id] }) else { return }
            let left = w.lastSign.addingTimeInterval(w.timeout).timeIntervalSinceNow
            if left > 0.001 { return self.watch(id, after: left) }
            self.giveUp(id, WireError("host_error", "Der MCP-Server „\(self.name)“ hat nach \(Int(w.timeout)) Sekunden nicht geantwortet."))
        }
    }

    /// Wartet nicht länger auf eine Antwort und sagt es dem Server.
    private func giveUp(_ id: Int, _ error: Error) {
        guard let c = lock.withLock({ waiting.removeValue(forKey: id) })?.continuation else { return }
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
            if method == "notifications/progress" { progress(message["params"] as? [String: Any] ?? [:]) }
            // Anfragen des Servers (nur alte Fassungen): nur ping; ScriptX bietet ihm sonst nichts an. Mitteilungen brauchen keine Antwort.
            guard let id = message["id"], isLegacy else { return }
            send(method == "ping" ? ["jsonrpc": "2.0", "id": id, "result": [String: Any]()]
                : ["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Method not found: \(method)"]])
            return
        }
        guard let id = (message["id"] as? NSNumber)?.intValue, let c = lock.withLock({ waiting.removeValue(forKey: id) })?.continuation else { return }
        if let error = message["error"] as? [String: Any] {
            c.resume(throwing: RPCError(code: (error["code"] as? NSNumber)?.intValue ?? 0, message: error["message"] as? String ?? "?",
                                        supported: (error["data"] as? [String: Any])?["supported"] as? [String] ?? []))
        } else {
            c.resume(returning: UncheckedBox(value: message["result"] as? [String: Any] ?? [:]))
        }
    }

    private func progress(_ p: [String: Any]) {
        guard let id = (p["progressToken"] as? NSNumber)?.intValue, let value = p["progress"] as? NSNumber else { return }
        let report = lock.withLock { () -> Progress? in
            waiting[id]?.lastSign = Date()
            return waiting[id]?.onProgress
        }
        report?(["progress": value, "total": p["total"] as? NSNumber ?? NSNull(), "message": p["message"] as? String ?? NSNull()] as [String: Any])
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
            return waiting.values.map(\.continuation)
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

    func call(_ method: String, _ p: [String: Any], emit: @escaping @Sendable (String, [String: Any]) -> Void = { _, _ in }, done: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        if method == "mcp.servers" {
            done(.success(["servers": servers().map(\.name)]))
            return
        }
        guard let server = p["server"] as? String else { done(.failure(WireError("invalid_params", "Parameter fehlt: \("server")"))); return }
        // Was gemeint ist: Werkzeug, Adresse oder Prompt; die Listen brauchen nichts.
        let key = ["mcp.callTool": "tool", "mcp.readResource": "uri", "mcp.getPrompt": "prompt"][method]
        let target = key.flatMap { p[$0] as? String }
        if let key, target == nil { done(.failure(WireError("invalid_params", "Parameter fehlt: \(key)"))); return }
        // Will das Script den Fortschritt, gibt es eine Kennung mit; sie kommt in jedem Ereignis zurück.
        let onProgress = (p["progress"] as? String).map { id -> MCPConnection.Progress in
            { emit("mcp.progress", $0.merging(["id": id]) { $1 }) }
        }
        let arguments = UncheckedBox(value: p["arguments"] as? [String: Any] ?? [:])
        Task {
            let started = Date()
            var result: Result<Any?, Error>
            do {
                let connection = try await connection(to: server)
                switch method {
                case "mcp.callTool": result = .success(try await connection.callTool(target ?? "", arguments, onProgress: onProgress).value)
                case "mcp.readResource": result = .success(try await connection.readResource(target ?? "").value)
                case "mcp.getPrompt": result = .success(try await connection.getPrompt(target ?? "", arguments).value)
                case "mcp.listResources": result = .success(["resources": try await connection.listOptional("resources/list", "resources").value])
                case "mcp.listResourceTemplates":
                    result = .success(["templates": try await connection.listOptional("resources/templates/list", "resourceTemplates").value])
                case "mcp.listPrompts": result = .success(["prompts": try await connection.listOptional("prompts/list", "prompts").value])
                default: result = .success(["tools": try await connection.listTools().value])
                }
            } catch is CancellationError {
                result = .failure(WireError("cancelled", "Abgebrochen"))
            } catch {
                result = .failure(error)
            }
            let ms = Int((Date().timeIntervalSince(started) * 1000).rounded())
            var line = "MCP \(server): \(target ?? String(method.dropFirst(4)))"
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
