import AppKit
import ScriptXKit

/// „Nach Updates suchen“: nur auf Wunsch, aus den Einstellungen oder dem App-Menü.
@MainActor
final class Updates: ObservableObject {
    static let shared = Updates()

    enum State: Equatable {
        case idle
        case checking
        case upToDate(String)
        case available(UpdateChecker.Release)
        case failed(String)
    }

    @Published private(set) var state: State = .idle

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    func check() async {
        guard state != .checking else { return }
        state = .checking
        do {
            switch try await UpdateChecker.check(current: Self.currentVersion) {
            case .upToDate(let latest): state = .upToDate(latest)
            case .available(let release): state = .available(release)
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Aus dem App-Menü: Ergebnis als Dialog.
    func checkAndShow() {
        Task {
            await check()
            let alert = NSAlert()
            switch state {
            case .available(let r):
                alert.messageText = String(localized: "ScriptX \(r.version) ist verfügbar.")
                alert.informativeText = String(localized: "Du hast Version \(Self.currentVersion). Lade die neue Version und ersetze ScriptX im Ordner „Programme“ – deine Scripts und Einstellungen bleiben erhalten.")
                alert.addButton(withTitle: String(localized: "Herunterladen"))
                alert.addButton(withTitle: String(localized: "Was ist neu?"))
                alert.addButton(withTitle: String(localized: "Später"))
                NSApp.activate(ignoringOtherApps: true)
                switch alert.runModal() {
                case .alertFirstButtonReturn: NSWorkspace.shared.open(r.download)
                case .alertSecondButtonReturn: NSWorkspace.shared.open(r.page)
                default: break
                }
            case .upToDate:
                alert.messageText = String(localized: "ScriptX ist aktuell.")
                alert.informativeText = String(localized: "Version \(Self.currentVersion) ist die neueste.")
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            case .failed(let message):
                alert.alertStyle = .warning
                alert.messageText = String(localized: "Suche nach Updates fehlgeschlagen")
                alert.informativeText = message
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            case .idle, .checking:
                break
            }
        }
    }
}
