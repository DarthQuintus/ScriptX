import CommonCrypto
import CryptoKit
import Foundation

/// Schlüssel einmalig vom iPad übernehmen: Das Helfer-Script (KeyTransfer.js, läuft in Scriptable) legt die Werte verschlüsselt
/// als Datei in den Scriptable-Ordner; ScriptX entschlüsselt sie mit dem Passwort, legt sie im Schlüsselbund ab und löscht die Datei.
public enum KeyTransfer {
    public static let fileName = "ScriptX-Schluessel.sxkeys"
    public static let helperName = "ScriptX Schlüssel"

    public enum FileState: Equatable, Sendable {
        case missing
        /// liegt noch nur in iCloud; das Laden ist angestoßen
        case downloading
        case ready
    }

    public struct TransferError: LocalizedError {
        public let message: String
        public var errorDescription: String? { message }
    }

    public static var helperSource: String {
        guard let url = Bundle.module.url(forResource: "KeyTransfer", withExtension: "js"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text
    }

    public static func helperPath(in folder: String) -> String { folder + "/" + helperName + ".js" }
    public static func filePath(in folder: String) -> String { folder + "/" + fileName }

    /// Legt das Helfer-Script in den Ordner (überschreibt eine ältere Fassung).
    @discardableResult
    public static func installHelper(in folder: String) throws -> String {
        let path = helperPath(in: folder)
        try helperSource.write(toFile: path, atomically: true, encoding: .utf8)
        return path
    }

    /// Liegt die Datei vom iPad schon da? Stößt bei Bedarf das Laden aus iCloud an.
    public static func fileState(in folder: String) -> FileState {
        let fm = FileManager.default
        if fm.fileExists(atPath: filePath(in: folder)) { return .ready }
        if fm.fileExists(atPath: folder + "/." + fileName + ".icloud") {
            try? fm.startDownloadingUbiquitousItem(at: URL(fileURLWithPath: filePath(in: folder)))
            return .downloading
        }
        return .missing
    }

    /// Entschlüsselt, legt die Schlüssel im Schlüsselbund ab und löscht die Datei. Liefert die Namen.
    public static func importFile(in folder: String, password: String) throws -> [String] {
        try importFile(in: folder, password: password, into: KeychainSecretStore())
    }

    static func importFile(in folder: String, password: String, into store: SecretStore) throws -> [String] {
        let path = filePath(in: folder)
        guard let data = FileManager.default.contents(atPath: path) else {
            throw TransferError(message: String(localized: "Die Datei vom iPad ist noch nicht da.", bundle: .module))
        }
        let values = try decrypt(data, password: password)
        for (key, value) in values { try store.set(key, value) }
        try? FileManager.default.removeItem(atPath: path)
        return values.keys.sorted()
    }

    static func decrypt(_ file: Data, password: String) throws -> [String: String] {
        let unreadable = TransferError(message: String(localized: "Die Datei ist keine Schlüssel-Datei von ScriptX.", bundle: .module))
        guard let json = (try? JSONSerialization.jsonObject(with: file)) as? [String: Any],
              json["format"] as? String == "scriptx-keys", json["version"] as? Int == 1, json["kdf"] as? String == "pbkdf2-sha256",
              let iterations = json["iterations"] as? Int, (1000...10_000_000).contains(iterations),
              let salt = (json["salt"] as? String).flatMap({ Data(base64Encoded: $0) }), !salt.isEmpty,
              let cipher = (json["data"] as? String).flatMap({ Data(base64Encoded: $0) }),
              let mac = (json["mac"] as? String).flatMap({ Data(base64Encoded: $0) }) else { throw unreadable }
        let keys = pbkdf2(password: password, salt: salt, iterations: iterations, length: 64)
        let encKey = SymmetricKey(data: keys.prefix(32)), macKey = SymmetricKey(data: keys.suffix(32))
        guard HMAC<SHA256>.isValidAuthenticationCode(mac, authenticating: salt + cipher, using: macKey) else {
            throw TransferError(message: String(localized: "Falsches Passwort – oder die Datei ist beschädigt.", bundle: .module))
        }
        var plain = Data(capacity: cipher.count)
        var counter: UInt32 = 0
        var offset = 0
        while offset < cipher.count {
            let stream = Data(HMAC<SHA256>.authenticationCode(for: salt + withUnsafeBytes(of: counter.bigEndian) { Data($0) }, using: encKey))
            for (i, byte) in cipher[cipher.startIndex + offset ..< cipher.startIndex + min(offset + 32, cipher.count)].enumerated() {
                plain.append(byte ^ stream[i])
            }
            offset += 32
            counter += 1
        }
        guard let values = (try? JSONSerialization.jsonObject(with: plain)) as? [String: String] else { throw unreadable }
        return values
    }

    static func pbkdf2(password: String, salt: Data, iterations: Int, length: Int) -> Data {
        var out = Data(count: length)
        let pw = Array(password.utf8)
        _ = out.withUnsafeMutableBytes { o in
            salt.withUnsafeBytes { s in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pw.map { CChar(bitPattern: $0) }, pw.count,
                                     s.bindMemory(to: UInt8.self).baseAddress, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                     UInt32(iterations), o.bindMemory(to: UInt8.self).baseAddress, length)
            }
        }
        return out
    }
}
