import Foundation
import JavaScriptCore
import ScriptXWidgetKit

public enum LogLevel: String, Sendable {
    case log, warn, error
    /// Netzanfrage eines Scripts (vom Host gemeldet, nicht von console.*)
    case network
}

public struct LogEntry: Sendable, Identifiable {
    public let id = UUID()
    public let level: LogLevel
    public let text: String
    public let date: Date
    /// Zeile im Script, falls bekannt (Fehler, die im Script entstanden).
    public let line: Int?

    public init(level: LogLevel, text: String, date: Date = Date(), line: Int? = nil) {
        self.level = level
        self.text = text
        self.date = date
        self.line = line
    }
}

/// Ein Eintrag der Script-Liste (aus listScripts im Kern).
public struct ScriptInfo: Decodable, Sendable, Identifiable, Hashable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let iconColor: String
    public let iconGlyph: String?
    public let colorHex: String
    public let modified: Double?
}

/// Startparameter eines Laufs (→ args und config im Script).
public struct RunOptions: Sendable {
    public var queryParameters: [String: String] = [:]
    public var widgetParameter: String?
    public var shortcutParameter: String?
    /// Gesetzt → das Script läuft „als Widget“ (config.runsInWidget, config.widgetFamily).
    public var widgetFamily: String?
    /// shortcutParameter als JSON lesen (Objekt statt Text); ungültiges JSON bleibt Text.
    public var shortcutParameterIsJSON = false
    /// args.fileURLs (Pfade)
    public var fileURLs: [String] = []
    /// Im Hintergrund, wie ein Kurzbefehl ohne „In App ausführen“: config.runsInApp = false, config.runsWithSiri = true.
    public var inBackground = false
    /// Mitteilung, aus der das Script gestartet wurde (JSON, → args.notification).
    public var notificationJSON: String?
    /// Bedienelement eines Widgets wurde benutzt (→ args.widgetAction).
    public var widgetAction: WidgetAction?
    /// Lauf für die Menüleiste (config.runsInMenuBar); `menuBarAction` = gewählter Eintrag (→ args.menuBarAction).
    public var menuBar = false
    public var menuBarAction: String?
    /// Lauf, weil eine KI-App ein Werkzeug dieses Scripts braucht (config.runsForTools).
    public var forTools = false
    /// Lauf nach Zeitplan oder Auslöser (config.runsOnSchedule, args.trigger).
    public var trigger: ScheduleTrigger?

    public init(queryParameters: [String: String] = [:], widgetParameter: String? = nil,
                shortcutParameter: String? = nil, widgetFamily: String? = nil) {
        self.queryParameters = queryParameters
        self.widgetParameter = widgetParameter
        self.shortcutParameter = shortcutParameter
        self.widgetFamily = widgetFamily
    }

    func json() -> String {
        var args: [String: Any] = ["queryParameters": queryParameters]
        if let widgetParameter { args["widgetParameter"] = widgetParameter }
        if let shortcutParameter {
            args["shortcutParameter"] = (shortcutParameterIsJSON ? Self.parse(shortcutParameter) : nil) ?? shortcutParameter
        }
        if !fileURLs.isEmpty { args["fileURLs"] = fileURLs }
        if let notificationJSON, let n = Self.parse(notificationJSON) { args["notification"] = n }
        if let widgetAction {
            var a: [String: Any] = ["id": widgetAction.id]
            if let on = widgetAction.isOn { a["isOn"] = on }
            args["widgetAction"] = a
        }
        if let menuBarAction { args["menuBarAction"] = menuBarAction }
        if let trigger { args["trigger"] = trigger.rawValue }
        var config: [String: Any] = [:]
        if inBackground { config = ["runsInApp": false, "runsWithSiri": true] }
        if menuBar { config = ["runsInApp": false, "runsInMenuBar": true] }
        if forTools { config = ["runsInApp": false, "runsForTools": true] }
        if trigger != nil { config = ["runsInApp": false, "runsOnSchedule": true] }
        if let widgetFamily { config = ["runsInApp": false, "runsInWidget": true, "widgetFamily": widgetFamily] }
        let data = (try? JSONSerialization.data(withJSONObject: ["args": args, "config": config])) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}

extension RunOptions {
    private static func parse(_ json: String) -> Any? {
        try? JSONSerialization.jsonObject(with: Data(json.utf8), options: .fragmentsAllowed)
    }
}

public struct RunResult: Sendable, Equatable {
    public let ok: Bool
    public let errorName: String?
    public let errorMessage: String?
    /// Zeile im Script, falls der Fehler dort entstand.
    public let errorLine: Int?
    /// Script.setShortcutOutput(…) als Text, sonst nil.
    public let shortcutOutput: String?
    /// Widget-Baum aus Script.setWidget(…) als JSON (docs/widget-tree.md), sonst nil.
    public let widgetJSON: String?
    /// Menüleisten-Eintrag aus ScriptX.setMenuBar (oder aus dem Widget), nur bei Läufen für die Menüleiste.
    public let menuBar: MenuBarContent?

