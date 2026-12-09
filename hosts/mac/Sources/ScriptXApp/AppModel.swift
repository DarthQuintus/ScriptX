import AppKit
import Foundation
import ScriptXKit
import SwiftUI

/// Zustand der App: Script-Liste, Auswahl, Konsole je Script, laufende Scripts.
@MainActor
final class AppModel: ObservableObject {
    @Published var scripts: [ScriptInfo] = []
    @Published var selection: ScriptInfo.ID?
    @Published var logs: [String: [LogEntry]] = [:]
    @Published var running: Set<String> = []
    @Published var lastResult: [String: RunResult] = [:]
    @Published var loadError: String?
    @Published var isLoading = false

    let roots = ScriptXRoots.standard()
    /// Engines laufender Scripts – bleiben bis zum Ende des Laufs erhalten.
    private var engines: [String: ScriptEngine] = [:]

    var selectedScript: ScriptInfo? {
        scripts.first { $0.id == selection }
    }

    func reload() {
        guard !isLoading else { return }
        isLoading = true
        let roots = roots
        Task.detached {
            let result: Result<[ScriptInfo], Error> = Result { try ScriptEngine(roots: roots).listScripts() }
            await MainActor.run {
                self.isLoading = false
                switch result {
                case .success(let list):
                    self.scripts = list
                    self.loadError = nil
                    if self.selection == nil || !list.contains(where: { $0.id == self.selection }) {
                        self.selection = list.first?.id
                    }
                case .failure(let error):
                    self.scripts = []
                    self.loadError = error.localizedDescription
                }
            }
        }
    }

    func run(_ script: ScriptInfo, options: RunOptions = RunOptions()) {
        let path = script.path
        guard !running.contains(path) else { return }
        running.insert(path)
        lastResult[path] = nil
        append(path, LogEntry(level: .log, text: "▶︎ \(script.name) gestartet"))
        do {
            let engine = try ScriptEngine(roots: roots) { [weak self] entry in
                Task { @MainActor in self?.append(path, entry) }
            }
            engines[path] = engine
            engine.run(path: path, options: options) { [weak self] result in
                Task { @MainActor in self?.finish(path, result) }
            }
        } catch {
            finish(path, RunResult(failure: error.localizedDescription))
        }
    }

    /// Bricht einen laufenden Script-Lauf ab.
    func stop(_ script: ScriptInfo) {
        engines[script.path]?.stop()
    }

    func clearLog(for script: ScriptInfo) {
        logs[script.path] = []
        lastResult[script.path] = nil
    }

    func revealInFinder(_ script: ScriptInfo) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: script.path)])
    }

    func openInEditor(_ script: ScriptInfo) {
        NSWorkspace.shared.open(URL(fileURLWithPath: script.path))
    }

    func openScriptsFolder() {
        NSWorkspace.shared.open(URL(fileURLWithPath: roots.icloud))
    }

    private func finish(_ path: String, _ result: RunResult) {
        running.remove(path)
        engines[path] = nil
        lastResult[path] = result
    }

    private func append(_ path: String, _ entry: LogEntry) {
        logs[path, default: []].append(entry)
    }
}
