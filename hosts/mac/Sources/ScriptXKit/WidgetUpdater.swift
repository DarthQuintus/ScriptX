import Foundation
import ScriptXWidgetKit
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Ein Widget auf dem Schreibtisch: welches Script, mit welchem Parameter, in welcher Größe.
public struct WidgetRequest: Hashable, Sendable {
    public var script: String
    public var parameter: String?
    public var family: String

    public init(script: String, parameter: String?, family: String) {
        self.script = script
        self.parameter = parameter?.isEmpty == true ? nil : parameter
        self.family = family
    }
}

/// Lässt Scripts als Widget laufen (config.runsInWidget) und legt das Ergebnis für die Widget-Erweiterung ab.
/// Die Erweiterung selbst führt keine Scripts aus: Sie darf in ihrer Sandbox weder den iCloud-Ordner lesen
/// noch lange rechnen. Darum läuft das Script in ScriptX, die Erweiterung zeigt nur den letzten Stand.
public final class WidgetUpdater: @unchecked Sendable {
    public let roots: ScriptXRoots
    public let store: WidgetStore
    /// Höchstdauer eines Widget-Laufs.
    public var timeout: TimeInterval = 60
    /// Standard-Abstand bis zum nächsten Lauf, wenn das Script keinen refreshAfterDate setzt.
    public static let defaultInterval: TimeInterval = 15 * 60
    /// Kürzester Abstand (wie WidgetKit: öfter lohnt sich nicht).
    public static let minimumInterval: TimeInterval = 5 * 60

    private let onLog: @Sendable (WidgetRequest, LogEntry) -> Void

    public init(roots: ScriptXRoots, store: WidgetStore = WidgetStore(),
                onLog: @escaping @Sendable (WidgetRequest, LogEntry) -> Void = { _, _ in }) {
        self.roots = roots
        self.store = store
        self.onLog = onLog
    }

    public func scriptPath(_ name: String) -> String {
        roots.icloud + "/" + (name.hasSuffix(".js") ? name : name + ".js")
    }

    /// Führt das Script aus (blockierend, nicht auf dem Haupt-Thread aufrufen) und speichert den Stand.
    @discardableResult
    public func update(_ request: WidgetRequest, action: WidgetAction? = nil, now: Date = Date()) -> WidgetStore.Snapshot {
        var tree: String?
        var error: String?
        var refresh: Date?
        let path = scriptPath(request.script)
        if !FileManager.default.fileExists(atPath: path) {
            error = "Script „\(request.script)“ nicht gefunden"
        } else {
            do {
                let engine = try ScriptEngine(roots: roots, ui: nil) { [onLog] entry in onLog(request, entry) }
                var options = RunOptions(widgetParameter: request.parameter, widgetFamily: request.family)
                options.widgetAction = action
                let result = engine.runAndWait(path: path, options: options, timeout: timeout)
                if let json = result.widgetJSON {
                    tree = json
                    if let t = try? WidgetTree.decode(Data(json.utf8)), let ms = t.refreshAfter {
                        refresh = Date(timeIntervalSince1970: ms / 1000)
                    }
                } else if !result.ok {
                    error = [result.errorName, result.errorMessage].compactMap { $0 }.joined(separator: ": ")
                        + (result.errorLine.map { " (Zeile \($0))" } ?? "")
                } else {
                    error = "Das Script hat kein Widget gesetzt (Script.setWidget)."
                }
                if result.ok == false && tree != nil {
                    // Widget gesetzt, danach Fehler: Widget zeigen, Fehler nur in der Konsole
                    onLog(request, LogEntry(level: .warn, text: "Widget gesetzt, Lauf endete aber mit Fehler: \(result.errorMessage ?? "")"))
                }
            } catch {
                tree = nil
                refresh = nil
                let message = error.localizedDescription
                onLog(request, LogEntry(level: .error, text: message))
                return save(request, tree: nil, error: message, next: now.addingTimeInterval(Self.defaultInterval), now: now)
            }
        }
        let next = max(refresh ?? now.addingTimeInterval(Self.defaultInterval), now.addingTimeInterval(Self.minimumInterval))
        return save(request, tree: tree, error: error, next: next, now: now)
    }

    private func save(_ r: WidgetRequest, tree: String?, error: String?, next: Date, now: Date) -> WidgetStore.Snapshot {
        let snap = WidgetStore.Snapshot(script: r.script, parameter: r.parameter, family: r.family, updated: now,
                                        tree: tree, error: error, nextUpdate: next)
        do { try store.save(snap) } catch { onLog(r, LogEntry(level: .error, text: "Widget-Stand nicht gespeichert: \(error.localizedDescription)")) }
        return snap
    }

    /// Script-Liste für die Auswahl im Widget ablegen.
    public func publishScripts(_ scripts: [ScriptInfo]) {
        try? store.writeScripts(scripts.map { WidgetStore.ScriptEntry(name: $0.name, colorHex: $0.colorHex, glyph: $0.iconGlyph) })
    }

    /// Widgets auf dem Schreibtisch neu zeichnen lassen.
    public static func reloadWidgets() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetStore.kind)
        #endif
    }
}