    /// Der Lauf wurde mit stop() abgebrochen.
    public let wasCancelled: Bool

    init(json: String) {
        let obj = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
        let err = obj["error"] as? [String: Any]
        ok = (obj["ok"] as? Bool) ?? false
        wasCancelled = !ok && (obj["cancelled"] as? Bool) == true
        errorName = err?["name"] as? String
        errorMessage = err?["message"] as? String ?? (ok ? nil : "Unbekanntes Ergebnis: \(json)")
        errorLine = err?["line"] as? Int
        shortcutOutput = obj["shortcutOutput"] as? String
        if let w = obj["widget"] as? [String: Any], let data = try? JSONSerialization.data(withJSONObject: w) {
            widgetJSON = String(decoding: data, as: UTF8.self)
        } else {
            widgetJSON = nil
        }
        if let m = obj["menuBar"] as? [String: Any], let data = try? JSONSerialization.data(withJSONObject: m) {
            menuBar = try? JSONDecoder().decode(MenuBarContent.self, from: data)
        } else {
            menuBar = nil
        }
    }

    public init(failure message: String) {
        ok = false
        wasCancelled = false
        errorName = "Error"
        errorMessage = message
        errorLine = nil
        shortcutOutput = nil
        widgetJSON = nil
        menuBar = nil
    }
}

public enum EngineError: Error, LocalizedError {
    case setup(String)
    case javaScript(String)

    public var errorDescription: String? {
        switch self {
        case .setup(let m): return "ScriptX konnte nicht starten: \(m)"
        case .javaScript(let m): return m
        }
    }
}

/// Eine JavaScriptCore-Umgebung mit geladenem Kern. Wie in Scriptable bekommt jeder Script-Lauf
/// eine eigene Engine; alle Zugriffe auf den JSContext laufen über eine eigene serielle Queue.
public final class ScriptEngine: @unchecked Sendable {
    public let roots: ScriptXRoots
    private let queue = DispatchQueue(label: "scriptx.engine")
    private let host: HostDispatcher
    private var context: JSContext?
    private var api: JSValue?
    private var messageHandler: JSValue?
    private var lastException: String?

    /// - Parameter ui: Fenster und Dialoge (Standard: AppKit). nil = ohne Oberfläche, z. B. für reine Hintergrund-Läufe.
    public convenience init(roots: ScriptXRoots, ui: UIHostFactory? = MacUIHost.factory,
                            onLog: @escaping @Sendable (LogEntry) -> Void = { _ in }) throws {
        try self.init(roots: roots, secrets: KeychainSecretStore(), ui: ui, notifier: NotificationServices.standard(),
                      system: MacSystemServices(), onLog: onLog)
    }

