import Foundation
import Security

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

    func remove(_ key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Self.error(status, "löschen") }
    }

    private static func error(_ status: OSStatus, _ action: String) -> WireError {
        let text = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
        if status == errSecUserCanceled || status == errSecAuthFailed {
            return WireError("cancelled", "Zugriff auf den Schlüsselbund verweigert: \(text)")
        }
        return WireError("host_error", "Schlüsselbund-Eintrag konnte nicht \(action) werden: \(text)")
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
