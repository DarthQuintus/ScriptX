import AppKit
import ScriptXKit

/// Schlüsselbund in der App: Rückfrage bei fehlenden Schlüsseln und Eingabe-Dialog für die Einstellungen.
@MainActor
enum Secrets {
    /// In dieser Sitzung abgelehnte Rückfragen (Script/Schlüssel) – sonst fragte jedes Widget-Update erneut.
    private static var declined: Set<String> = []
    private static var pending: [String: [@Sendable (String?) -> Void]] = [:]

    /// Hängt die Rückfrage in ScriptXKit ein (einmal beim Start).
    static func install() {
        SecretPrompt.ask = { script, key, done in
            Task { @MainActor in Secrets.ask(script: script, key: key, done) }
        }
    }

    private static func ask(script: String, key: String, _ done: @escaping @Sendable (String?) -> Void) {
        if declined.contains(key) { done(nil); return }
        if pending[key] != nil { pending[key]?.append(done); return }
        pending[key] = [done]
        let name = script.isEmpty ? "ScriptX" : script
        let value = enterValue(
            title: String(localized: "„\(name)“ braucht den Schlüssel „\(key)“."),
            info: String(localized: "Auf iPhone und iPad liegt er im Schlüsselbund von Scriptable, der nicht mit dem Mac abgeglichen wird. Gib den Wert hier einmal ein – ScriptX sichert ihn im Schlüsselbund dieses Macs. Alle auf einmal: Einstellungen › Schlüsselbund › Vom iPad übertragen."))
        if value == nil { declined.insert(key) }
        let waiting = pending.removeValue(forKey: key) ?? []
        waiting.forEach { $0(value) }
    }

    /// Dialog mit verdecktem Eingabefeld; nil = abgebrochen.
    static func enterValue(title: String, info: String, button: String = String(localized: "Sichern")) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = info
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = String(localized: "Wert")
        alert.accessoryView = field
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: String(localized: "Abbrechen"))
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else { return nil }
        return field.stringValue
    }
}
