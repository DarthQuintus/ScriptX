import XCTest
@testable import ScriptXKit

/// Phase 2 im echten JSContext mit dem Mac-Host: Grundbefehle, Netz, Timer, Abbrechen.
final class Phase2Tests: XCTestCase {
    var dir: String!

    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "scriptx-p2-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: dir)
    }

    private func run(_ source: String, logs: LogCollector = LogCollector(), timeout: TimeInterval = 20) throws -> (RunResult, [String]) {
        let path = dir + "/T.js"
        try source.write(toFile: path, atomically: true, encoding: .utf8)
        let roots = ScriptXRoots(icloud: dir, local: dir + "/_local", cache: dir + "/_cache", temp: dir + "/_tmp")
        let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), onLog: logs.add)
        let r = e.runAndWait(path: path, timeout: timeout)
        return (r, logs.consoleTexts)
    }

    func testBasicsRunInJSContext() throws {
        let (r, logs) = try run("""
        const fm = FileManager.iCloud()
        const p = fm.joinPath(fm.documentsDirectory(), "daten/x.json")
        fm.createDirectory(fm.joinPath(fm.documentsDirectory(), "daten"), true)
        fm.writeString(p, JSON.stringify({ n: 1 }))
        fm.write(p + ".bin", Data.fromBase64String("AAEC"))
        console.log(JSON.parse(fm.readString(p)).n, fm.read(p + ".bin").getBytes().join(","), fm.listContents(fm.joinPath(fm.documentsDirectory(), "daten")).join(","))
        console.log(new Color("#ff8000").hex, Font.boldSystemFont(12).weight, new Rect(0, 0, 10, 4).midX)
        const df = new DateFormatter(); df.dateFormat = "yyyy-MM-dd"; df.locale = "de_DE"
        console.log(df.string(new Date(2026, 11, 9)), df.date("2026-12-09").getDate())
        Keychain.set("k", "v"); console.log(Keychain.get("k"), Keychain.contains("x"))
        console.log(Device.systemName(), Device.model(), typeof Device.name(), Device.locale().includes("_") || Device.locale().length === 2)
        console.log(UUID.string().length, URLScheme.forRunningScript())
        """)
        XCTAssertTrue(r.ok, r.errorMessage ?? "")
        XCTAssertEqual(logs, ["1 0,1,2 x.json,x.json.bin", "FF8000 bold 5", "2026-12-09 9", "v false",
                              "macOS Mac string true", "36 scriptx:///run/T"])
    }

    func testTimerWaitsForRealTimeAndRunWaitsForTimers() throws {
        let start = Date()
        let (r, logs) = try run("""
        let n = 0
        Timer.schedule(50, true, (t) => { n++; if (n === 3) { t.invalidate(); console.log("fertig", n) } })
        console.log("oben")
        """)
        XCTAssertTrue(r.ok, r.errorMessage ?? "")
        XCTAssertEqual(logs, ["oben", "fertig 3"])
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start), 0.15)
    }

    func testRequestFromFileURLAndNetworkError() throws {
        try #"{"a": [1, 2]}"#.write(toFile: dir + "/antwort.json", atomically: true, encoding: .utf8)
        let url = URL(fileURLWithPath: dir + "/antwort.json").absoluteString
        let collector = LogCollector()
        let (r, logs) = try run("""
        const req = new Request("\(url)")
        const j = await req.loadJSON()
        console.log(j.a.length, req.response.statusCode)
        try { await new Request("http://127.0.0.1:1/").load() } catch (e) { console.log(e.name, e.code) }
        try { await new Request("kein url").load() } catch (e) { console.log(e.code) }
        """, logs: collector)
        XCTAssertTrue(r.ok, r.errorMessage ?? "")
        XCTAssertEqual(logs, ["2 200", "HostError network", "invalid_params"])
        // Jede Anfrage steht auch als Netz-Zeile in der Konsole
        XCTAssertEqual(collector.levels.filter { $0 == .network }.count, 3)
    }

    func testStopCancelsRunningScript() throws {
        let path = dir + "/Endlos.js"
        try "Timer.schedule(20, true, () => {}); console.log('läuft')".write(toFile: path, atomically: true, encoding: .utf8)
        let roots = ScriptXRoots(icloud: dir, local: dir + "/_l", cache: dir + "/_c", temp: dir + "/_t")
        let logs = LogCollector()
        let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), onLog: logs.add)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { e.stop() }
        let r = e.runAndWait(path: path, timeout: 10)
        XCTAssertFalse(r.ok)
        XCTAssertTrue(r.wasCancelled, "\\(r)")
        XCTAssertEqual(logs.texts, ["läuft", "Script wurde abgebrochen."])
    }

    func testShortcutOutputAndComplete() throws {
        let (r, _) = try run("""
        Script.setShortcutOutput("Ergebnis")
        Timer.schedule(60000, false, () => {})
        Script.complete()
        """, timeout: 5)
        XCTAssertTrue(r.ok, r.errorMessage ?? "")
        XCTAssertEqual(r.shortcutOutput, "Ergebnis")
    }

    func testHostInfoHasDevice() throws {
        let roots = ScriptXRoots(icloud: dir, local: dir + "/_l", cache: dir + "/_c", temp: dir + "/_t")
        let info = try ScriptEngine(roots: roots, secrets: MemorySecretStore()).hostInfo()
        // ohne Oberfläche: kein ui/web; photos hängt vom Info.plist des laufenden Programms ab
        let caps = (info["capabilities"] as? [String] ?? []).filter { $0 != "photos" }
        XCTAssertEqual(caps, ["fs", "net", "secret", "clipboard", "images", "widgets", "ai", "tools", "mcp"])
        let device = info["device"] as? [String: Any]
        XCTAssertEqual(device?["systemName"] as? String, "macOS")
    }

    /// Echter Mac-Schlüsselbund – nur mit SCRIPTX_KEYCHAIN_TEST=1 (legt kurz einen Eintrag „ScriptX-Test“ an und löscht ihn).
    func testRealKeychainRoundTrip() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SCRIPTX_KEYCHAIN_TEST"] == "1", "nur mit SCRIPTX_KEYCHAIN_TEST=1")
        let store = KeychainSecretStore(service: "ScriptX-Test")
        let key = "test-" + UUID().uuidString
        defer { try? store.remove(key) }
        XCTAssertNil(try store.get(key))
        try store.set(key, "eins")
        try store.set(key, "zwei")
        XCTAssertEqual(try store.get(key), "zwei")
        try store.remove(key)
        XCTAssertNil(try store.get(key))
    }
}
