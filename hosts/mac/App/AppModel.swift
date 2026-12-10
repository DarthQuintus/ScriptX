import AppKit
import Foundation
import ScriptXKit
import ScriptXWidgetKit
import SwiftUI

/// Zustand der App: Script-Liste, Auswahl, Konsole je Script, laufende Scripts.
@MainActor
final class AppModel: ObservableObject {
    /// Gemeinsam für Fenster, Menüleiste, Kurzbefehle, Tastenkürzel und scriptx://.
    static let shared = AppModel()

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
    private var watcher: FolderWatcher?
    /// Änderung während des Ladens → danach noch einmal laden.
    private var reloadAgain = false
    private var previewWindows: [NSWindow] = []
    /// Widgets auf dem Schreibtisch.
    let widgets: WidgetScheduler

    private var started = false
    /// Ein Script wurde von außen angefordert (Adresse, Kurzbefehl, Mitteilung) – beim Start dann kein Fenster zeigen.
    private(set) var startedByRequest = false

    private init() {
        let roots = roots
        let sink = LogSink()
        widgets = WidgetScheduler(roots: roots) { request, entry in
            sink.send(roots.icloud + "/" + request.script + ".js",
                      LogEntry(level: entry.level, text: "[Widget \(request.family)] \(entry.text)", date: entry.date))
        }
        sink.target = self
    }

    /// Einmal beim App-Start – auch ohne Fenster (Anmeldung, Kurzbefehl).
    func start() {
        guard !started else { return }
        started = true
        reload()
        widgets.start()
        watcher = FolderWatcher(path: roots.icloud) { [weak self] in
            MainActor.assumeIsolated {
                self?.reload()
                ScriptEditor.shared.filesChanged()
            }
        }
        HotKeyCenter.shared.start()
    }

    func showMainWindow() {
        MainWindow.shared.show()
    }

    /// scriptx://-Adresse (Widget angetippt, Link, Rücksprung einer anderen App).
    func handle(_ url: URL) {
        startedByRequest = true
        switch ScriptXLink(url) {
        case .run(let name, let parameters):
            select(name)
            Task { _ = await runScript(named: name, options: RunOptions(queryParameters: parameters)) }
        case .open(let name):
            select(name)
            showMainWindow()
        case .callback(let id, let status, let parameters):
            CallbackCenter.shared.handle(id: id, status: status, parameters: parameters)
        case nil:
            NSLog("ScriptX: unbekannte Adresse %@", url.absoluteString)
        }
    }

    /// Mitteilung angetippt.
    func handle(_ tap: NotificationTap) {
        startedByRequest = true
        if let s = tap.openURL, let url = ScriptXLink.url(for: s) {
            if ScriptXLink(url) != nil { handle(url) } else { NSWorkspace.shared.open(url) }
        } else if let name = tap.scriptName {
            var options = RunOptions()
            options.notificationJSON = tap.notificationJSON
            select(name)
            Task { _ = await runScript(named: name, options: options) }
        }
    }

    private func select(_ name: String) {
        if let path = roots.scriptPath(named: name) { selection = path }
    }

    /// Startet ein Script nach Namen und wartet auf das Ergebnis.
    func runScript(named name: String, options: RunOptions = RunOptions()) async -> RunResult {
        startedByRequest = true
        start()
        guard let path = roots.scriptPath(named: name) else { return RunResult(failure: "Script „\(name)“ nicht gefunden") }
        guard !running.contains(path) else { return RunResult(failure: "„\(name)“ läuft bereits") }
        return await withCheckedContinuation { done in
            run(path: path, options: options) { done.resume(returning: $0) }
        }
    }

    var selectedScript: ScriptInfo? {
        scripts.first { $0.id == selection }
    }

    func reload() {
        guard !isLoading else { reloadAgain = true; return }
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
                if self.reloadAgain {
                    self.reloadAgain = false
                    self.reload()
                }
            }
        }
    }

    func run(_ script: ScriptInfo, options: RunOptions = RunOptions(), then: ((RunResult) -> Void)? = nil) {
        // Aus dem Fenster oder Menü gestartet: erst sichern, damit läuft, was im Editor steht.
        guard ScriptEditor.shared.save(script.path) else {
            append(script.path, LogEntry(level: .error, text: "Nicht gestartet: Die Änderungen im Editor ließen sich nicht sichern."))
            return
        }
        run(path: script.path, options: options, then: then)
    }

    private func run(path: String, options: RunOptions, then: ((RunResult) -> Void)?) {
        guard !running.contains(path) else { return }
        afterRun[path] = then
        running.insert(path)
        lastResult[path] = nil
        ScriptEditor.shared.mark(path, line: nil, message: nil)
        append(path, LogEntry(level: .log, text: "▶︎ \(((path as NSString).lastPathComponent as NSString).deletingPathExtension) gestartet"))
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
        selection = script.id
        UserDefaults.standard.set(true, forKey: AppSettings.editorKey)
        showMainWindow()
    }

    func openScriptsFolder() {
        NSWorkspace.shared.open(URL(fileURLWithPath: roots.icloud))
    }

    private func finish(_ path: String, _ result: RunResult) {
        running.remove(path)
        engines[path] = nil
        lastResult[path] = result
        if let line = result.errorLine {
            ScriptEditor.shared.mark(path, line: line, message: [result.errorName, result.errorMessage].compactMap { $0 }.joined(separator: ": "))
        }
        afterRun.removeValue(forKey: path)?(result)
    }

    fileprivate func appendLog(_ path: String, _ entry: LogEntry) { append(path, entry) }

    private func append(_ path: String, _ entry: LogEntry) {
        logs[path, default: []].append(entry)
        // ScriptX läuft lange im Hintergrund: Konsole begrenzen
        if let count = logs[path]?.count, count > 2000 { logs[path]?.removeFirst(count - 2000) }
    }
}

/// Leitet Meldungen aus Widget-Läufen (Hintergrund-Threads) in die Konsole des Scripts.
private final class LogSink: @unchecked Sendable {
    weak var target: AppModel?

    func send(_ path: String, _ entry: LogEntry) {
        Task { @MainActor [weak target] in target?.appendLog(path, entry) }
    }
}
