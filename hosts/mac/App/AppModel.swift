import AppKit
import Foundation
import ScriptXKit
import ScriptXWidgetKit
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
    /// Rückrufe nach dem Ende eines Laufs (z. B. Widget-Vorschau).
    private var afterRun: [String: (RunResult) -> Void] = [:]
    private var previewWindows: [NSWindow] = []
    /// Widgets auf dem Schreibtisch.
    let widgets: WidgetScheduler

    init() {
        let roots = roots
        let sink = LogSink()
        widgets = WidgetScheduler(roots: roots) { request, entry in
            sink.send(roots.icloud + "/" + request.script + ".js",
                      LogEntry(level: entry.level, text: "[Widget \(request.family)] \(entry.text)", date: entry.date))
        }
        sink.target = self
    }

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
                    self.widgets.publishScripts(list)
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

    func run(_ script: ScriptInfo, options: RunOptions = RunOptions(), then: ((RunResult) -> Void)? = nil) {
        let path = script.path
        guard !running.contains(path) else { return }
        afterRun[path] = then
        running.insert(path)
        lastResult[path] = nil
        append(path, LogEntry(level: .log, text: "▶︎ \(script.name) gestartet"))
        do {
            let engine = try ScriptEngine(roots: roots, onLog: { [weak self] entry in
                Task { @MainActor in self?.append(path, entry) }
            })
            engines[path] = engine
            engine.run(path: path, options: options) { [weak self] result in
                Task { @MainActor in self?.finish(path, result) }
            }
        } catch {
            finish(path, RunResult(failure: error.localizedDescription))
        }
    }

    /// Lässt das Script wie im Widget laufen (config.runsInWidget) und zeigt das gesetzte Widget in einem Fenster.
    func previewWidget(_ script: ScriptInfo, family: WidgetFamilyName) {
        run(script, options: RunOptions(widgetFamily: family.rawValue)) { [weak self] result in
            guard let self else { return }
            guard let json = result.widgetJSON, let tree = try? WidgetTree.decode(Data(json.utf8)) else {
                if result.ok {
                    self.append(script.path, LogEntry(level: .warn, text: "Kein Widget gesetzt – im Widget-Modus muss das Script Script.setWidget(…) aufrufen."))
                }
                return
            }
            self.showPreview(tree, family: family, title: script.name)
        }
    }

    private func showPreview(_ tree: WidgetTree, family: WidgetFamilyName, title: String) {
        let view = NSHostingView(rootView: WidgetPreviewView(tree: tree, family: family).padding(40)
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(nsColor: .underPageBackgroundColor)))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: family.size.width + 80, height: family.size.height + 80),
                              styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "\(title) – Widget \(family.title)"
        window.contentView = view
        window.isReleasedWhenClosed = false
        window.center()
        previewWindows.removeAll { !$0.isVisible }
        previewWindows.append(window)
        window.makeKeyAndOrderFront(nil)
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
        afterRun.removeValue(forKey: path)?(result)
    }

    fileprivate func appendLog(_ path: String, _ entry: LogEntry) { append(path, entry) }

    private func append(_ path: String, _ entry: LogEntry) {
        logs[path, default: []].append(entry)
    }
}

/// Leitet Meldungen aus Widget-Läufen (Hintergrund-Threads) in die Konsole des Scripts.
private final class LogSink: @unchecked Sendable {
    weak var target: AppModel?

    func send(_ path: String, _ entry: LogEntry) {
        Task { @MainActor [weak target] in target?.appendLog(path, entry) }
    }
}
