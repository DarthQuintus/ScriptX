import Foundation

/// MCP-Server über stdio (`scriptx mcp`, in der App `ScriptX mcp`): stellt die Werkzeuge aller gerade laufenden
/// Scripts (`AITools`) einer KI-App bereit (Claude-App, Claude Code, Codex), dazu die eingebauten Werkzeuge der App und
/// Scripts, die sie bei Bedarf startet (`ToolCatalog`). Läuft ScriptX dafür noch nicht, startet der Server es im Hintergrund. Die Scripts laufen in anderen Prozessen
/// (App oder CLI); dieser Server findet sie über die Sockets in `ToolRegistry.defaultDirectory`.
/// Protokoll: JSON-RPC 2.0, eine Nachricht je Zeile (MCP „stdio transport“). Alte (mit `initialize`) und neue Fassung
/// (`MCPProtocol.modern`) nebeneinander: Welche gilt, sagt jede Anfrage selbst.
public final class MCPServer: @unchecked Sendable {
    enum Route {
        /// Werkzeug eines laufenden Scripts
        case live(socket: String, server: String)
        /// Werkzeug der App; `script` gesetzt = dieses Script dafür starten
        case app(script: String?)
    }

    struct Exposed {
        let tool: String
        let route: Route
        let definition: [String: Any]
    }

    /// Offene Anfrage einer KI-App – damit sie sich abbrechen lässt.
    private final class OpenCall: @unchecked Sendable {
        let token = UUID().uuidString
        let progressToken: Any?
        private let lock = NSLock()
        private var cancelled = false

        init(progressToken: Any?) { self.progressToken = progressToken }

        var isCancelled: Bool { lock.withLock { cancelled } }
        func cancel() { lock.withLock { cancelled = true } }
    }

    let directory: String
    private let send: @Sendable (String) -> Void
    private let lock = NSLock()
    private var exposed: [String: Exposed] = [:]
    /// Einmal vergebene Namen gelten, solange der Server läuft: Ein Name zeigt nie plötzlich auf ein anderes Script.
    private var names: [String: String] = [:]
    private var open: [String: OpenCall] = [:]
    private let launchApp: @Sendable () -> Void
    /// So lange darf ScriptX zum Starten brauchen.
    var launchTimeout: Double = 20
    /// Stand der Liste, den die KI-App kennt (geholt oder gemeldet); nil = noch nie geholt.
    private var signature: String?
    private var initialized = false
    /// Offene `subscriptions/listen` (neue Fassung): Schlüssel → Kennung der Anfrage und ob sie die Werkzeugliste betrifft
    private var subscriptions: [String: (id: Any, tools: Bool)] = [:]
    private let work = DispatchQueue(label: "scriptx.mcp.calls", attributes: .concurrent)

