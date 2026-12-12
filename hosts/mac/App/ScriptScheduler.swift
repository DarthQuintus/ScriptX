import AppKit
import ScriptXKit

/// Zeitpläne und Auslöser ohne Widget (Abrundung 8): Scripts laufen alle n Minuten, täglich zu einer Uhrzeit,
/// beim Start von ScriptX oder nach dem Aufwachen des Macs – im Hintergrund mit config.runsOnSchedule und args.trigger.
/// Nur solange ScriptX läuft (dafür gibt es „Bei der Anmeldung starten“).
@MainActor
final class ScriptScheduler: ObservableObject {
    static let key = "scriptSchedules"

    @Published private(set) var schedules: [String: ScriptSchedule]
    /// Nächster wiederkehrender Lauf je Script.
    @Published private(set) var next: [String: Date] = [:]

    private var lastRun: [String: Date] = [:]
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private let defaults = UserDefaults.standard

    init() {
        let data = UserDefaults.standard.data(forKey: Self.key)
        schedules = data.flatMap { try? JSONDecoder().decode([String: ScriptSchedule].self, from: $0) } ?? [:]
    }

    func schedule(for name: String) -> ScriptSchedule { schedules[name] ?? ScriptSchedule() }

    func set(_ schedule: ScriptSchedule, for name: String) {
        schedules[name] = schedule.isActive ? schedule : nil
        if let data = try? JSONEncoder().encode(schedules) { defaults.set(data, forKey: Self.key) }
        lastRun[name] = Date()
        plan(name)
    }

    /// Script gelöscht: Zeitplan entfernen.
    func forget(_ name: String) {
        guard schedules[name] != nil else { return }
        set(ScriptSchedule(), for: name)
    }

    func start() {
        guard timer == nil else { return }
        let now = Date()
        for name in schedules.keys {
            lastRun[name] = now
            plan(name)
        }
        for (name, s) in schedules where s.atLaunch { run(name, .launch) }
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            // Kurz warten: Gleich nach dem Aufwachen fehlt oft noch das Netz.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(10))
                guard let self else { return }
                for (name, s) in self.schedules where s.afterWake { self.run(name, .wake) }
            }
        }
    }

    private func plan(_ name: String) {
        guard let s = schedules[name] else { next[name] = nil; return }
        next[name] = s.nextRun(after: Date(), lastRun: lastRun[name] ?? Date())
    }

    private func tick() {
        let now = Date()
        for (name, date) in next where date <= now {
            run(name, schedules[name]?.repeats == .daily ? .daily : .interval)
        }
    }

    private func run(_ name: String, _ trigger: ScheduleTrigger) {
        lastRun[name] = Date()
        plan(name)
        var options = RunOptions()
        options.trigger = trigger
        Task { _ = await AppModel.shared.runAutomatically(named: name, options: options) }
    }
}
