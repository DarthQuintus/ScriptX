import Foundation

/// MCP-Server über stdio (`scriptx mcp`, in der App `ScriptX mcp`): stellt Werkzeuge, Ressourcen und Prompts aller gerade laufenden
/// Scripts (`AITools`) einer KI-App bereit (Claude-App, Claude Code, Codex), dazu die eingebauten Werkzeuge der App und
/// Scripts, die sie bei Bedarf startet (`ToolCatalog`). Läuft ScriptX dafür noch nicht, startet der Server es im Hintergrund. Die Scripts laufen in anderen Prozessen
/// (App oder CLI); dieser Server findet sie über die Sockets in `ToolRegistry.defaultDirectory`.
/// Protokoll: JSON-RPC 2.0, eine Nachricht je Zeile (MCP „stdio transport“). Alte (mit `initialize`) und neue Fassung
/// (`MCPProtocol.modern`) nebeneinander: Welche gilt, sagt jede Anfrage selbst.
public final class MCPServer: @unchecked Sendable {
    enum Route {
        /// Angebot eines laufenden Scripts
        case live(socket: String, server: String)
        /// Werkzeug der App; `script` gesetzt = dieses Script dafür starten
        case app(script: String?)
    }

    struct Exposed {
        /// Name im Script
        let name: String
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
    /// Je Art: nach außen sichtbarer Name (bei Ressourcen die Adresse) → Ziel
    private var exposed: [ToolOffer.Kind: [String: Exposed]] = [:]
    /// Einmal vergebene Namen gelten, solange der Server läuft: Ein Name zeigt nie plötzlich auf ein anderes Script.
    private var names: [ToolOffer.Kind: [String: String]] = [:]
    private var open: [String: OpenCall] = [:]
    private let launchApp: @Sendable () -> Void
    /// So lange darf ScriptX zum Starten brauchen.
    var launchTimeout: Double = 20
    /// Stand der Listen, den die KI-App kennt (geholt oder gemeldet); fehlt er, hat sie die Liste noch nie geholt.
    private var signatures: [ToolOffer.Kind: String] = [:]
    private var initialized = false
    /// Offene `subscriptions/listen` (neue Fassung): Schlüssel → Kennung der Anfrage und welche Listen sie betrifft
    private var subscriptions: [String: (id: Any, kinds: Set<ToolOffer.Kind>)] = [:]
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
                "capabilities": Self.capabilities,
                "instructions": Self.instructions,
            ], ttl: 3_600_000))
        case "subscriptions/listen" where modern:
            let wanted = params["notifications"] as? [String: Any] ?? [:]
            let kinds = Set(ToolOffer.Kind.allCases.filter { wanted[$0.subscription] as? Bool == true })
            let accepted = Dictionary(uniqueKeysWithValues: kinds.map { ($0.subscription, true) })
            let params: [String: Any] = ["_meta": [MCPProtocol.subscriptionKey: id], "notifications": accepted]
            let line = Self.encode(["jsonrpc": "2.0", "method": "notifications/subscriptions/acknowledged", "params": params])
            // Bestätigen und eintragen in einem: Vor der Bestätigung darf keine Meldung hinausgehen.
            lock.withLock {
                subscriptions[Self.key(id)] = (id, kinds)
                send(line)
            }
        case "initialize":
            let wanted = params["protocolVersion"] as? String ?? ""
            reply(id: id, result: [
                "protocolVersion": MCPProtocol.legacy.contains(wanted) ? wanted : MCPProtocol.legacy[0],
                "capabilities": Self.capabilities,
                "serverInfo": Self.serverInfo,
                "instructions": Self.instructions,
            ])
        case "ping" where !modern:
            reply(id: id, result: [:])
        case "tools/list": list(.tool, id: id, modern: modern)
        case "resources/list": list(.resource, id: id, modern: modern)
        case "prompts/list": list(.prompt, id: id, modern: modern)
        case "resources/templates/list":
            // Scripts bieten nur feste Adressen an; manche KI-Apps fragen trotzdem.
            let result: [String: Any] = ["resourceTemplates": [Any]()]
            reply(id: id, result: modern ? Self.modernResult(result, ttl: 3_600_000) : result)
        case "tools/call":
            guard let name = params["name"] as? String else {
                reply(id: id, error: (-32602, "name fehlt"))
                return
            }
            run(.tool, name, params, id: id) { answer in
                // Fehler eines Werkzeugs sind ein Ergebnis: Die KI soll sie lesen und darauf eingehen.
                var result: [String: Any] = ["content": answer["content"] as? [Any] ?? [], "isError": answer["isError"] as? Bool ?? false]
                result["structuredContent"] = answer["structuredContent"]
                self.reply(id: id, result: modern ? Self.modernResult(result) : result)
            }
        case "resources/read":
            guard let uri = params["uri"] as? String else {
                reply(id: id, error: (-32602, "uri fehlt"))
                return
            }
            run(.resource, uri, params, id: id) { answer in
                guard let contents = answer["contents"] as? [[String: Any]] else {
                    let unknown = answer["unknown"] as? Bool == true
                    let code = unknown ? (modern ? -32602 : MCPProtocol.legacyResourceNotFound) : -32603
                    self.reply(id: id, error: (code, Self.errorText(answer)), data: ["uri": uri])
                    return
                }
                let result: [String: Any] = ["contents": contents.map { $0.merging(["uri": uri]) { $1 } }]
                self.reply(id: id, result: modern ? Self.modernResult(result, ttl: 0) : result)
            }
        case "prompts/get":
            guard let name = params["name"] as? String else {
                reply(id: id, error: (-32602, "name fehlt"))
                return
            }
            run(.prompt, name, params, id: id) { answer in
                guard let messages = answer["messages"] as? [[String: Any]] else {
                    self.reply(id: id, error: (answer["unknown"] as? Bool == true ? -32602 : -32603, Self.errorText(answer)))
                    return
                }
                var result: [String: Any] = ["messages": messages]
                result["description"] = self.lock.withLock { self.exposed[.prompt]?[name]?.definition["description"] }
                self.reply(id: id, result: modern ? Self.modernResult(result) : result)
            }
        default:
            reply(id: id, error: (-32601, "Method not found: \(method)"))
        }
    }

    /// Alle drei Arten immer melden: Scripts können jederzeit etwas anbieten, die Fähigkeiten stehen aber nur einmal am Anfang fest.
    private static var capabilities: [String: Any] {
        Dictionary(uniqueKeysWithValues: ToolOffer.Kind.allCases.map { ($0.list, ["listChanged": true]) })
    }

    private func list(_ kind: ToolOffer.Kind, id: Any, modern: Bool) {
        work.async {
            let list = self.refresh()[kind]
            self.lock.withLock { self.signatures[kind] = Self.signature(list) }
            // Die Liste kann sich jederzeit ändern: nicht zwischenspeichern (ttl 0).
            self.reply(id: id, result: modern ? Self.modernResult([kind.list: list], ttl: 0) : [kind.list: list])
        }
    }

    /// Führt eine Anfrage an ein Script oder die App aus; sie lässt sich bis zur Antwort abbrechen.
    private func run(_ kind: ToolOffer.Kind, _ name: String, _ params: [String: Any], id: Any, done: @escaping ([String: Any]) -> Void) {
        let arguments = params["arguments"] as? [String: Any] ?? [:]
        let call = OpenCall(progressToken: (params["_meta"] as? [String: Any])?["progressToken"])
        let key = Self.key(id)
        lock.withLock { open[key] = call }
        work.async {
            let answer = self.call(kind, name, arguments, call)
            self.lock.withLock { self.open[key] = nil }
            // Auf eine abgebrochene Anfrage antwortet der Server nicht (MCP „cancellation“).
            if !call.isCancelled { done(answer) }
        }
    }

    private static func errorText(_ answer: [String: Any]) -> String {
        (answer["content"] as? [[String: Any]])?.first?["text"] as? String ?? "Internal error"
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

    // MARK: Angebote

    private struct Candidate {
        let script: String
        let server: String
        let route: Route
        let offer: ToolOffer
    }

    /// Fragt alle Sockets ab, liest die Liste der App dazu und baut die Listen neu.
    @discardableResult
    func refresh() -> ToolOffer {
        let catalog = ToolCatalog.read(directory: directory)
        var candidates: [Candidate] = []
        for socket in sockets() {
            guard let answer = try? LocalSocket.request(socket, ["op": "list"], timeout: 3),
                  let servers = answer["servers"] as? [[String: Any]] else { continue }
            for server in servers {
                guard let id = server["id"] as? String else { continue }
                let name = server["name"] as? String ?? ""
                candidates.append(Candidate(script: server["script"] as? String ?? name, server: name, route: .live(socket: socket, server: id),
                                            offer: ToolOffer(server)))
            }
        }
        // Läuft ein Script schon, gilt sein aktuelles Angebot, sonst die zuletzt bekannten.
        let live = Set(candidates.map(\.script))
        for s in catalog.scripts where !live.contains(s.script) {
            candidates.append(Candidate(script: s.script, server: s.name, route: .app(script: s.script), offer: s.offer))
        }
        // Feste Reihenfolge, unabhängig davon, welcher Prozess zuerst antwortet.
        candidates = candidates.enumerated().sorted { ($0.element.script, $0.offset) < ($1.element.script, $1.offset) }.map(\.element)

        return lock.withLock {
            var offer = ToolOffer()
            for tool in BuiltinTool.allCases where catalog.builtin.contains(tool.group) { offer.tools.append(tool.definition) }
            var found: [ToolOffer.Kind: [String: Exposed]] = [:]
            found[.tool] = Dictionary(uniqueKeysWithValues: offer.tools.compactMap { definition in
                (definition["name"] as? String).map { ($0, Exposed(name: $0, route: .app(script: nil), definition: definition)) }
            })
            for kind in ToolOffer.Kind.allCases {
                for c in candidates {
                    for var definition in c.offer[kind] {
                        guard let original = definition["name"] as? String else { continue }
                        var key = c.script + "\u{0}" + original
                        // Dasselbe Script läuft zweimal: Der zweite Lauf bekommt eigene Namen.
                        if let taken = names[kind]?[key], found[kind]?[taken] != nil {
                            guard case .live(_, let id) = c.route else { continue }
                            key += "\u{0}" + id
                        }
                        let name = exposedName(kind, kind == .resource ? Self.uri(script: c.script, name: original) : original, key: key)
                        definition[kind == .resource ? "uri" : "name"] = name
                        let description = definition["description"] as? String ?? ""
                        let origin = String(localized: "aus dem ScriptX-Script „\(c.server)“", bundle: .module)
                        definition["description"] = description.isEmpty ? origin : "\(description) (\(origin))"
                        found[kind, default: [:]][name] = Exposed(name: original, route: c.route, definition: definition)
                        switch kind {
                        case .tool: offer.tools.append(definition)
                        case .resource: offer.resources.append(definition)
                        case .prompt: offer.prompts.append(definition)
                        }
                    }
                }
            }
            exposed = found
            return offer
        }
    }

    /// Adresse einer Ressource. Eigenes Schema: `scriptx://` startet Scripts und soll hier nicht mitspielen.
    static func uri(script: String, name: String) -> String {
        var allowed = CharacterSet(charactersIn: "-._~")
        allowed.insert(charactersIn: "a"..."z")
        allowed.insert(charactersIn: "A"..."Z")
        allowed.insert(charactersIn: "0"..."9")
        return "script://\(script.addingPercentEncoding(withAllowedCharacters: allowed) ?? script)/\(name)"
    }

    /// Name nach außen (nur mit gehaltener Sperre). Ist der eigene Name schon vergeben – auch an ein Script,
    /// das inzwischen beendet ist –, bekommt das spätere eine Nummer.
    private func exposedName(_ kind: ToolOffer.Kind, _ original: String, key: String) -> String {
        if let known = names[kind]?[key] { return known }
        var taken = Set((names[kind] ?? [:]).values)
        if kind == .tool { taken.formUnion(BuiltinTool.allCases.map(\.rawValue)) }
        var name = original
        var n = 2
        while taken.contains(name) {
            name = "\(kind == .resource ? original : String(original.prefix(60)))_\(n)"
            n += 1
        }
        names[kind, default: [:]][key] = name
        return name
    }

    /// Hat sich eine Liste geändert, erfährt es die KI-App (notifications/…/list_changed): nach `initialize` ohne Weiteres,
    /// in der neuen Fassung über ihre Abos. Hört gerade niemand zu, bleibt die Änderung vorgemerkt.
    func checkForChanges() {
        let now = refresh()
        for kind in ToolOffer.Kind.allCases {
            let after = Self.signature(now[kind])
            lock.withLock {
                guard let known = signatures[kind], known != after else { return }
                let listening = subscriptions.values.filter { $0.kinds.contains(kind) }.map(\.id)
                guard initialized || !listening.isEmpty else { return }
                signatures[kind] = after
                let method = "notifications/\(kind.list)/list_changed"
                if initialized { send(Self.encode(["jsonrpc": "2.0", "method": method])) }
                for id in listening {
                    send(Self.encode(["jsonrpc": "2.0", "method": method, "params": ["_meta": [MCPProtocol.subscriptionKey: id]]]))
                }
            }
        }
    }

    /// Antwort des Scripts; `isError` mit Text in `content`, `unknown` = dieses Angebot oder die Angaben dazu passen nicht.
    private func call(_ kind: ToolOffer.Kind, _ name: String, _ arguments: [String: Any], _ open: OpenCall) -> [String: Any] {
        var problem: String?
        // Ein zweiter Versuch, falls das Script oder ScriptX seit der letzten Abfrage endete; dann wurde noch nichts ausgeführt.
        for attempt in 0..<2 {
            var target = attempt == 0 ? lock.withLock { exposed[kind]?[name] } : nil
            if target == nil {
                refresh()
                target = lock.withLock { exposed[kind]?[name] }
            }
            guard let target else { break }
            if let missing = Self.missingArgument(kind, target.definition, arguments) {
                return Self.unknown(String(localized: "Für „\(name)“ fehlt die Angabe „\(missing)“.", bundle: .module))
            }
            var message: [String: Any] = ["kind": kind.rawValue, "tool": target.name, "arguments": arguments, "call": open.token, "wantsProgress": open.progressToken != nil]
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
                return answer
            } catch let e as LocalSocket.ConnectFailure {
                problem = String(localized: "ScriptX ist nicht erreichbar: \(e.description)", bundle: .module)
            } catch {
                return AIToolsHost.failure(String(localized: "ScriptX ist nicht erreichbar: \(String(describing: error))", bundle: .module))
            }
        }
        return Self.unknown(problem ?? String(localized: "„\(name)“ gibt es nicht (mehr). Läuft das Script noch?", bundle: .module))
    }

    private static func unknown(_ text: String) -> [String: Any] {
        AIToolsHost.failure(text).merging(["unknown": true]) { $1 }
    }

    /// Pflichtangabe eines Prompts, die fehlt. Werkzeuge prüft die KI-App selbst gegen das Schema.
    private static func missingArgument(_ kind: ToolOffer.Kind, _ definition: [String: Any], _ arguments: [String: Any]) -> String? {
        guard kind == .prompt else { return nil }
        return (definition["arguments"] as? [[String: Any]] ?? []).first { a in
            a["required"] as? Bool == true && (a["name"] as? String).map { arguments[$0] == nil } ?? false
        }?["name"] as? String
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
