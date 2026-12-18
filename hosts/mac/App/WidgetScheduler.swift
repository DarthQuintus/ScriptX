import Foundation
import ScriptXKit
import ScriptXWidgetKit

/// Hält die Widgets auf dem Schreibtisch aktuell, solange ScriptX läuft:
/// liest jede Minute aus, welche ScriptX-Widgets mit welchem Script/Parameter platziert sind (meldet die Erweiterung),
/// lässt fällige Scripts als Widget laufen (WidgetUpdater) und lädt danach die Widgets neu.
@MainActor
final class WidgetScheduler: ObservableObject {
    /// Platzierte Widgets mit ihrem letzten Stand.
    @Published private(set) var placed: [WidgetRequest] = []
    @Published private(set) var snapshots: [WidgetRequest: WidgetStore.Snapshot] = [:]
    @Published private(set) var running: Set<WidgetRequest> = []

    private(set) var updater: WidgetUpdater
    private var timer: Timer?
    private var actionWatcher: FolderWatcher?
    /// Antippen im Widget, während es gerade neu berechnet wird.
    private var waiting: [WidgetRequest: [(URL, WidgetAction?)]] = [:]
    private let onLog: @Sendable (WidgetRequest, LogEntry) -> Void

    init(roots: ScriptXRoots, onLog: @escaping @Sendable (WidgetRequest, LogEntry) -> Void) {
        self.onLog = onLog
        updater = WidgetUpdater(roots: roots, onLog: onLog)
    }

    /// Anderer Scripts-Ordner: alle Widgets neu berechnen.
    func setRoots(_ roots: ScriptXRoots) {
        guard roots != updater.roots else { return }
        updater = WidgetUpdater(roots: roots, onLog: onLog)
        if timer != nil { refreshNow() }
    }

    func start() {
        guard timer == nil else { return }
        // Nach einem Update zeigt die noch laufende alte Erweiterung nichts mehr an.
        Task.detached(priority: .utility) {
            guard StaleWidgetExtension.terminate() else { return }
            try? await Task.sleep(for: .seconds(1))
            await MainActor.run { WidgetUpdater.reloadWidgets() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick()
        let actions = updater.store.actionsDirectory
        try? FileManager.default.createDirectory(at: actions, withIntermediateDirectories: true)
        actionWatcher = FolderWatcher(path: actions.path, latency: 0.05, suffix: ".json") { [weak self] in
            MainActor.assumeIsolated { self?.handleActions() }
        }
    }

    /// Knopf oder Schalter in einem Widget: Script mit args.widgetAction laufen lassen.
    private func handleActions() {
        for (file, a) in updater.store.claimActions() {
            let r = WidgetRequest(script: a.script, parameter: a.parameter, family: a.family)
            if running.contains(r) { waiting[r, default: []].append((file, a.action)) } else { run(r, action: a.action, file: file) }
        }
    }

    /// Script-Liste für die Auswahl beim Bearbeiten eines Widgets.
    func publishScripts(_ scripts: [ScriptInfo]) {
        updater.publishScripts(scripts)
    }

    func widgets(for script: ScriptInfo) -> [WidgetRequest] {
        placed.filter { $0.script == script.name }
    }

    /// Alle platzierten Widgets (oder nur die eines Scripts) sofort neu berechnen.
    func refreshNow(script: String? = nil) {
        readPlaced { [weak self] list in
            guard let self else { return }
            for r in list where script == nil || r.script == script { self.run(r) }
        }
    }

    private func tick() {
        readPlaced { [weak self] list in
            guard let self else { return }
            let now = Date()
            for r in list {
                let snap = self.snapshots[r] ?? self.updater.store.snapshot(script: r.script, parameter: r.parameter, family: r.family)
                if let snap { self.snapshots[r] = snap }
                if snap == nil || snap!.nextUpdate <= now { self.run(r) }
            }
        }
    }

    /// Platzierte Widgets: Die Erweiterung meldet sie bei jedem Zeitplan in der Ablage (requests/).
    private func readPlaced(_ then: @escaping @MainActor ([WidgetRequest]) -> Void) {
        let list = updater.store.requests().map { WidgetRequest(script: $0.script, parameter: $0.parameter, family: $0.family) }
        placed = list
        then(list)
    }

    private func run(_ r: WidgetRequest, action: WidgetAction? = nil, file: URL? = nil) {
        guard !running.contains(r) else { return }
        running.insert(r)
        let updater = updater
        Task.detached(priority: .utility) {
            let snap = updater.update(r, action: action)
            await MainActor.run {
                self.running.remove(r)
                self.snapshots[r] = snap
                // Erst jetzt ist der neue Stand da, auf den die Erweiterung wartet.
                if let file { updater.store.finishAction(file) }
                if var queue = self.waiting[r], !queue.isEmpty {
                    let (nextFile, nextAction) = queue.removeFirst()
                    self.waiting[r] = queue
                    self.run(r, action: nextAction, file: nextFile)
                }
                WidgetUpdater.reloadWidgets()
            }
        }
    }
}
