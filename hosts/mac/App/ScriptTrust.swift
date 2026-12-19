import AppKit
import ScriptXKit

/// Schutz vor fremden Scripts: Rückfrage, bevor ein unbekanntes Script von außen startet, ein aus dem Internet
/// geladenes Script zum ersten Mal läuft oder ein Script zum ersten Mal die KI (über das Abo des Nutzers) nutzt.
/// Gemerkt wird je Script-Name (UserDefaults).
@MainActor
final class ScriptTrust: ObservableObject {
    static let shared = ScriptTrust()

    enum Origin {
        /// Im Fenster, Menü oder per eigenem Tastenkürzel gestartet
        case user
        /// scriptx://-Adresse, Kurzbefehl, Mitteilung – kann von einer anderen App oder Webseite kommen
        case external
    }

    private static let trustedKey = "trustedScripts"
    private static let aiKey = "aiAllowedScripts"
    private static let aiRunKey = "aiRunApproved"
    private static let seededKey = "trustSeeded"
    private let defaults = UserDefaults.standard

    @Published private(set) var trusted: Set<String>
    @Published private(set) var aiAllowed: Set<String>
    /// Fassungen (SHA-256 des Quelltexts), die eine KI-App ohne Rückfrage ausführen darf, je Script eine. Anders als `trusted`
    /// gilt das nicht für den Namen: Nach jeder Änderung fragt ScriptX wieder.
    @Published private(set) var aiRunnable: [String: String]
    /// Offene KI-Rückfragen je Script: weitere Anfragen warten auf dieselbe Antwort.
    private var pendingAI: [String: [@Sendable (Bool) -> Void]] = [:]

    private init() {
        trusted = Set(defaults.stringArray(forKey: Self.trustedKey) ?? [])
        aiAllowed = Set(defaults.stringArray(forKey: Self.aiKey) ?? [])
        aiRunnable = defaults.dictionary(forKey: Self.aiRunKey) as? [String: String] ?? [:]
    }

    /// Beim ersten Start mit dieser Funktion: Alle vorhandenen Scripts gelten als eigene (außer aus dem Internet geladenen).
    func seedIfNeeded(_ scripts: [ScriptInfo]) {
        guard !defaults.bool(forKey: Self.seededKey) else { return }
        defaults.set(true, forKey: Self.seededKey)
        for s in scripts where !Self.isDownloaded(s.path) { trusted.insert(s.name) }
        save()
    }

    func trust(_ name: String) {
        guard trusted.insert(name).inserted else { return }
        save()
    }

    /// Gelöschtes Script: Ein neues gleichen Namens (etwa aus dem Internet) bekommt die Freigaben nicht geerbt.
    func forget(_ name: String) {
        let wasTrusted = trusted.remove(name) != nil
        let hadAI = aiAllowed.remove(name) != nil
        let hadRun = aiRunnable.removeValue(forKey: name) != nil
        if wasTrusted || hadAI || hadRun { save() }
    }

    /// Alle merken vergessen: Danach fragt ScriptX bei jedem Script von außen und vor jeder KI-Nutzung erneut.
    func reset() {
        trusted = []
        aiAllowed = []
        aiRunnable = [:]
        save()
    }

    func setAI(_ allowed: Bool, for name: String) {
        if allowed { aiAllowed.insert(name) } else { aiAllowed.remove(name) }
        save()
    }

    func mayAIRun(_ name: String, fingerprint: String) -> Bool { aiRunnable[name] == fingerprint }

    func allowAIRun(_ name: String, fingerprint: String) {
        aiRunnable[name] = fingerprint
        save()
    }

    private func save() {
        defaults.set(aiRunnable, forKey: Self.aiRunKey)
        defaults.set(trusted.sorted(), forKey: Self.trustedKey)
        defaults.set(aiAllowed.sorted(), forKey: Self.aiKey)
    }

    /// Von macOS als „aus dem Internet geladen“ markiert (Safari, Mail, AirDrop …).
    nonisolated static func isDownloaded(_ path: String) -> Bool {
        getxattr(path, "com.apple.quarantine", nil, 0, 0, 0) >= 0
    }

    // MARK: Start

    /// Darf das Script laufen? Fragt bei Bedarf nach; true = starten.
    func mayRun(path: String, origin: Origin) -> Bool {
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        if trusted.contains(name) { return true }
        let downloaded = Self.isDownloaded(path)
        if origin == .user && !downloaded {
            trust(name)
            return true
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = downloaded
            ? String(localized: "„\(name)“ stammt aus dem Internet. Trotzdem ausführen?")
            : String(localized: "Eine andere App oder Webseite möchte „\(name)“ starten.")
        alert.informativeText = String(localized: "Scripts können deine Dateien lesen und ändern, Daten ins Netz senden und – nach deiner Freigabe – Kalender, Kontakte und Standort nutzen. Führe nur Scripts aus, denen du vertraust.")
        alert.addButton(withTitle: String(localized: "Ausführen"))
        alert.addButton(withTitle: String(localized: "Abbrechen"))
        alert.addButton(withTitle: String(localized: "Quelltext ansehen"))
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            trust(name)
            return true
        case .alertThirdButtonReturn:
            AppModel.shared.openInEditor(path: path)
            return false
        default:
            return false
        }
    }

    // MARK: KI

    /// Hängt die Rückfrage in ScriptXKit ein (einmal beim Start).
    static func installAIPermission() {
        AIPermission.ask = { script, provider, local, done in
            Task { @MainActor in ScriptTrust.shared.askAI(script, provider: provider, local: local, done) }
        }
    }

    private func askAI(_ script: String, provider: String, local: Bool, _ done: @escaping @Sendable (Bool) -> Void) {
        if aiAllowed.contains(script) { done(true); return }
        if pendingAI[script] != nil { pendingAI[script]?.append(done); return }
        pendingAI[script] = [done]
        let alert = NSAlert()
        alert.messageText = String(localized: "„\(script)“ möchte die KI fragen.")
        alert.informativeText = local
            ? String(localized: "Die Anfragen gehen an \(provider) auf deinem Mac (gewählt in den Einstellungen unter KI) und verlassen den Rechner nicht.")
            : String(localized: "Die Anfragen gehen an \(provider) (gewählt in den Einstellungen unter KI), laufen über dein Abo und zählen zu deinem Kontingent. Was das Script mitschickt, geht an den Anbieter.")
        alert.addButton(withTitle: String(localized: "Erlauben"))
        alert.addButton(withTitle: String(localized: "Nicht erlauben"))
        NSApp.activate(ignoringOtherApps: true)
        let allowed = alert.runModal() == .alertFirstButtonReturn
        if allowed { setAI(true, for: script) }
        let waiting = pendingAI.removeValue(forKey: script) ?? []
        waiting.forEach { $0(allowed) }
    }
}
