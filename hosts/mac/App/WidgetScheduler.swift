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

    let updater: WidgetUpdater
    private var timer: Timer?

    init(roots: ScriptXRoots, onLog: @escaping @Sendable (WidgetRequest, LogEntry) -> Void) {
        updater = WidgetUpdater(roots: roots, onLog: onLog)
    }

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick()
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

    private func run(_ r: WidgetRequest) {
        guard !running.contains(r) else { return }
        running.insert(r)
        let updater = updater
        Task.detached(priority: .utility) {
            let snap = updater.update(r)
            await MainActor.run {
                self.running.remove(r)
                self.snapshots[r] = snap
                WidgetUpdater.reloadWidgets()
            }
        }
    }
}
