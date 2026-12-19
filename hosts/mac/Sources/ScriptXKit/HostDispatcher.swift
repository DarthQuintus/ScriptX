import Foundation
import ScriptXWidgetKit
#if canImport(AppKit)
import AppKit
#endif

/// Fehler im Format der Host-Schnittstelle ({code, message}); siehe docs/host-api.md.
struct WireError: Error {
    let code: String
    let message: String
    var feature: String?
    var platform: String?

    /// Meldung für Script-Autoren: Text-Literal, übersetzt über den String Catalog von ScriptXKit (Deutsch/Englisch).
    init(_ code: String, _ message: String.LocalizationValue, feature: String? = nil, platform: String? = nil) {
        self.init(code, raw: String(localized: message, bundle: .module), feature: feature, platform: platform)
    }

    /// Meldung, die schon fertig ist (z. B. `localizedDescription` des Systems).
    init(_ code: String, raw message: String, feature: String? = nil, platform: String? = nil) {
        self.code = code
        self.message = message
        self.feature = feature
        self.platform = platform
    }
}

/// Setzt die Host-Aufrufe für macOS um. Alles kommt und geht als JSON-String.
final class HostDispatcher: @unchecked Sendable {
    static let apiVersion = 1
    static let platform = "mac"
    static let hostVersion = "0.1.0"

    /// Fähigkeiten, die dieser Host kann. Wächst mit jeder Phase.
    var capabilities: [String] {
        var caps = ["fs", "net", "secret", "clipboard", "images", "widgets", "ai", "tools", "mcp"]
        if ui != nil { caps += ["ui", "web"] }
        if notifier != nil { caps.append("notify") }
        if callbacks.isActive { caps.append("callback") }
        if ImageHost.canSavePhotos { caps.append("photos") }
        if let system { caps += system.capabilities }
        return caps
    }

    let roots: ScriptXRoots
    let fs = FileSystemHost()
    let net = NetworkHost()
    let secrets: SecretStore
    let device: [String: Any]
    let onLog: @Sendable (LogEntry) -> Void
    /// Fenster und Dialoge; nil = ohne Oberfläche (Fähigkeiten ui/web fehlen dann).
    private(set) var ui: UIHost?
    /// Mitteilungen; nil = Fähigkeit notify fehlt.
    let notifier: NotificationService?
    let callbacks: CallbackCenter
    /// Kalender, Kontakte, Standort, Sprache, Fotos; nil = Fähigkeiten fehlen.
    let system: SystemServices?
    /// KI über das Abo des Nutzers.
    let ai: AIHost
    /// Werkzeuge des Scripts für KI-Apps (MCP).
    let tools: AIToolsHost
    /// Fremde MCP-Server, die das Script nutzt.
    let mcp: MCPClientHost
    /// Ereignisse an den Kern; setzt die Engine.
    var onEvent: @Sendable (String) -> Void = { _ in }

    init(roots: ScriptXRoots, secrets: SecretStore = KeychainSecretStore(), ui: UIHostFactory? = nil,
         notifier: NotificationService? = nil, callbacks: CallbackCenter = .shared, ai: AIHost = AIHost(), tools: AIToolsHost = AIToolsHost(),
         mcp: MCPClientHost = MCPClientHost(),
         system: SystemServices? = nil, onLog: @escaping @Sendable (LogEntry) -> Void) {
        self.roots = roots
        self.secrets = secrets
        self.notifier = notifier
        self.callbacks = callbacks
        self.ai = ai
        self.tools = tools
        tools.onLog = onLog
        self.mcp = mcp
        mcp.onLog = onLog
        self.system = system
        self.device = DeviceInfo.current()
        self.onLog = onLog
        if let ui {
            self.ui = ui { [weak self] event, data in self?.emit(event, data) }
        }
    }

    /// Ereignis an den Kern senden (beliebiger Thread).
    func emit(_ event: String, _ data: [String: Any]) {
        onEvent(Self.encode(["event": event, "data": data]))
    }

    /// Ende eines Laufs: Fenster schließen, laufende KI-Anfragen und gestartete MCP-Server beenden.
    func endRun() {
        ui?.closeAll()
        ai.cancelAll()
        tools.closeAll()
        mcp.endRun()
        system?.endRun()
    }

    // MARK: Transport

    func handleSync(_ raw: String) -> String {
        do {
            let (name, params, _) = try Self.parse(raw)
            return Self.encode(["ok": true, "result": try sync(name, params) ?? NSNull()])
        } catch {
            return Self.encode(Self.errorPayload(error))
        }
    }

    func handleAsync(_ raw: String, reply: @escaping @Sendable (String) -> Void) {
        guard let (name, params, id) = try? Self.parse(raw), let id else { return }
        let idValue = id as? NSNumber ?? 0
        let finish: @Sendable (Result<Any?, Error>) -> Void = { result in
            var payload: [String: Any]
            switch result {
            case .success(let value): payload = ["ok": true, "result": value ?? NSNull()]
            case .failure(let error): payload = Self.errorPayload(error)
            }
            payload["id"] = idValue
            reply(Self.encode(payload))
        }
        let p = UncheckedBox(value: params)
        DispatchQueue.global(qos: .userInitiated).async {
            self.async(name, p.value, finish)
        }
    }