    init(roots: ScriptXRoots, secrets: SecretStore, ui: UIHostFactory? = nil,
         notifier: NotificationService? = nil, callbacks: CallbackCenter = .shared, ai: AIHost = AIHost(),
         tools: AIToolsHost = AIToolsHost(), mcp: MCPClientHost = MCPClientHost(),
         system: SystemServices? = nil, onLog: @escaping @Sendable (LogEntry) -> Void = { _ in }) throws {
        self.roots = roots
        self.host = HostDispatcher(roots: roots, secrets: secrets, ui: ui, notifier: notifier, callbacks: callbacks, ai: ai,
                                  tools: tools, mcp: mcp, system: system, onLog: onLog)
        roots.createOwnDirectories()
        host.onEvent = { [weak self] message in
            self?.queue.async { _ = self?.messageHandler?.call(withArguments: [message]) }
        }
        var failure: String?
        queue.sync { failure = self.setUp() }
        if let failure { throw EngineError.setup(failure) }
    }

    private func setUp() -> String? {
        guard let ctx = JSContext() else { return "JSContext konnte nicht erzeugt werden" }
        ctx.name = "ScriptX"
        ctx.exceptionHandler = { [weak self] _, exception in
            self?.lastException = exception?.toString() ?? "Unbekannter Fehler"
        }

        let callSync: @convention(block) (String) -> String = { [weak self] raw in
            self?.host.handleSync(raw)
                ?? #"{"ok":false,"error":{"code":"host_error","message":"Engine beendet"}}"#
        }
        let post: @convention(block) (String) -> Void = { [weak self] raw in
            self?.host.handleAsync(raw) { [weak self] response in
                self?.queue.async { _ = self?.messageHandler?.call(withArguments: [response]) }
            }
        }
        let onMessage: @convention(block) (JSValue) -> Void = { [weak self] fn in
            self?.messageHandler = fn
        }
        guard let transport = JSValue(newObjectIn: ctx) else { return "Transport-Objekt fehlt" }
        transport.setObject(unsafeBitCast(callSync, to: AnyObject.self), forKeyedSubscript: "callSync" as NSString)
        transport.setObject(unsafeBitCast(post, to: AnyObject.self), forKeyedSubscript: "post" as NSString)
        transport.setObject(unsafeBitCast(onMessage, to: AnyObject.self), forKeyedSubscript: "onMessage" as NSString)

        // Die Quell-URL ist wichtig: Daran erkennt der Kern, ob ein Fehler im Script oder im Kern entstand.
        ctx.evaluateScript(coreBundleSource, withSourceURL: URL(string: "scriptx://core/core.bundle.js"))
        if let e = lastException { return "Kern konnte nicht geladen werden: \(e)" }
        guard let sx = ctx.objectForKeyedSubscript("ScriptX"), sx.isObject else { return "globalThis.ScriptX fehlt" }
        let booted = sx.invokeMethod("boot", withArguments: [transport])
        if let e = lastException { return "Kern-Start fehlgeschlagen: \(e)" }
        context = ctx
        api = booted
        return nil
    }

