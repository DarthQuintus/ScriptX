import XCTest
@testable import ScriptXKit

/// Schlüsselbund: Rückfrage bei fehlendem Schlüssel und Übertragung vom iPad (Helfer-Script in JS ↔ Entschlüsseln in Swift).
final class KeychainTransferTests: XCTestCase {
    private var dir = ""

    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "sx-keys-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        SecretPrompt.ask = nil
        try? FileManager.default.removeItem(atPath: dir)
    }

    private func run(_ source: String, secrets: SecretStore = MemorySecretStore()) throws -> (RunResult, [String]) {
        let path = dir + "/T.js"
        try source.write(toFile: path, atomically: true, encoding: .utf8)
        let logs = LogCollector()
        let roots = ScriptXRoots(icloud: dir, local: dir + "/_l", cache: dir + "/_c", temp: dir + "/_t")
        let e = try ScriptEngine(roots: roots, secrets: secrets, onLog: logs.add)
        return (e.runAndWait(path: path, timeout: 60), logs.texts)
    }

    /// Helfer-Script ohne den Ablauf am Ende, damit ein Test seine Funktionen aufrufen kann.
    private var helperFunctions: String {
        let source = KeyTransfer.helperSource
        XCTAssertTrue(source.contains("function sxkEncrypt"), "KeyTransfer.js fehlt im Bündel")
        return "globalThis.__SXK_TEST = true;\n" + source
            .replacingOccurrences(of: "if (!globalThis.__SXK_TEST) await sxkMain();", with: "")
            .replacingOccurrences(of: "Script.complete();", with: "")
    }

    func testMissingKeyIsAskedForAndKept() throws {
        let store = MemorySecretStore()
        let asked = LogCollector()
        SecretPrompt.ask = { script, key, done in asked.add(LogEntry(level: .log, text: "\(script)/\(key)")); done("neu") }
        let (r1, logs1) = try run("console.log(Keychain.contains('k')); console.log(Keychain.get('k')); console.log(Keychain.get('k'))", secrets: store)
        XCTAssertTrue(r1.ok, "\(logs1)")
        XCTAssertEqual(logs1, ["false", "neu", "neu"])
        XCTAssertEqual(asked.texts, ["T/k"], "contains fragt nicht, das zweite get findet den Wert")
        XCTAssertEqual(try store.get("k"), "neu")

        SecretPrompt.ask = { _, _, done in done(nil) }
        let (_, logs2) = try run("try { Keychain.get('fehlt') } catch (e) { console.log(e.code) }")
        XCTAssertEqual(logs2, ["not_found"])
    }

    func testHelperFindsKeysInScripts() throws {
        try "const a = Keychain.get('api-key')\nif (!Keychain.contains(\"token\")) Keychain.set(`token`, 'x')\nKeychain.get(name)"
            .write(toFile: dir + "/Wetter.js", atomically: true, encoding: .utf8)
        let (r, logs) = try run(helperFunctions + "\nconst fm = FileManager.iCloud(); console.log(sxkKeysInScripts(fm, fm.documentsDirectory()).join(','))")
        XCTAssertTrue(r.ok, "\(logs)")
        XCTAssertEqual(logs, ["api-key,token"])
    }

    func testHelperFileDecryptsInSwift() throws {
        let (r, logs) = try run(helperFunctions + """

        console.log(Data.fromBytes(sxkSha256(Array.from(Data.fromString('abc').getBytes()))).toBase64String())
        const salt = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]
        const file = sxkEncrypt({ 'api-key': 'geheim ÄÖ 🔑', lang: 'x'.repeat(100) }, 'pässwort', salt, 1000)
        const fm = FileManager.iCloud()
        fm.writeString(fm.joinPath(fm.documentsDirectory(), SXK_FILE), JSON.stringify(file))
        console.log(sxkRandomSalt().length)
        """)
        XCTAssertTrue(r.ok, "\(logs)")
        XCTAssertEqual(logs, ["ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0=", "16"])

        XCTAssertEqual(KeyTransfer.fileState(in: dir), .ready)
        let bad = MemorySecretStore()
        XCTAssertThrowsError(try KeyTransfer.importFile(in: dir, password: "falsch", into: bad))
        XCTAssertNil(try bad.get("api-key"))
        XCTAssertEqual(KeyTransfer.fileState(in: dir), .ready, "bei falschem Passwort bleibt die Datei")

        let store = MemorySecretStore()
        XCTAssertEqual(try KeyTransfer.importFile(in: dir, password: "pässwort", into: store), ["api-key", "lang"])
        XCTAssertEqual(try store.get("api-key"), "geheim ÄÖ 🔑")
        XCTAssertEqual(try store.get("lang"), String(repeating: "x", count: 100))
        XCTAssertEqual(KeyTransfer.fileState(in: dir), .missing, "nach dem Einlesen ist die Datei gelöscht")
    }

    func testTamperedFileIsRefused() throws {
        _ = try run(helperFunctions + """

        const fm = FileManager.iCloud()
        const file = sxkEncrypt({ k: 'v' }, 'passwort', [9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9], 1000)
        file.data = Data.fromBytes(Data.fromBase64String(file.data).getBytes().map((b, i) => i === 0 ? b ^ 1 : b)).toBase64String()
        fm.writeString(fm.joinPath(fm.documentsDirectory(), SXK_FILE), JSON.stringify(file))
        """)
        XCTAssertThrowsError(try KeyTransfer.importFile(in: dir, password: "passwort", into: MemorySecretStore()))
    }
}