    // MARK: Aufrufe

    private func sync(_ name: String, _ p: [String: Any]) throws -> Any? {
        switch name {
        case "host.info":
            return [
                "apiVersion": Self.apiVersion,
                "platform": Self.platform,
                "hostVersion": Self.hostVersion,
                "capabilities": capabilities,
                "locale": Locale.current.identifier.replacingOccurrences(of: "_", with: "-"),
                "languages": Locale.preferredLanguages,
                "darkMode": Self.isDarkMode,
                "firstWeekday": Calendar.current.firstWeekday,
                "device": device,
            ]
        case "log.write":
            var level = LogLevel(rawValue: (p["level"] as? String) ?? "log") ?? .log
            if level == .network { level = .log } // nur der Host meldet Netzanfragen
            onLog(LogEntry(level: level, text: (p["text"] as? String) ?? "", line: (p["line"] as? NSNumber)?.intValue))
            return nil
        case "fs.roots":
            return roots.dictionary
        case "fs.read":
            return try fs.read(path: try str(p, "path"), encoding: (p["encoding"] as? String) ?? "utf8")
        case "fs.write":
            try fs.write(path: try str(p, "path"), data: try str(p, "data"), encoding: (p["encoding"] as? String) ?? "utf8")
            return nil
        case "fs.list":
            return try fs.list(path: try str(p, "path"))
        case "fs.stat":
            return try fs.stat(path: try str(p, "path"))
        case "fs.mkdir":
            try fs.mkdir(path: try str(p, "path"), recursive: (p["recursive"] as? Bool) ?? false)
            return nil
        case "fs.remove":
            try fs.remove(path: try str(p, "path"))
            return nil
        case "fs.move":
            try fs.move(from: try str(p, "from"), to: try str(p, "to"))
            return nil
        case "fs.copy":
            try fs.copy(from: try str(p, "from"), to: try str(p, "to"))
            return nil
        case "fs.bookmarks":
            return ["bookmarks": ScriptXSettings.bookmarks.sorted { $0.key < $1.key }.map { ["name": $0.key, "path": $0.value] }]
        case "fs.tags":
            return ["tags": try fs.tags(path: try str(p, "path"), set: p.texts("set"))]
        case "fs.xattr":
            return try fs.xattr(path: try str(p, "path"), action: p.text("action") ?? "list", name: p.text("name"), value: p.text("value"))
        case "secret.get":
            let key = try str(p, "key")
            if let value = try secrets.get(key) { return ["value": value] }
            // Fehlt der Schlüssel (z. B. nur auf dem iPad gespeichert), fragt die App einmal danach.
            if let value = SecretPrompt.request(script: ai.scriptName ?? "", key: key) {
                try secrets.set(key, value)
                return ["value": value]
            }
            throw WireError("not_found", "Kein Eintrag im Schlüsselbund: \(key)")
        case "secret.set":
            try secrets.set(try str(p, "key"), try str(p, "value"))
            return nil
        case "secret.remove":
            try secrets.remove(try str(p, "key"))
            return nil
        case "secret.contains":
            return ["exists": try secrets.get(try str(p, "key")) != nil]
        case "sys.clipboardRead":
            return ImageHost.clipboardRead(p)
        case "sys.clipboardWrite":
            try ImageHost.clipboardWrite(p)
            return nil
        case "tools.open":
            try tools.open(p) { [weak self] event, data in self?.emit(event, data) }
            return nil
        case "tools.update":
            try tools.update(p)
            return nil
        case "tools.close":
            tools.close(try str(p, "id"))
            return nil
        case "tools.progress":
            tools.progress(p)
            return nil
        case "tools.result":
            tools.result(p)
            return nil
        case "mcp.close":
            mcp.close(try str(p, "server"))
            return nil
        case "ai.cancel":
            ai.cancel(try str(p, "id"))
            return nil
        case "ai.toolResult":
            ai.toolResult(call: try str(p, "call"), text: p["text"] as? String ?? "", isError: p["isError"] as? Bool ?? false)
            return nil
        case "img.info":
            return try ImageHost.info(base64: try str(p, "data"))
        case "img.draw":
            return try DrawHost.draw(p, dark: Self.isDarkMode)
        case "img.symbol":
            return try DrawHost.symbol(p)
        case "img.encode":
            return try ImageHost.encode(base64: try str(p, "data"), format: (p["format"] as? String) ?? "png",
                                        quality: (p["quality"] as? NSNumber)?.doubleValue ?? 0.9)
        default:
            if Self.isUICall(name) {
                guard let ui else { throw unsupported(name) }
                return try ui.callSync(name, p)
            }
            if MacSystemServices.isCall(name), let system { return try system.callSync(name, p) }
            throw unsupported(name)
        }
    }

