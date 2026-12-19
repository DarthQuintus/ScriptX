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

/// Seiten auf GitHub, in der Sprache der App (Deutsch oder sonst Englisch).
enum DocLinks {
    private static var german: Bool { Bundle.main.preferredLocalizations.first?.hasPrefix("de") == true }
    private static func page(_ english: String, _ german: String) -> URL {
        URL(string: "https://github.com/DarthQuintus/ScriptX/blob/main/" + (Self.german ? german : english))!
    }
    static var scripting: URL { page("docs/scripting.md", "docs/scripting.de.md") }
    static var privacy: URL { page("docs/privacy.md", "docs/datenschutz.md") }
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
                        item("Adressen mit http://", "ScriptX lädt nur verschlüsselt (HTTPS). Braucht ein Script eine Seite, die es nur über HTTP gibt, trage ihre Domain unter Einstellungen › Sicherheit › Ausnahmen für HTTP ein.")
                        item("Mitteilungen", "Alle Töne werden zum Standardton. Script-Ansichten in Mitteilungen (runsInNotification) gibt es nicht.")
                        item("Dialoge", "Alerts, Datumsauswahl sowie Kalender- und Kontaktdialoge sehen aus wie Mac-Dialoge und sind teils einfacher als auf dem iPad. Contact.note bleibt leer.")
                    }

                    group("Nur auf iPhone und iPad", symbol: "iphone", color: .secondary) {
                        item("Kamera", "Photos.fromCamera() gibt es auf dem Mac nicht. Das Script bekommt eine klare Fehlermeldung.")
                        item("Sperrbildschirm-Widgets", "Auf dem Mac gibt es nur die Widgets für den Schreibtisch: klein, mittel, groß und extragroß.")
                    }

                    group("Nur in ScriptX", symbol: "sparkles", color: .purple) {
                        item("KI im Script", "Mit der Klasse AI fragt ein Script eine KI: Claude oder ChatGPT über dein eigenes Abo, lokal Ollama oder Apple Intelligence. Einrichten unter Einstellungen › KI; vor der ersten Nutzung fragt ScriptX nach.")
                        item("Werkzeuge für KI-Apps", "Mit AITools bietet ein laufendes Script Funktionen, Inhalte und fertige Anfragen an, die z. B. die Claude-App nutzen kann (Einstellungen › KI › Werkzeuge für KI-Apps).")
                        item("MCP-Server nutzen", "Mit MCPClient nutzt ein Script Werkzeuge, Ressourcen und Prompts von MCP-Servern, die du unter Einstellungen › KI einträgst. ScriptX fragt je Script und Server einmal nach.")
                        item("Scripts mit der KI schreiben", "Auf Wunsch liest eine KI-App wie Claude deine Scripts, führt sie aus und schlägt Änderungen vor. Über Ausführen und Sichern entscheidest du (Einstellungen › KI).")
                        item("Menüleiste und Zeitpläne", "Rechtsklick auf eine Kachel › Automatisch ausführen: als eigener Eintrag in der Menüleiste (ScriptX.setMenuBar) oder nach Zeitplan (config.runsOnSchedule).")
                        item("Knöpfe in Widgets", "addButton, addToggle und addProgress machen Schreibtisch-Widgets bedienbar. Ein Klick startet das Script mit args.widgetAction.")
                        item("Tastenkürzel und Kurzbefehle", "Starte Scripts mit eigenen Tastenkürzeln, aus dem Menüleisten-Symbol oder der Kurzbefehle-App.")
                        item("Editor und Galerie", "Der Editor kennt die Scriptable-Befehle. Die Galerie zeigt Widgets und Scripts aus dem Netz.")
                        item("Erkennen", "typeof ScriptX !== 'undefined' verrät einem Script, dass es in ScriptX läuft.")
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Link("Anleitung: Scripts für ScriptX schreiben", destination: DocLinks.scripting)
                        Link("Scriptable-Dokumentation öffnen", destination: URL(string: "https://docs.scriptable.app")!)
                    }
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