    public init(directory: String = ToolRegistry.defaultDirectory, launchApp: @escaping @Sendable () -> Void = MCPServer.openApp,
                send: @escaping @Sendable (String) -> Void) {
        self.directory = directory
        self.launchApp = launchApp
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
        server.endSubscriptions()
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
            if method == "notifications/cancelled", let request = params["requestId"] { cancel(Self.key(request)) }
            return
        }
        let meta = params["_meta"] as? [String: Any] ?? [:]
        // `initialize` gibt es nur in den alten Fassungen, `server/discover` nur in der neuen.
        let modern = method != "initialize" && (meta[MCPProtocol.versionKey] != nil || method == "server/discover")
        if modern {
            guard let version = meta[MCPProtocol.versionKey] as? String, meta[MCPProtocol.capabilitiesKey] is [String: Any] else {
                reply(id: id, error: (-32602, "_meta: \(MCPProtocol.versionKey) and \(MCPProtocol.capabilitiesKey) are required"))
                return
            }
            guard version == MCPProtocol.modern else {
                reply(id: id, error: (MCPProtocol.unsupportedVersion, "Unsupported protocol version"),
                      data: ["supported": [MCPProtocol.modern], "requested": version])
                return
            }
        }
        switch method {
        case "server/discover":
            reply(id: id, result: Self.modernResult([
                "supportedVersions": [MCPProtocol.modern],
                "capabilities": ["tools": ["listChanged": true]],
                "instructions": Self.instructions,
            ], ttl: 3_600_000))
        case "subscriptions/listen" where modern:
            let tools = (params["notifications"] as? [String: Any])?["toolsListChanged"] as? Bool == true
            let accepted: [String: Any] = tools ? ["toolsListChanged": true] : [:]
            let params: [String: Any] = ["_meta": [MCPProtocol.subscriptionKey: id], "notifications": accepted]
            let line = Self.encode(["jsonrpc": "2.0", "method": "notifications/subscriptions/acknowledged", "params": params])
            // Bestätigen und eintragen in einem: Vor der Bestätigung darf keine Meldung hinausgehen.
            lock.withLock {
                subscriptions[Self.key(id)] = (id, tools)
                send(line)
            }
        case "initialize":
            let wanted = params["protocolVersion"] as? String ?? ""
            reply(id: id, result: [
                "protocolVersion": MCPProtocol.legacy.contains(wanted) ? wanted : MCPProtocol.legacy[0],
                "capabilities": ["tools": ["listChanged": true]],
                "serverInfo": Self.serverInfo,
                "instructions": Self.instructions,
            ])
        case "ping" where !modern:
            reply(id: id, result: [:])
        case "tools/list":
            work.async {
                let tools = self.refresh()
                self.lock.withLock { self.signature = Self.signature(tools) }
                // Die Liste kann sich jederzeit ändern: nicht zwischenspeichern (ttl 0).
                self.reply(id: id, result: modern ? Self.modernResult(["tools": tools], ttl: 0) : ["tools": tools])
            }
        case "tools/call":
            guard let name = params["name"] as? String else {
                reply(id: id, error: (-32602, "name fehlt"))
                return
            }
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            let call = OpenCall(progressToken: meta["progressToken"])
            let key = Self.key(id)
            lock.withLock { open[key] = call }
            work.async {
                let result = self.call(name, arguments, call)
                self.lock.withLock { self.open[key] = nil }
                // Auf eine abgebrochene Anfrage antwortet der Server nicht (MCP „cancellation“).
                if !call.isCancelled { self.reply(id: id, result: modern ? Self.modernResult(result) : result) }
            }
        default:
            reply(id: id, error: (-32601, "Method not found: \(method)"))
        }
    }

    private static var serverInfo: [String: Any] { ["name": "scriptx", "title": "ScriptX", "version": HostDispatcher.hostVersion] }

    /// Antwort im Format der neuen Fassung; `ttl` (ms) nur bei Antworten, die sich zwischenspeichern ließen.
    private static func modernResult(_ result: [String: Any], ttl: Int? = nil) -> [String: Any] {
        var r = result
        r["resultType"] = "complete"
        r["_meta"] = [MCPProtocol.serverKey: serverInfo]
        if let ttl {
            r["ttlMs"] = ttl
            r["cacheScope"] = "private"
        }
        return r
    }

    /// Der Server endet: offene Abos sauber abschließen.
    func endSubscriptions() {
        let open = lock.withLock { () -> [Any] in
            defer { subscriptions = [:] }
            return subscriptions.values.map(\.id)
        }
        for id in open { reply(id: id, result: ["resultType": "complete", "_meta": [MCPProtocol.subscriptionKey: id]]) }
    }

    /// Wartet, bis alle angenommenen Anfragen beantwortet sind (Eingabe zu Ende).
    func waitForOpenRequests() {
        work.sync(flags: .barrier) {}
    }

    static var instructions: String {
        String(localized: "ScriptX führt Scriptable-kompatible JavaScript-Scripts auf dem Mac aus. Werkzeuge mit scriptx_ gehören zu ScriptX selbst (Scripts lesen, ausführen, Änderungen vorschlagen – je nachdem, was der Nutzer eingeschaltet hat), alle anderen bieten Scripts an. Die Liste ändert sich, wenn Scripts starten oder enden.", bundle: .module)
    }

    // MARK: Werkzeuge

    private struct Candidate {
        let script: String
        let server: String
        let route: Route
        let tools: [[String: Any]]
    }

    /// Fragt alle Sockets ab, liest die Liste der App dazu und baut die Werkzeugliste neu.
    @discardableResult
    func refresh() -> [[String: Any]] {
        let catalog = ToolCatalog.read(directory: directory)
        var candidates: [Candidate] = []
        for socket in sockets() {
            guard let answer = try? LocalSocket.request(socket, ["op": "list"], timeout: 3),
                  let servers = answer["servers"] as? [[String: Any]] else { continue }
            for server in servers {
                guard let id = server["id"] as? String else { continue }
                let name = server["name"] as? String ?? ""
                candidates.append(Candidate(script: server["script"] as? String ?? name, server: name, route: .live(socket: socket, server: id),
                                            tools: server["tools"] as? [[String: Any]] ?? []))
            }
        }
        // Läuft ein Script schon, gelten seine aktuellen Werkzeuge, sonst die zuletzt bekannten.
        let live = Set(candidates.map(\.script))
        for s in catalog.scripts where !live.contains(s.script) {
            candidates.append(Candidate(script: s.script, server: s.name, route: .app(script: s.script), tools: s.tools))
        }
        // Feste Reihenfolge, unabhängig davon, welcher Prozess zuerst antwortet.
        candidates = candidates.enumerated().sorted { ($0.element.script, $0.offset) < ($1.element.script, $1.offset) }.map(\.element)

        return lock.withLock {
            var found: [String: Exposed] = [:]
            var list: [[String: Any]] = []
            for tool in BuiltinTool.allCases where catalog.builtin.contains(tool.group) {
                found[tool.rawValue] = Exposed(tool: tool.rawValue, route: .app(script: nil), definition: tool.definition)
                list.append(tool.definition)
            }
            for c in candidates {
                for tool in c.tools {
                    guard let original = tool["name"] as? String else { continue }
                    var key = c.script + "\u{0}" + original
                    // Dasselbe Script läuft zweimal: Der zweite Lauf bekommt eigene Namen.
                    if let taken = names[key], found[taken] != nil {
                        guard case .live(_, let id) = c.route else { continue }
                        key += "\u{0}" + id
                    }
                    let name = exposedName(original, key: key)
                    var definition = tool
                    definition["name"] = name
                    let description = tool["description"] as? String ?? ""
                    let origin = String(localized: "aus dem ScriptX-Script „\(c.server)“", bundle: .module)
                    definition["description"] = description.isEmpty ? origin : "\(description) (\(origin))"
                    found[name] = Exposed(tool: original, route: c.route, definition: definition)
                    list.append(definition)
                }
            }
            exposed = found
            return list
        }
    }

    /// Name für ein Werkzeug (nur mit gehaltener Sperre). Ist der eigene Name schon vergeben – auch an ein Script,
    /// das inzwischen beendet ist –, bekommt das spätere eine Nummer.
    private func exposedName(_ original: String, key: String) -> String {
        if let known = names[key] { return known }
        let taken = Set(names.values).union(BuiltinTool.allCases.map(\.rawValue))
        var name = original
        var n = 2
        while taken.contains(name) {
            name = "\(original.prefix(60))_\(n)"
            n += 1
        }
        names[key] = name
        return name
    }

    /// Hat sich die Liste geändert, erfährt es die KI-App (notifications/tools/list_changed): nach `initialize` ohne Weiteres,
    /// in der neuen Fassung über ihre Abos. Hört gerade niemand zu, bleibt die Änderung vorgemerkt.
    func checkForChanges() {
        let after = Self.signature(refresh())
        lock.withLock {
            guard let known = signature, known != after else { return }
            let listening = subscriptions.values.filter(\.tools).map(\.id)
            guard initialized || !listening.isEmpty else { return }
            signature = after
            let method = "notifications/tools/list_changed"
            if initialized { send(Self.encode(["jsonrpc": "2.0", "method": method])) }
            for id in listening {
                send(Self.encode(["jsonrpc": "2.0", "method": method, "params": ["_meta": [MCPProtocol.subscriptionKey: id]]]))
            }
        }
    }

    private func call(_ name: String, _ arguments: [String: Any], _ open: OpenCall) -> [String: Any] {
        var problem: String?
        // Ein zweiter Versuch, falls das Script oder ScriptX seit der letzten Abfrage endete; dann wurde noch nichts ausgeführt.
        for attempt in 0..<2 {
            var target = attempt == 0 ? lock.withLock { exposed[name] } : nil
            if target == nil {
                refresh()
                target = lock.withLock { exposed[name] }
            }
            guard let target else { break }
            var message: [String: Any] = ["tool": target.tool, "arguments": arguments, "call": open.token, "wantsProgress": open.progressToken != nil]
            let socket: String
            switch target.route {
            case .live(let path, let server):
                socket = path
                message["op"] = "call"
                message["server"] = server
            case .app(let script):
                guard let path = appSocket(open) else {
                    return AIToolsHost.failure(String(localized: "ScriptX ließ sich nicht starten. Öffne die App und versuche es erneut.", bundle: .module))
                }
                socket = path
                message["op"] = "app"
                message["script"] = script
            }
            if open.isCancelled { return [:] }
            do {
                let answer = try LocalSocket.request(socket, message, timeout: ToolRegistry.callTimeout + 10) { self.progress($0, open) }
                if answer["gone"] as? Bool == true {
                    problem = answer["error"] as? String
                    continue
                }
                if let error = answer["error"] as? String { return AIToolsHost.failure(error) }
                var result: [String: Any] = ["content": answer["content"] as? [Any] ?? [], "isError": (answer["isError"] as? Bool) ?? false]
                result["structuredContent"] = answer["structuredContent"]
                return result
            } catch let e as LocalSocket.ConnectFailure {
                problem = String(localized: "ScriptX ist nicht erreichbar: \(e.description)", bundle: .module)
            } catch {
                return AIToolsHost.failure(String(localized: "ScriptX ist nicht erreichbar: \(String(describing: error))", bundle: .module))
            }
        }
        return AIToolsHost.failure(problem ?? String(localized: "Werkzeug „\(name)“ gibt es nicht (mehr). Läuft das Script noch?", bundle: .module))
    }

    private func progress(_ p: [String: Any], _ open: OpenCall) {
        guard let token = open.progressToken, !open.isCancelled else { return }
        send(Self.encode(["jsonrpc": "2.0", "method": "notifications/progress", "params": p.merging(["progressToken": token]) { $1 }]))
    }

    /// Die KI-App will die Antwort nicht mehr: dem Script Bescheid geben.
    private func cancel(_ key: String) {
        guard let call = lock.withLock({ () -> OpenCall? in
            subscriptions[key] = nil
            return open[key]
        }) else { return }
        call.cancel()
        DispatchQueue.global(qos: .userInitiated).async {
            // Der Aufruf ist vielleicht gerade erst unterwegs: kurz wiederholen, bis ihn jemand kennt.
            for _ in 0..<20 where self.lock.withLock({ self.open[key] === call }) {
                for socket in self.sockets() {
                    let answer = try? LocalSocket.request(socket, ["op": "cancel", "call": call.token], timeout: 3)
                    if answer?["found"] as? Bool == true { return }
                }
                Thread.sleep(forTimeInterval: 0.1)
            }
        }
    }

    /// Socket der laufenden App; startet sie bei Bedarf im Hintergrund.
    private func appSocket(_ open: OpenCall) -> String? {
        func find() -> String? {
            sockets().first { (try? LocalSocket.request($0, ["op": "list"], timeout: 3))?["app"] as? Bool == true }
        }
        if let path = find() { return path }
        launchApp()
        let end = Date().addingTimeInterval(launchTimeout)
        while Date() < end, !open.isCancelled {
            Thread.sleep(forTimeInterval: 0.2)
            if let path = find() { return path }
        }
        return nil
    }

    /// Parameter, mit dem der Server die App startet: ohne Fenster.
    public static let launchArgument = "--for-tools"

    public static let openApp: @Sendable () -> Void = {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        let bundle = Bundle.main.bundlePath
        var arguments = ["-g"] + (bundle.hasSuffix(".app") ? ["-a", bundle] : ["-b", ScriptXSettings.appID])
        // Probeläufe mit eigenen Ordnern: Die App soll dieselben nutzen.
        for (key, value) in ProcessInfo.processInfo.environment where key.hasPrefix("SCRIPTX_") { arguments += ["--env", "\(key)=\(value)"] }
        p.arguments = arguments + ["--args", launchArgument]
        p.standardOutput = FileHandle.nullDevice // stdout gehört dem Protokoll
        p.standardError = FileHandle.nullDevice
        try? p.run()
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

    /// Kennung einer Anfrage (Zahl oder Text) als Schlüssel.
    private static func key(_ id: Any) -> String { id is String ? "s\(id)" : "n\(id)" }

    static func signature(_ list: [[String: Any]]) -> String {
        (try? JSONSerialization.data(withJSONObject: list, options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    // MARK: JSON-RPC

    private func reply(id: Any, result: [String: Any]) {
        send(Self.encode(["jsonrpc": "2.0", "id": id, "result": result]))
    }

    private func reply(id: Any, error: (Int, String), data: [String: Any]? = nil) {
        var e: [String: Any] = ["code": error.0, "message": error.1]
        e["data"] = data
        send(Self.encode(["jsonrpc": "2.0", "id": id, "error": e]))
    }

    static func encode(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}