    /// Zeile für die Konsole: „GET https://… → 200 · 1,2 kB · 340 ms“.
    static func describeRequest(_ label: String, _ result: Result<Any?, Error>, since started: Date) -> String {
        let ms = Int((Date().timeIntervalSince(started) * 1000).rounded())
        switch result {
        case .success(let value):
            let r = value as? [String: Any] ?? [:]
            let bytes = ((r["body"] as? String)?.count ?? 0) / 4 * 3
            let size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
            return "\(label) → \(r["status"] as? Int ?? 0) · \(size) · \(ms) ms"
        case .failure(let error):
            return "\(label) → \((error as? WireError)?.message ?? error.localizedDescription) · \(ms) ms"
        }
    }

    /// Asynchrone Aufrufe; `done` genau einmal aufrufen (beliebiger Thread).
    private func async(_ name: String, _ p: [String: Any], _ done: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        switch name {
        case "sys.sleep":
            let ms = max(0, (p["ms"] as? NSNumber)?.doubleValue ?? 0)
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + ms / 1000) { done(.success(nil)) }
        case "net.request":
            let started = Date()
            let label = ((p["method"] as? String) ?? "GET") + " " + ((p["url"] as? String) ?? "")
            let log = onLog
            net.request(p) { result in
                log(LogEntry(level: .network, text: Self.describeRequest(label, result, since: started)))
                done(result)
            }
        case "tools.wait":
            guard let id = p["id"] as? String else { done(.failure(WireError("invalid_params", "id fehlt"))); return }
            tools.wait(id, done: done)
        case "mcp.servers", "mcp.listTools", "mcp.callTool", "mcp.listResources", "mcp.listResourceTemplates", "mcp.readResource", "mcp.listPrompts", "mcp.getPrompt":
            mcp.call(name, p, emit: { [weak self] event, data in self?.emit(event, data) }, done: done)
        case "ai.providers", "ai.ask":
            ai.call(name, p, emit: { [weak self] event, data in self?.emit(event, data) }, done: done)
        case "sys.photoSave":
            guard ImageHost.canSavePhotos, let data = p["data"] as? String else { done(.failure(unsupported(name))); return }
            ImageHost.savePhoto(base64: data, done: done)
        case "sys.notify", "sys.notifications", "sys.notifyRemove":
            guard let notifier else { done(.failure(unsupported(name))); return }
            notifier.call(name, p, done: done)
        case "sys.callbackURL":
            guard callbacks.isActive, let url = p["url"] as? String else { done(.failure(unsupported(name))); return }
            callbacks.open(url, done: done)
        case _ where Self.isUICall(name):
            guard let ui else { done(.failure(unsupported(name))); return }
            ui.call(name, p, done: done)
        case "sys.dictate" where ui == nil:
            done(.failure(unsupported(name)))
        case _ where MacSystemServices.isCall(name):
            guard let system else { done(.failure(unsupported(name))); return }
            system.call(name, p, done: done)
        default:
            done(Result { try self.asyncBlocking(name, p) })
        }
    }

    /// Asynchrone Aufrufe, die im Hintergrund blockierend arbeiten dürfen.
    private func asyncBlocking(_ name: String, _ p: [String: Any]) throws -> Any? {
        switch name {
        case "fs.download":
            try fs.download(path: try str(p, "path"))
            return nil
        case "sys.openURL":
            let raw = try str(p, "url")
            guard let url = ScriptXLink.url(for: raw) else { throw WireError("invalid_params", "Ungültige URL: \(raw)") }
            #if canImport(AppKit)
            return ["opened": NSWorkspace.shared.open(url)]
            #else
            throw unsupported(name)
            #endif
        default:
            throw unsupported(name)
        }
    }

    /// Aufrufe, die der UIHost beantwortet (Fähigkeit ui/web).
    static func isUICall(_ name: String) -> Bool {
        name.hasPrefix("ui.") || name.hasPrefix("web.") || name == "widget.present"
    }

    static var isDarkMode: Bool {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }

    // MARK: JSON

    private func unsupported(_ name: String) -> WireError {
        WireError("unsupported", "\(name) nicht unterstützt", feature: name, platform: Self.platform)
    }

    private func str(_ p: [String: Any], _ key: String) throws -> String {
        guard let v = p[key] as? String else { throw WireError("invalid_params", "Parameter fehlt: \(key)") }
        return v
    }

    static func parse(_ raw: String) throws -> (String, [String: Any], Any?) {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              let name = obj["name"] as? String
        else { throw WireError("invalid_params", "Ungültige Anfrage") }
        return (name, obj["params"] as? [String: Any] ?? [:], obj["id"])
    }

    static func errorPayload(_ error: Error) -> [String: Any] {
        var e: [String: Any]
        if let w = error as? WireError {
            e = ["code": w.code, "message": w.message]
            if let f = w.feature { e["feature"] = f }
            if let p = w.platform { e["platform"] = p }
        } else {
            e = ["code": "host_error", "message": error.localizedDescription]
        }
        return ["ok": false, "error": e]
    }

    static func encode(_ obj: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else {
            return #"{"ok":false,"error":{"code":"host_error","message":"Antwort nicht als JSON darstellbar"}}"#
        }
        return String(decoding: data, as: UTF8.self)
    }
}