    /// host.info als Wörterbuch (zur Anzeige).
    public func hostInfo() throws -> [String: Any] {
        let json = try callJSON("infoJSON")
        return (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
    }

    /// Alle Scripts im iCloud-Ordner (bzw. dem eingestellten Ordner), mit Icon-Angaben.
    public func listScripts() throws -> [ScriptInfo] {
        let json = try callJSON("listScriptsJSON")
        return try JSONDecoder().decode([ScriptInfo].self, from: Data(json.utf8))
    }

    private func callJSON(_ method: String) throws -> String {
        try queue.sync {
            lastException = nil
            let value = api?.invokeMethod(method, withArguments: [])
            if let e = lastException { throw EngineError.javaScript(e) }
            guard let s = value?.toString() else { throw EngineError.javaScript("\(method) lieferte nichts") }
            return s
        }
    }

    /// Führt ein Script aus. `completion` kommt auf einer Hintergrund-Queue.
    /// Die Engine hält sich selbst am Leben, bis der Lauf fertig ist.
    public func run(path: String, options: RunOptions = RunOptions(),
                    completion: @escaping @Sendable (RunResult) -> Void) {
        host.ai.scriptName = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        host.tools.scriptName = host.ai.scriptName ?? ""
        host.mcp.startRun(script: host.ai.scriptName ?? "")
        queue.async {
            self.lastException = nil
            let promise = self.api?.invokeMethod("runFileJSON", withArguments: [path, options.json()])
            if let e = self.lastException {
                completion(RunResult(failure: e))
                return
            }
            let done: @convention(block) (String) -> Void = { json in
                withExtendedLifetime(self) {
                    self.host.endRun()
                    completion(RunResult(json: json))
                }
            }
            let failed: @convention(block) (JSValue) -> Void = { error in
                withExtendedLifetime(self) {
                    self.host.endRun()
                    completion(RunResult(failure: error.toString() ?? "Unbekannter Fehler"))
                }
            }
            _ = promise?.invokeMethod("then", withArguments: [
                unsafeBitCast(done, to: AnyObject.self),
                unsafeBitCast(failed, to: AnyObject.self),
            ])
        }
    }

    /// Bricht den laufenden Script-Lauf ab: Timer stoppen, jeder weitere Host-Aufruf des Scripts schlägt fehl,
    /// der Lauf endet sofort mit „Script wurde abgebrochen.“. (Reiner JS-Code ohne Host-Aufrufe läuft weiter,
    /// bis er von selbst endet – JSContext kann ihn nicht unterbrechen.)
    public func stop() {
        queue.async {
            _ = self.api?.invokeMethod("stopJSON", withArguments: [])
            self.host.endRun()
        }
    }

    /// Nur für Tests: asynchroner Host-Aufruf über die Bridge; liefert "ok" oder "<Fehlername>:<code>".
    func callHostAsyncForTesting(_ name: String, _ params: [String: Any], timeout: TimeInterval = 10) -> String {
        let box = StringBox()
        let done = DispatchSemaphore(value: 0)
        let paramsJSON = String(decoding: (try? JSONSerialization.data(withJSONObject: params)) ?? Data("{}".utf8), as: UTF8.self)
        queue.async {
            let finish: @convention(block) (String) -> Void = { s in box.value = s; done.signal() }
            guard let ctx = self.context else { finish("keine Engine"); return }
            ctx.setObject(unsafeBitCast(finish, to: AnyObject.self), forKeyedSubscript: "__scriptxTestFinish" as NSString)
            ctx.setObject(self.api, forKeyedSubscript: "__scriptxTestApi" as NSString)
            ctx.evaluateScript("""
            __scriptxTestApi.bridge.call(\(Self.jsString(name)), \(paramsJSON))
              .then(() => __scriptxTestFinish('ok'), (e) => __scriptxTestFinish(e.name + ':' + e.code))
            """)
        }
        return done.wait(timeout: .now() + timeout) == .timedOut ? "Zeitüberschreitung" : (box.value ?? "")
    }

    private static func jsString(_ s: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8)
        return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
    }

    /// Bequeme Variante für Tests und CLI: wartet auf das Ende des Laufs.
    public func runAndWait(path: String, options: RunOptions = RunOptions(), timeout: TimeInterval = 120) -> RunResult {
        let box = ResultBox()
        let done = DispatchSemaphore(value: 0)
        run(path: path, options: options) { result in
            box.value = result
            done.signal()
        }
        let deadline: DispatchTime = timeout.isFinite ? .now() + timeout : .distantFuture
        if done.wait(timeout: deadline) == .timedOut {
            return RunResult(failure: "Zeitüberschreitung nach \(Int(timeout)) s")
        }
        return box.value ?? RunResult(failure: "Kein Ergebnis")
    }
}

private final class ResultBox: @unchecked Sendable {
    var value: RunResult?
}

private final class StringBox: @unchecked Sendable {
    var value: String?
}
