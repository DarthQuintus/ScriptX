import Foundation
import ScriptXKit

/// Scripts, deren Werkzeuge (`AITools`) KI-Apps auch dann sehen, wenn das Script gerade nicht läuft (Fenster „Automatisch
/// ausführen“). ScriptX merkt sich die Werkzeuge vom letzten Lauf, startet das Script beim Aufruf im Hintergrund
/// (config.runsForTools) und schließt die Werkzeuge wieder, wenn eine Weile keiner mehr kommt.
@MainActor
final class ToolScripts: ObservableObject {
    private static let key = "toolScripts"
    /// So lange bleibt ein für einen Aufruf gestartetes Script nach dem letzten Aufruf bereit.
    private static let idleTime: TimeInterval = 120
    private static let startTimeout: TimeInterval = 30

    /// Script → zuletzt angebotene Werkzeuge (leer = noch nicht bekannt)
    @Published private var scripts: [String: ToolCatalog.Script]
    @Published private(set) var errors: [String: String] = [:]
    /// Von hier gestartete Scripts → laufende Aufrufe
    private var started: [String: Int] = [:]
    private var closing: [String: Task<Void, Never>] = [:]

    init() {
        let data = UserDefaults.standard.data(forKey: Self.key) ?? Data("[]".utf8)
        let list = (try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
        scripts = Dictionary(list.compactMap(ToolCatalog.Script.init).map { ($0.script, $0) }, uniquingKeysWith: { a, _ in a })
    }

    func contains(_ name: String) -> Bool { scripts[name] != nil }

    func toolNames(_ name: String) -> [String] { (scripts[name]?.tools ?? []).compactMap { $0["name"] as? String } }

    var catalog: [ToolCatalog.Script] { scripts.values.filter { !$0.tools.isEmpty }.sorted { $0.script < $1.script } }

    func set(_ name: String, enabled: Bool) {
        guard enabled != contains(name) else { return }
        scripts[name] = enabled ? ToolCatalog.Script(script: name, name: name, tools: []) : nil
        errors[name] = nil
        save()
        if enabled { learn(name) }
    }

    func forget(_ name: String) { set(name, enabled: false) }

    /// Ein Script dieser App hat Werkzeuge bereitgestellt oder geändert: merken.
    func opened(_ entry: ToolCatalog.Script) {
        guard let known = scripts[entry.script], !entry.tools.isEmpty else { return }
        errors[entry.script] = nil
        guard !NSDictionary(dictionary: known.dictionary).isEqual(to: entry.dictionary) else { return }
        scripts[entry.script] = entry
        save()
    }

    private func save() {
        let list = scripts.values.sorted { $0.script < $1.script }.map(\.dictionary)
        if let data = try? JSONSerialization.data(withJSONObject: list) { UserDefaults.standard.set(data, forKey: Self.key) }
        AppTools.shared.publish()
    }

    /// Lässt das Script einmal laufen, um seine Werkzeuge kennenzulernen.
    func learn(_ name: String) {
        errors[name] = nil
        Task {
            begin(name)
            defer { end(name) }
            if await !open(name, until: { ToolRegistry.shared.isOpen(script: name) }) , contains(name), errors[name] == nil {
                errors[name] = String(localized: "Das Script hat keine Werkzeuge bereitgestellt (AITools mit open()).")
            }
        }
    }

    /// Aufruf eines Werkzeugs: an das laufende Script weiterreichen, vorher bei Bedarf starten.
    func handle(_ call: ToolCall, script: String) async {
        guard contains(script) else {
            call.fail(String(localized: "„\(script)“ stellt keine Werkzeuge mehr auf Abruf bereit."))
            return
        }
        begin(script)
        defer { end(script) }
        guard await open(script, until: { call.isCancelled || ToolRegistry.shared.forward(call, toScript: script) }) else {
            call.fail(errors[script] ?? String(localized: "„\(script)“ hat das Werkzeug „\(call.tool)“ nicht bereitgestellt."))
            return
        }
        while !call.isFinished { try? await Task.sleep(for: .milliseconds(200)) }
    }

    /// Startet das Script, falls es nicht läuft, und wartet, bis `ready` zutrifft.
    private func open(_ name: String, until ready: () -> Bool) async -> Bool {
        let model = AppModel.shared
        let end = Date().addingTimeInterval(Self.startTimeout)
        var launched = false
        var ended = false
        while Date() < end {
            if ready() { return true }
            if ended { return false }
            let path = model.roots.icloud + "/" + name + ".js"
            if !launched, !model.running.contains(path) {
                launched = true
                Task {
                    var options = RunOptions()
                    options.forTools = true
                    let result = await model.runAutomatically(named: name, options: options)
                    ended = true
                    if !result.ok, !result.wasCancelled {
                        errors[name] = [result.errorName, result.errorMessage].compactMap { $0 }.joined(separator: ": ")
                    }
                    ownRuns.remove(name)
                }
                ownRuns.insert(name)
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    /// Scripts, deren laufender Lauf von hier stammt. Was der Nutzer selbst gestartet hat, schließt ScriptX nie.
    private var ownRuns: Set<String> = []

    private func begin(_ name: String) {
        started[name, default: 0] += 1
        closing.removeValue(forKey: name)?.cancel()
    }

    private func end(_ name: String) {
        started[name, default: 1] -= 1
        guard started[name] == 0 else { return }
        started[name] = nil
        closing[name] = Task {
            try? await Task.sleep(for: .seconds(Self.idleTime))
            guard !Task.isCancelled else { return }
            closing[name] = nil
            if ownRuns.contains(name) { ToolRegistry.shared.close(script: name) }
        }
    }
}
