import AppKit
import SwiftUI

/// Hilfe: Was ist auf dem Mac anders als in Scriptable? Einmal beim ersten Start, danach über das Menü Hilfe.
@MainActor
enum HelpWindow {
    private static var window: NSWindow?
    private static let seenKey = "seenMacDifferences"

    static func show() {
        UserDefaults.standard.set(true, forKey: seenKey)
        let w = window ?? make()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    /// Beim ersten Start (auch nach dem Update auf eine Version mit dieser Hilfe) einmal zeigen.
    static func showOnceIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: seenKey) else { return }
        show()
    }

    private static func make() -> NSWindow {
        let w = NSWindow(contentViewController: NSHostingController(rootView: MacDifferencesView { window?.close() }))
        w.styleMask = [.titled, .closable, .resizable]
        w.tabbingMode = .disallowed // sonst hängt macOS das Fenster als Tab an das Hauptfenster
        w.title = String(localized: "Was ist auf dem Mac anders?")
        w.isReleasedWhenClosed = false
        w.setContentSize(NSSize(width: 620, height: 680))
        w.center()
        return w
    }
}

struct MacDifferencesView: View {
    var close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Was ist auf dem Mac anders?").font(.largeTitle.bold())
                        Text("Deine Scriptable-Scripts laufen in ScriptX unverändert. Ein paar Dinge gehen auf dem Mac aber anders – oder gar nicht.")
                            .foregroundStyle(.secondary)
                    }

                    group("Genauso wie in Scriptable", symbol: "checkmark.circle.fill", color: .green) {
                        item("Dieselben Scripts", "ScriptX liest den Scriptable-Ordner in iCloud Drive. Was du auf dem iPad änderst, läuft kurz darauf auch am Mac.")
                        item("Fast die ganze Scriptable-Schnittstelle", "Widgets, Dialoge, Tabellen, WebView, Dateien, Netz, Mitteilungen, Kalender, Kontakte, Standort, Fotos und Diktat.")
                        item("Freigaben", "Kalender, Kontakte, Standort, Fotos oder Mikrofon fragt macOS erst ab, wenn ein Script sie wirklich benutzt.")
                    }

                    group("Anders auf dem Mac", symbol: "arrow.triangle.swap", color: .orange) {
                        item("Schlüsselbund", "Werte aus Keychain werden zwischen iPad und Mac nicht abgeglichen. Fehlt einem Script ein Schlüssel, fragt ScriptX einmal danach. Alle auf einmal holst du unter Einstellungen › Schlüsselbund › Vom iPad übertragen.")
                        item("Widgets brauchen ScriptX", "Die Scripts der Schreibtisch-Widgets laufen in ScriptX. Damit sie aktuell bleiben, schalte in den Einstellungen „Bei der Anmeldung starten“ ein. Knöpfe in Widgets wirken nur, solange ScriptX läuft.")
                        item("Links auf Scripts", "Adressen wie scriptable:///run/… lenkt ScriptX auf sich um. Für neue Links gibt URLScheme.forRunningScript() eine scriptx://-Adresse.")
                        item("Kurzbefehle", "Nutze in der Kurzbefehle-App die Aktion „Script ausführen“ von ScriptX. Läuft das Script schon, meldet sie einen Fehler.")
                        item("Mitteilungen", "Alle Töne werden zum Standardton. Script-Ansichten in Mitteilungen (runsInNotification) gibt es nicht.")
                        item("Dialoge", "Alerts, Datumsauswahl sowie Kalender- und Kontaktdialoge sehen aus wie Mac-Dialoge und sind teils einfacher als auf dem iPad. Contact.note bleibt leer.")
                    }

                    group("Nur auf iPhone und iPad", symbol: "iphone", color: .secondary) {
                        item("Kamera", "Photos.fromCamera() gibt es auf dem Mac nicht. Das Script bekommt eine klare Fehlermeldung.")
                        item("Sperrbildschirm-Widgets", "Auf dem Mac gibt es nur die Widgets für den Schreibtisch: klein, mittel, groß und extragroß.")
                    }

                    group("Nur in ScriptX", symbol: "sparkles", color: .purple) {
                        item("KI im Script", "Mit der Klasse AI fragt ein Script eine KI: Claude oder ChatGPT über dein eigenes Abo oder Ollama lokal auf dem Mac. Vor der ersten Nutzung fragt ScriptX nach.")
                        item("Tastenkürzel und Menüleiste", "Starte Scripts mit eigenen Tastenkürzeln oder aus dem Menüleisten-Symbol.")
                        item("Editor und Galerie", "Der Editor kennt die Scriptable-Befehle. Die Galerie zeigt Widgets und Scripts aus dem Netz.")
                        item("Erkennen", "typeof ScriptX !== 'undefined' verrät einem Script, dass es in ScriptX läuft.")
                    }

                    Link("Scriptable-Dokumentation öffnen", destination: URL(string: "https://docs.scriptable.app")!)
                }
                .padding(28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Text("Diese Übersicht findest du jederzeit im Menü Hilfe.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Los geht’s", action: close).keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
    }

    private func group(_ title: LocalizedStringKey, symbol: String, color: Color, @ViewBuilder items: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: symbol).font(.title3.bold()).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 10) { items() }.padding(.leading, 30)
        }
    }

    private func item(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).fontWeight(.semibold)
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
