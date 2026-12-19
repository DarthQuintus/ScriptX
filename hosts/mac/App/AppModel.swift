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
    /// Was das Fenster rechts zeigt; `.editor` ist das Script `selection`.
    /// `.section` ist die Übersicht, beschränkt auf einen eigenen Abschnitt (Seitenleiste).
    enum Page: Hashable { case scripts, section(UUID), gallery, deleted, editor }
    @Published var page = Page.scripts {
        didSet {
            switch page {
            case .scripts, .section: overviewPage = page
            case .gallery, .deleted, .editor: break
            }
        }
    }
    /// Zuletzt gezeigte Übersicht (alle Scripts oder ein Abschnitt) – dorthin führt „Zurück“ aus dem Editor.
    private(set) var overviewPage = Page.scripts
    /// Abschnitt, der gerade angelegt oder umbenannt wird, und der Name im Eingabefeld.
    @Published var sectionPrompt: SectionPrompt?
    @Published var sectionTitle = ""
    @Published var selection: ScriptInfo.ID?
    /// Script, dessen Aussehen gerade geändert wird.
    @Published var lookScript: ScriptInfo?
    @Published var logs: [String: [LogEntry]] = [:]
    @Published var running: Set<String> = []
    @Published var lastResult: [String: RunResult] = [:]
    /// Ende des letzten Laufs je Script (Kachel zeigt „fertig“ nur kurz).
    @Published var lastFinished: [String: Date] = [:]
    @Published var loadError: String?
    @Published var isLoading = false

    @Published private(set) var roots = ScriptXRoots.standard()
    /// Der Scripts-Ordner fehlt → Startbildschirm zur Auswahl.
    @Published private(set) var folderMissing = false
    @Published var showNewScript = false
    /// Script, nach dessen Löschen gerade gefragt wird.
    @Published var scriptToDelete: ScriptInfo?
    /// Script, dessen Versionsverlauf gerade offen ist.
    @Published var historyScript: ScriptInfo?
    /// Script, für das gerade ein Fehlerbericht zusammengestellt wird.
    @Published var reportScript: ScriptInfo?
    /// Beginn des laufenden Laufs je Script (Laufzeit in der Konsole).
    private var runStarted: [String: Date] = [:]
    /// Nach dem nächsten Laden auswählen (neu angelegtes Script).
    private var selectWhenLoaded: String?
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
    /// Scripts in der Menüleiste und nach Zeitplan (Fenster „Automatisch ausführen“).
    let menuBar = MenuBarScripts()
    let scheduler = ScriptScheduler()
    /// Scripts, deren Werkzeuge KI-Apps auf Abruf nutzen.
    let toolScripts = ToolScripts()
    @Published var automationScript: ScriptInfo?
    /// Eigene Anordnung der Übersicht (Abschnitte, Reihenfolge) für den aktuellen Scripts-Ordner.
    @Published private(set) var layout = ScriptLayout()

    private var started = false
    /// Ein Script wurde von außen angefordert (Adresse, Kurzbefehl, Mitteilung) – beim Start dann kein Fenster zeigen.
    private(set) var startedByRequest = CommandLine.arguments.contains(MCPServer.launchArgument)

    private init() {
        let sink = LogSink()
        widgets = WidgetScheduler(roots: .standard()) { request, entry in
            sink.send(ScriptXRoots.standard().icloud + "/" + request.script + ".js",
                      LogEntry(level: entry.level, text: "[Widget \(request.family)] \(entry.text)", date: entry.date))
        }
        sink.target = self
    }

    /// Einmal beim App-Start – auch ohne Fenster (Anmeldung, Kurzbefehl).
    func start() {
        guard !started else { return }
        started = true
        layout = ScriptLayoutStore.load(folder: roots.icloud)
        reload()
        widgets.start()
        menuBar.start()
        scheduler.start()
        AppTools.shared.start()
        watchFolder()
        HotKeyCenter.shared.start()
    }

    private func watchFolder() {
        watcher = FolderWatcher(path: roots.icloud) { [weak self] in
            MainActor.assumeIsolated {
                self?.reload()
                ScriptEditor.shared.filesChanged()
            }
        }
    }

    // MARK: Scripts-Ordner

    /// Wählt den Scripts-Ordner; nil = Scriptable-Ordner in iCloud Drive.
    func setFolder(_ path: String?) {
        ScriptXSettings.scriptsFolder = path
        refreshFolder()
    }

    /// Einstellung neu einlesen (auch nach „Erneut suchen“).
    func refreshFolder() {
        roots = .standard()
        layout = ScriptLayoutStore.load(folder: roots.icloud)
        leaveMissingSection()
        widgets.setRoots(roots)
        watchFolder()
        // Läuft gerade noch ein Laden aus dem alten Ordner, lädt reload() danach noch einmal.
        reload()
    }

    /// Eigener Ordner ohne Scriptable, auf Wunsch mit den mitgelieferten Beispielen.
    func useOwnFolder(_ path: String, examples: Bool) throws {
        let fm = FileManager.default
        try fm.createDirectory(atPath: path, withIntermediateDirectories: true)
        if examples, let source = Bundle.main.url(forResource: "Beispiele", withExtension: "bundle") {
            // Nie etwas ersetzen, was schon da ist.
            for name in try fm.contentsOfDirectory(atPath: source.path) where !name.hasPrefix(".") && !fm.fileExists(atPath: path + "/" + name) {
                try fm.copyItem(atPath: source.path + "/" + name, toPath: path + "/" + name)
            }
        }
        setFolder(path)
    }

    /// Legt ein Script an, wählt es aus und öffnet den Editor.
    func createScript(named name: String, template: ScriptTemplate) throws {
        let path = try template.create(named: name, in: roots.icloud)
        ScriptTrust.shared.trust(name)
        selectWhenLoaded = path
        UserDefaults.standard.set(true, forKey: AppSettings.editorKey)
        reload()
    }

    func newScript() {
        guard !folderMissing else { return }
        showMainWindow()
        showNewScript = true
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
            page = .editor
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
    func runScript(named name: String, options: RunOptions = RunOptions(), origin: ScriptTrust.Origin = .external) async -> RunResult {
        startedByRequest = true
        start()
        guard let path = roots.scriptPath(named: name) else { return RunResult(failure: String(localized: "Script „\(name)“ nicht gefunden")) }
        guard !running.contains(path) else { return RunResult(failure: String(localized: "„\(name)“ läuft bereits")) }
        guard ScriptTrust.shared.mayRun(path: path, origin: origin) else {
            return RunResult(failure: String(localized: "„\(name)“ wurde nicht gestartet."))
        }
        return await withCheckedContinuation { done in
            run(path: path, options: options) { done.resume(returning: $0) }
        }
    }

    /// Lauf für Menüleiste oder Zeitplan: wie runScript(named:), zählt aber nicht als Start von außen und fragt nie nach –
    /// beim Einschalten im Fenster „Automatisch ausführen“ hat der Nutzer dem Script schon vertraut.
    func runAutomatically(named name: String, options: RunOptions) async -> RunResult {
        guard let path = roots.scriptPath(named: name) else { return RunResult(failure: String(localized: "Script „\(name)“ nicht gefunden")) }
        guard !running.contains(path) else { return RunResult(failure: String(localized: "„\(name)“ läuft bereits")) }
        guard ScriptTrust.shared.trusted.contains(name) else {
            return RunResult(failure: String(localized: "„\(name)“ wurde nicht gestartet: Das Script ist noch nicht vertrauenswürdig – einmal von Hand ausführen."))
        }
        return await withCheckedContinuation { done in
            run(path: path, options: options) { done.resume(returning: $0) }
        }
    }

    /// Das gerade geöffnete Script; in der Übersicht und der Galerie keines.
    var selectedScript: ScriptInfo? {
        page == .editor ? scripts.first { $0.id == selection } : nil
    }

    func reload() {
        guard !isLoading else { reloadAgain = true; return }
        isLoading = true
        let roots = roots
        Task.detached {
            let result: Result<[ScriptInfo], Error> = Result { try ScriptEngine(roots: roots).listScripts() }
            await MainActor.run {
                self.isLoading = false
                // Inzwischen wurde ein anderer Ordner gewählt: Ergebnis verwerfen.
                if roots != self.roots {
                    self.reloadAgain = false
                    self.reload()
                    return
                }
                self.folderMissing = !roots.folderExists
                switch result {
                case .success(let list):
                    self.scripts = list
                    ScriptTrust.shared.seedIfNeeded(list)
                    self.widgets.publishScripts(list)
                    self.loadError = nil
                    if let path = self.selectWhenLoaded, list.contains(where: { $0.id == path }) {
                        self.selection = path
                        self.page = .editor
                        self.selectWhenLoaded = nil
                    } else if self.page == .editor && !list.contains(where: { $0.id == self.selection }) {
                        self.page = self.overviewPage // gelöscht oder anderer Ordner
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
            append(script.path, LogEntry(level: .error, text: String(localized: "Nicht gestartet: Die Änderungen im Editor ließen sich nicht sichern.")))
            return
        }
        guard ScriptTrust.shared.mayRun(path: script.path, origin: .user) else { return }
        run(path: script.path, options: options, then: then)
    }

    /// Lauf für eine KI-App; die Freigabe dieser Fassung hat `AppTools` schon geprüft.
    func runApproved(path: String, options: RunOptions, then: @escaping (RunResult) -> Void) {
        run(path: path, options: options, then: then)
    }

    private func run(path: String, options: RunOptions, then: ((RunResult) -> Void)?) {
        guard !running.contains(path) else { return }
        afterRun[path] = then
        running.insert(path)
        runStarted[path] = Date()
        lastResult[path] = nil
        ScriptEditor.shared.mark(path, line: nil, message: nil)
        append(path, LogEntry(level: .log, text: "▶︎ " + String(localized: "\(((path as NSString).lastPathComponent as NSString).deletingPathExtension) gestartet")))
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
                    self.append(script.path, LogEntry(level: .warn, text: String(localized: "Kein Widget gesetzt – im Widget-Modus muss das Script Script.setWidget(…) aufrufen.")))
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
        window.title = String(localized: "\(title) – Widget \(family.title)")
        window.contentView = view
        window.isReleasedWhenClosed = false
        window.center()
        previewWindows.removeAll { !$0.isVisible }
        previewWindows.append(window)
        window.makeKeyAndOrderFront(nil)
    }

    /// Bricht einen laufenden Script-Lauf ab.
    func stop(_ script: ScriptInfo) { stop(path: script.path) }

    func stop(path: String) { engines[path]?.stop() }

    func clearLog(for script: ScriptInfo) {
        logs[script.path] = []
        lastResult[script.path] = nil
    }

    /// Legt ein Script in den Papierkorb. Vorher landet der Stand (auch Ungesichertes aus dem Editor) im Versionsverlauf.
    func deleteScript(_ script: ScriptInfo) {
        let path = script.path
        if running.contains(path) { stop(script) }
        let history = ScriptHistory.standard
        if let text = try? ScriptDocument.readIfExists(path).flatMap({ String(data: $0, encoding: .utf8) }) {
            try? history.record(path: path, text: text, reason: .deleted)
        }
        if let unsaved = ScriptEditor.shared.text(path), ScriptEditor.shared.isDirty(path) {
            try? history.record(path: path, text: unsaved, reason: .deleted)
        }
        do {
            var coordination: NSError?
            var failure: Error?
            NSFileCoordinator().coordinate(writingItemAt: URL(fileURLWithPath: path), options: .forDeleting, error: &coordination) { url in
                do { try FileManager.default.trashItem(at: url, resultingItemURL: nil) } catch { failure = error }
            }
            if let e = failure ?? coordination { throw e }
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = String(localized: "„\(script.name)“ ließ sich nicht löschen.")
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return
        }
        ScriptEditor.shared.discard(path)
        ScriptTrust.shared.forget(script.name)
        menuBar.forget(script.name)
        scheduler.forget(script.name)
        toolScripts.forget(script.name)
        changeLayout { $0.forget(script.name) }
        logs[path] = nil
        lastResult[path] = nil
        if selection == path {
            selection = nil
            if page == .editor { page = overviewPage }
        }
        scripts.removeAll { $0.path == path }
        reload()
    }

    func revealInFinder(_ script: ScriptInfo) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: script.path)])
    }

    func openInEditor(_ script: ScriptInfo) {
        openInEditor(path: script.id)
    }

    func openInEditor(path: String) {
        selection = path
        page = .editor
        UserDefaults.standard.set(true, forKey: AppSettings.editorKey)
        showMainWindow()
    }

    /// Nach dem Import: Script auswählen und im Editor öffnen, sobald es in der Liste steht.
    func openImported(path: String) {
        selectWhenLoaded = path
        UserDefaults.standard.set(true, forKey: AppSettings.editorKey)
        showMainWindow()
        reload()
    }

    func openScriptsFolder() {
        NSWorkspace.shared.open(URL(fileURLWithPath: roots.icloud))
    }

    private func finish(_ path: String, _ result: RunResult) {
        running.remove(path)
        engines[path] = nil
        lastResult[path] = result
        lastFinished[path] = Date()
        if let start = runStarted.removeValue(forKey: path) {
            let took = Self.duration(Date().timeIntervalSince(start))
            let text = result.ok ? String(localized: "Fertig nach \(took)")
                : result.wasCancelled ? String(localized: "Abgebrochen nach \(took)") : String(localized: "Fehler nach \(took)")
            append(path, LogEntry(level: .log, text: "■ " + text))
        }
        if let line = result.errorLine {
            ScriptEditor.shared.mark(path, line: line, message: [result.errorName, result.errorMessage].compactMap { $0 }.joined(separator: ": "))
        }
        afterRun.removeValue(forKey: path)?(result)
    }

    /// „340 ms“, „2,4 s“, „1:05 min“
    static func duration(_ seconds: TimeInterval) -> String {
        if seconds < 1 { return "\(Int((seconds * 1000).rounded())) ms" }
        if seconds < 60 { return seconds.formatted(.number.precision(.fractionLength(1))) + " s" }
        let s = Int(seconds.rounded())
        return String(format: "%d:%02d min", s / 60, s % 60)
    }

    // MARK: Anordnung

    /// Scripts in der Anordnung der Übersicht – für die Menüleiste (Menü und Kacheln).
    var arrangedGroups: [(group: ScriptLayout.Group, scripts: [ScriptInfo])] {
        let byName = Dictionary(scripts.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        return layout.groups(scripts.map(\.name)).map { ($0, $0.scripts.compactMap { byName[$0] }) }
    }

    /// Ändert die Anordnung der Übersicht und merkt sie sich für diesen Ordner.
    func changeLayout(_ change: (inout ScriptLayout) -> Void) {
        var copy = layout.including(scripts.map(\.name))
        change(&copy)
        guard copy != layout else { return }
        layout = copy
        ScriptLayoutStore.save(copy, folder: roots.icloud)
        leaveMissingSection()
    }

    /// Abschnitt aufgelöst oder anderer Ordner: zurück zu allen Scripts.
    private func leaveMissingSection() {
        guard case .section(let id) = overviewPage, !layout.sections.contains(where: { $0.id == id }) else { return }
        if page == overviewPage { page = .scripts } else { overviewPage = .scripts }
    }

    /// Fragt nach dem Namen eines neuen oder vorhandenen Abschnitts (Eingabe in `ContentView`).
    func askForSection(_ prompt: SectionPrompt) {
        sectionTitle = prompt.section.flatMap { id in layout.sections.first { $0.id == id }?.title } ?? ""
        sectionPrompt = prompt
    }

    func finishSectionPrompt(_ prompt: SectionPrompt) {
        let title = sectionTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = prompt.section {
            if !title.isEmpty { changeLayout { $0.rename(id, to: title) } }
        } else {
            let name = title.isEmpty ? String(localized: "Neuer Abschnitt") : title
            withAnimation { changeLayout { $0.addSection(title: name, with: prompt.script.map { [$0] } ?? []) } }
        }
        sectionPrompt = nil
    }

    // MARK: Gelöschte Scripts

    /// Legt ein gelöschtes Script aus dem Versionsverlauf wieder in den Scripts-Ordner (nie über ein vorhandenes).
    func restoreDeleted(path: String, version: ScriptHistory.Version) {
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        do {
            guard (path as NSString).deletingLastPathComponent == roots.icloud else {
                throw CocoaError(.fileWriteNoPermission, userInfo: [NSLocalizedDescriptionKey: String(localized: "Das Script lag in einem anderen Scripts-Ordner.")])
            }
            guard !FileManager.default.fileExists(atPath: path) else {
                throw CocoaError(.fileWriteFileExists, userInfo: [NSLocalizedDescriptionKey: String(localized: "Es gibt schon ein Script „\(name)“.")])
            }
            try Data(try version.text().utf8).write(to: URL(fileURLWithPath: path), options: .withoutOverwriting)
            ScriptTrust.shared.trust(name)
            selectWhenLoaded = path
            reload()
        } catch {
            let alert = NSAlert()
            alert.messageText = String(localized: "„\(name)“ ließ sich nicht wiederherstellen.")
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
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
