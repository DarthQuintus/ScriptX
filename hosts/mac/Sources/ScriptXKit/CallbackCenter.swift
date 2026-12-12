import AppKit
import Foundation
import ScriptXWidgetKit

/// Wartet auf den Rücksprung anderer Apps (x-callback-url). Nur die App kann das: Sie nimmt scriptx://-Adressen entgegen.
public final class CallbackCenter: @unchecked Sendable {
    public static let shared = CallbackCenter()

    /// Setzt die App beim Start; ohne sie (CLI) fehlt die Fähigkeit „callback“.
    public var isActive = false
    /// Öffnet die Adresse; in Tests ersetzt.
    var opener: @Sendable (URL) -> Bool = { NSWorkspace.shared.open($0) }

    private let lock = NSLock()
    private var pending: [String: @Sendable (Result<Any?, Error>) -> Void] = [:]

    init() {}

    func open(_ raw: String, done: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        let id = UUID().uuidString
        guard let url = Self.url(raw, id: id) else {
            done(.failure(WireError("invalid_params", "Ungültige URL: \(raw)")))
            return
        }
        lock.withLock { pending[id] = done }
        if !opener(url) {
            take(id)?(.failure(WireError("host_error", "Keine App kann diese Adresse öffnen: \(raw)")))
        }
    }

    /// Antwort einer anderen App; false, wenn niemand (mehr) darauf wartet.
    @discardableResult
    public func handle(id: String, status: String, parameters: [String: String]) -> Bool {
        guard let done = take(id) else { return false }
        switch status {
        case "success":
            done(.success(["parameters": parameters]))
        case "cancel":
            done(.failure(WireError("cancelled", "Abgebrochen")))
        default:
            let message = parameters["errorMessage"] ?? parameters["error-Message"] ?? "Die andere App meldet einen Fehler."
            done(.failure(WireError("host_error", raw: message)))
        }
        return true
    }

    private func take(_ id: String) -> (@Sendable (Result<Any?, Error>) -> Void)? {
        lock.withLock { pending.removeValue(forKey: id) }
    }

    /// Hängt die Rücksprung-Adressen an.
    static func url(_ raw: String, id: String) -> URL? {
        let back = ["success", "error", "cancel"].map { "x-\($0)=scriptx%3A%2F%2Fx-callback%2F\(id)%2F\($0)" }
        let sep = raw.contains("?") ? "&" : "?"
        return URL(string: raw + sep + (["x-source=ScriptX"] + back).joined(separator: "&"))
    }
}
