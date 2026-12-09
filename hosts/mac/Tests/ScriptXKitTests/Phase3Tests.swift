import AppKit
import XCTest
@testable import ScriptXKit

/// Oberfläche für Tests: antwortet ohne Fenster, kann Ereignisse an den Kern schicken.
final class FakeUIHost: UIHost, @unchecked Sendable {
    let emit: HostEventSink
    var calls: [(String, [String: Any])] = []
    var answers: [String: Any] = [:]
    private let lock = NSLock()

    init(emit: @escaping HostEventSink) { self.emit = emit }

    func call(_ name: String, _ params: [String: Any], done: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        lock.withLock { calls.append((name, params)) }
        if name == "ui.table", let id = params["id"] as? String {
            // Auswahl der zweiten Zeile, danach schließen
            emit("ui.tableSelect", ["id": id, "row": 1, "cell": NSNull()])
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { done(.success(nil)) }
            return
        }
        let answer = UncheckedBox(value: answers[name])
        done(.success(answer.value))
    }

    func callSync(_ name: String, _ params: [String: Any]) throws -> Any? {
        lock.withLock { calls.append((name, params)) }
        return nil
    }

    func closeAll() {}
}

final class Phase3Tests: XCTestCase {
    var dir: String!

    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "scriptx-p3-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: dir)
    }

    private var roots: ScriptXRoots {
        ScriptXRoots(icloud: dir, local: dir + "/_local", cache: dir + "/_cache", temp: dir + "/_tmp")
    }

    private func write(_ source: String) throws -> String {
        let path = dir + "/T.js"
        try source.write(toFile: path, atomically: true, encoding: .utf8)
        return path
    }

    /// PNG mit gegebener Größe (rot).
    private func png(width: Int, height: Int) throws -> Data {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try ImageHost.encode(ctx.makeImage()!, format: "png", quality: 1)
    }

    func testImagesInJSContext() throws {
        try png(width: 40, height: 30).write(to: URL(fileURLWithPath: dir + "/b.png"))
        let logs = LogCollector()
        let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), onLog: logs.add)
        let r = e.runAndWait(path: try write("""
        const fm = FileManager.iCloud()
        const img = fm.readImage(fm.joinPath(fm.documentsDirectory(), "b.png"))
        const jpg = Data.fromJPEG(img)
        console.log(img.size.width, img.size.height, jpg.getBytes()[0], Image.fromData(jpg).size.width)
        console.log(Image.fromData(Data.fromString("kein Bild")))
        fm.writeImage(fm.joinPath(fm.documentsDirectory(), "k.jpg"), img)
        try { await new Alert().presentAlert() } catch (e) { console.log(e.name) }
        """), timeout: 20)
        XCTAssertTrue(r.ok, r.errorMessage ?? "")
        XCTAssertEqual(logs.texts, ["40 30 255 40", "null", "UnsupportedError"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir + "/k.jpg"))
    }

    func testUIHostCallsAndEvents() throws {
        let box = FakeBox()
        let logs = LogCollector()
        let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), ui: { emit in
            let f = FakeUIHost(emit: emit)
            f.answers["ui.alert"] = ["index": 1, "texts": ["Ida"]]
            box.host = f
            return f
        }, onLog: logs.add)
        let r = e.runAndWait(path: try write("""
        const a = new Alert(); a.addAction("A"); a.addAction("B"); a.addTextField("Name")
        console.log(await a.presentAlert(), a.textFieldValue(0))
        const t = new UITable()
        for (const n of ["eins", "zwei"]) { const row = new UITableRow(); row.addText(n); row.onSelect = (i) => console.log("gewählt", i, n); t.addRow(row) }
        await t.present()
        console.log("Tabelle zu")
        """), timeout: 20)
        XCTAssertTrue(r.ok, r.errorMessage ?? "")
        XCTAssertEqual(logs.texts, ["1 Ida", "gewählt 1 zwei", "Tabelle zu"])
        XCTAssertEqual(box.host?.calls.map(\.0), ["ui.alert", "ui.table"])
    }

    /// Echte WKWebView: laden, evaluateJavaScript mit und ohne completion, shouldAllowRequest.
    /// Läuft über die Haupt-Runloop, weil WebKit sie braucht.
    @MainActor
    func testWebViewWithWebKit() throws {
        _ = NSApplication.shared
        let logs = LogCollector()
        let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), ui: MacUIHost.factory, onLog: logs.add)
        let path = try write("""
        const wv = new WebView()
        wv.shouldAllowRequest = (req) => { if (req.url.startsWith("app://")) { console.log("abgefangen", req.url); return false } return true }
        await wv.loadHTML("<html><head><title>T</title></head><body><p id='p'>Hallo</p></body></html>")
        console.log(await wv.evaluateJavaScript("document.getElementById('p').textContent + ' ' + (6 * 7)"))
        console.log(await wv.evaluateJavaScript("var g = 5; setTimeout(() => completion({n: g + 1}), 10); null", true))
        console.log(await wv.evaluateJavaScript("g"))
        await wv.evaluateJavaScript("location.href = 'app://klick?x=1'")
        await new Promise((r) => Timer.schedule(300, false, r))
        try { await wv.evaluateJavaScript("gibtsnicht()") } catch (e) { console.log("Fehler", e.message.includes("gibtsnicht")) }
        console.log((await wv.getHTML()).includes("Hallo"))
        """)
        let box = ResultHolder()
        e.run(path: path) { r in box.set(r) }
        let deadline = Date().addingTimeInterval(30)
        while box.get() == nil && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        let r = try XCTUnwrap(box.get(), "Zeitüberschreitung; Konsole: \(logs.texts)")
        XCTAssertTrue(r.ok, r.errorMessage ?? "")
        XCTAssertEqual(logs.texts, ["Hallo 42", "{\n  \"n\": 6\n}", "5", "abgefangen app://klick?x=1", "Fehler true", "true"])
    }
}

private final class FakeBox: @unchecked Sendable {
    var host: FakeUIHost?
}

private final class ResultHolder: @unchecked Sendable {
    private var value: RunResult?
    private let lock = NSLock()
    func set(_ r: RunResult) { lock.withLock { value = r } }
    func get() -> RunResult? { lock.withLock { value } }
}
