import Foundation
import Security

/// Rückfrage, wenn ein Script einen Schlüssel liest, den es auf diesem Mac noch nicht gibt.
public enum SecretPrompt {
    /// Setzt die App; nil = keine Rückfrage (CLI). `done` genau einmal mit dem eingegebenen Wert oder nil.
    public nonisolated(unsafe) static var ask: (@Sendable (_ script: String, _ key: String, _ done: @escaping @Sendable (String?) -> Void) -> Void)?

    /// Blockiert den Script-Lauf bis zur Antwort (Keychain.get ist synchron). Nie auf dem Haupt-Thread.
    static func request(script: String, key: String) -> String? {
        guard let ask, !Thread.isMainThread else { return nil }
        let box = SecretBox()
        let done = DispatchSemaphore(value: 0)
        ask(script, key) { value in box.value = value; done.signal() }
        done.wait()
        return box.value
    }
}

private final class SecretBox: @unchecked Sendable { var value: String? }

/// Schlüsselbund von ScriptX für die App (Einstellungen, Übertragung vom iPad).
public enum ScriptXKeychain {
    public static func keys() throws -> [String] { try KeychainSecretStore().keys() }
    public static func get(_ key: String) throws -> String? { try KeychainSecretStore().get(key) }
    public static func set(_ key: String, _ value: String) throws { try KeychainSecretStore().set(key, value) }
    public static func remove(_ key: String) throws { try KeychainSecretStore().remove(key) }
}

/// secret.* der Host-Schnittstelle (Scriptable: Keychain).
protocol SecretStore: Sendable {
    func get(_ key: String) throws -> String?
    func set(_ key: String, _ value: String) throws
    func remove(_ key: String) throws
}

/// Mac-Schlüsselbund (Anmelde-Schlüsselbund), Einträge als „Generisches Passwort“ mit Dienst „ScriptX“.
/// Hinweis: Ohne Zertifikat (ad hoc signiert, siehe README) fragt macOS nach jedem Neubau einmal, ob ScriptX den Eintrag lesen darf.
struct KeychainSecretStore: SecretStore {
    var service = "ScriptX"

    private func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: key]
    }

    func get(_ key: String) throws -> String? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = out as? Data else { throw Self.error(status, "lesen") }
        return String(decoding: data, as: UTF8.self)
    }

    func set(_ key: String, _ value: String) throws {
        let data = Data(value.utf8)
        let status = SecItemUpdate(query(key) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = query(key)
            q[kSecValueData as String] = data
            q[kSecAttrLabel as String] = "ScriptX: \(key)"
            let add = SecItemAdd(q as CFDictionary, nil)
            guard add == errSecSuccess else { throw Self.error(add, "speichern") }
        } else if status != errSecSuccess {
            throw Self.error(status, "speichern")
        }
    }

    /// Namen aller Einträge (ohne Werte zu lesen – dabei fragt macOS nicht nach).
    func keys() throws -> [String] {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitAll]
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let items = out as? [[String: Any]] else { throw Self.error(status, "lesen") }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }.sorted()
    }

    func remove(_ key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Self.error(status, "löschen") }
    }

    private static func error(_ status: OSStatus, _ action: String) -> WireError {
        let text = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
        if status == errSecUserCanceled || status == errSecAuthFailed {
            return WireError("cancelled", "Zugriff auf den Schlüsselbund verweigert: \(text)")
        }
        switch action {
        case "lesen": return WireError("host_error", "Schlüsselbund-Eintrag konnte nicht gelesen werden: \(text)")
        case "speichern": return WireError("host_error", "Schlüsselbund-Eintrag konnte nicht gespeichert werden: \(text)")
        default: return WireError("host_error", "Schlüsselbund-Eintrag konnte nicht gelöscht werden: \(text)")
        }
    }
}

/// Für Tests: Schlüsselbund im Speicher.
final class MemorySecretStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]

    func get(_ key: String) throws -> String? { lock.lock(); defer { lock.unlock() }; return values[key] }
    func set(_ key: String, _ value: String) throws { lock.lock(); values[key] = value; lock.unlock() }
    func remove(_ key: String) throws { lock.lock(); values[key] = nil; lock.unlock() }
}
