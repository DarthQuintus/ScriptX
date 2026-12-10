import AppKit
import ScriptXKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("Allgemein", systemImage: "gearshape") }
            HotKeySettings().tabItem { Label("Tastenkürzel", systemImage: "keyboard") }
        }
        .frame(width: 480, height: 360)
    }
}

private struct GeneralSettings: View {
    @AppStorage(AppSettings.menuBarKey) private var showMenuBar = true
    @State private var login = AppSettings.loginItem
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Toggle("Bei der Anmeldung starten", isOn: Binding(get: { login == .enabled || login == .requiresApproval }, set: setLogin))
                if login == .requiresApproval {
                    HStack {
                        Text("macOS wartet noch auf deine Freigabe.").foregroundStyle(.orange)
                        Spacer()
                        Button("Anmeldeobjekte öffnen") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                if let error { Text(error).font(.caption).foregroundStyle(.red) }
            } footer: {
                Text("ScriptX startet dann ohne Fenster und hält die Widgets auf dem Schreibtisch aktuell.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Symbol in der Menüleiste", isOn: $showMenuBar)
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login = AppSettings.loginItem
        }
    }

    private func setLogin(_ on: Bool) {
        do {
            try AppSettings.setLoginItem(on)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        login = AppSettings.loginItem
    }
}

private struct HotKeySettings: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var hotKeys = HotKeyCenter.shared

    var body: some View {
        Form {
            Section {
                ForEach(model.scripts) { script in
                    HStack {
                        ScriptIcon(script: script, size: 20)
                        Text(script.name).lineLimit(1)
                        Spacer()
                        if hotKeys.failed.contains(script.name) {
                            Text("schon vergeben").font(.caption).foregroundStyle(.orange)
                        }
                        HotKeyRecorder(script: script.name)
                    }
                }
            } footer: {
                Text("Die Kürzel gelten überall, solange ScriptX läuft.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// Knopf zum Aufnehmen: klicken, Tasten drücken. Esc bricht ab, ⌫ entfernt das Kürzel.
private struct HotKeyRecorder: View {
    let script: String
    @ObservedObject private var hotKeys = HotKeyCenter.shared
    @State private var monitor: Any?

    var body: some View {
        Button(monitor != nil ? "Tasten drücken …" : hotKeys.keys[script]?.label ?? "Aufnehmen") {
            monitor == nil ? begin() : end()
        }
        .help("Klicken und Tasten drücken – Esc bricht ab, ⌫ entfernt das Kürzel")
        .onDisappear { if monitor != nil { end() } }
    }

    private func begin() {
        hotKeys.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            switch event.keyCode {
            case 53: end() // Esc
            case 51 where event.modifierFlags.intersection([.command, .option, .control]).isEmpty: // ⌫
                end()
                hotKeys.set(nil, for: script)
            default:
                if let k = HotKey(event: event) {
                    end()
                    hotKeys.set(k, for: script)
                } else {
                    NSSound.beep()
                }
            }
            return nil
        }
    }

    private func end() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        hotKeys.register()
    }
}

/// Menü des Symbols in der Menüleiste.
struct MenuBarMenu: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var hotKeys = HotKeyCenter.shared
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        ForEach(model.scripts) { script in
            if model.running.contains(script.path) {
                Button("\(script.name) stoppen") { model.stop(script) }
            } else {
                Button(script.name + (hotKeys.keys[script.name].map { "   \($0.label)" } ?? "")) { model.run(script) }
            }
        }
        Divider()
        Button("Widgets aktualisieren") { model.widgets.refreshNow() }
        Button("ScriptX öffnen") { model.showMainWindow() }
        Button("Einstellungen …") {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }
        Divider()
        Button("ScriptX beenden") { NSApp.terminate(nil) }
    }
}
