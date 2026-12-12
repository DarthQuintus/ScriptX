import ScriptXKit
import SwiftUI

/// „Automatisch ausführen“: Script in der Menüleiste zeigen und/oder nach Zeitplan und bei Ereignissen laufen lassen.
struct AutomationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    let script: ScriptInfo

    @State private var inMenuBar = false
    @State private var schedule = ScriptSchedule()
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("„\(script.name)“ automatisch ausführen").font(.title3.bold()).padding([.horizontal, .top], 20)
            Form {
                Section {
                    Toggle("In der Menüleiste zeigen", isOn: $inMenuBar)
                } header: {
                    Text("Menüleiste")
                } footer: {
                    Text("Das Script läuft im Hintergrund und zeigt, was es mit ScriptX.setMenuBar(…) setzt – sonst die Texte seines Widgets. Ohne refreshAfter läuft es alle 5 Minuten neu.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section {
                    Picker("Wiederholen", selection: $schedule.repeats) {
                        Text("Nie").tag(ScriptSchedule.Repeat.never)
                        Text("In festem Abstand").tag(ScriptSchedule.Repeat.interval)
                        Text("Täglich").tag(ScriptSchedule.Repeat.daily)
                    }
                    if schedule.repeats == .interval {
                        Stepper(value: $schedule.intervalMinutes, in: 1...1440, step: schedule.intervalMinutes < 15 ? 1 : 5) {
                            Text("Alle \(schedule.intervalMinutes) Minuten")
                        }
                    }
                    if schedule.repeats == .daily {
                        DatePicker("Uhrzeit", selection: time, displayedComponents: .hourAndMinute)
                        weekdayPicker
                    }
                    Toggle("Beim Start von ScriptX", isOn: $schedule.atLaunch)
                    Toggle("Nach dem Aufwachen des Macs", isOn: $schedule.afterWake)
                } header: {
                    Text("Zeitplan und Auslöser")
                } footer: {
                    Text("Läuft nur, solange ScriptX geöffnet ist – dafür in den Einstellungen „Bei der Anmeldung starten“ wählen. Im Script zeigen config.runsOnSchedule und args.trigger (\"interval\", \"daily\", \"launch\", \"wake\"), warum es läuft.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                if let next = model.scheduler.next[script.name] {
                    Text("Nächster Lauf: \(next.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Abbrechen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Sichern") { save() }.keyboardShortcut(.defaultAction)
            }
            .padding(20)
        }
        .frame(width: 480)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            inMenuBar = model.menuBar.contains(script.name)
            schedule = model.scheduler.schedule(for: script.name)
        }
    }

    private var time: Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: schedule.hour, minute: schedule.minute, second: 0, of: Date()) ?? Date() },
            set: {
                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                schedule.hour = c.hour ?? 8
                schedule.minute = c.minute ?? 0
            })
    }

    /// Wochentage in der Reihenfolge des Systems (z. B. Montag zuerst); keiner gewählt = jeden Tag.
    private var weekdayPicker: some View {
        let cal = Calendar.current
        let order = (0..<7).map { (cal.firstWeekday - 1 + $0) % 7 + 1 }
        return HStack(spacing: 4) {
            Text("Tage")
            Spacer()
            ForEach(order, id: \.self) { day in
                let on = schedule.weekdays.contains(day)
                Button(cal.veryShortStandaloneWeekdaySymbols[day - 1]) {
                    if on { schedule.weekdays.remove(day) } else { schedule.weekdays.insert(day) }
                }
                .buttonStyle(.bordered)
                .tint(on ? .accentColor : nil)
                .help(cal.standaloneWeekdaySymbols[day - 1])
            }
        }
        .help(String(localized: "Keiner gewählt: jeden Tag"))
    }

    private func save() {
        // Läuft das Script künftig ohne Zutun, muss es vertrauenswürdig sein (fragt bei Scripts aus dem Internet).
        if (inMenuBar || schedule.isActive) && !ScriptTrust.shared.mayRun(path: script.path, origin: .user) { return }
        model.menuBar.set(script.name, enabled: inMenuBar)
        model.scheduler.set(schedule, for: script.name)
        dismiss()
    }
}
