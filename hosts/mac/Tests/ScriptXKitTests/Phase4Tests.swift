import AppKit
import XCTest
@testable import ScriptXKit
import ScriptXWidgetKit

/// Phase 4: DrawContext/SFSymbol mit CoreGraphics, Widget-Baum im Lauf-Ergebnis, Ablage und Updater.
final class Phase4Tests: XCTestCase {
    var dir: String!

    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "scriptx-p4-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: dir)
    }

    private var roots: ScriptXRoots {
        ScriptXRoots(icloud: dir, local: dir + "/_local", cache: dir + "/_cache", temp: dir + "/_tmp")
    }

    @discardableResult
    private func write(_ source: String, name: String = "T") throws -> String {
        let path = dir + "/\(name).js"
        try source.write(toFile: path, atomically: true, encoding: .utf8)
        return path
    }

    /// RGBA eines Pixels (Ursprung oben links).
    private func pixel(_ png: Data, _ x: Int, _ y: Int) throws -> [Int] {
        // Rohwerte ohne Farbraum-Umrechnung (die PNGs sind sRGB)
        let rep = try XCTUnwrap(NSBitmapImageRep(data: png))
        var v = [Int](repeating: 0, count: max(4, rep.samplesPerPixel))
        rep.getPixel(&v, atX: x, y: y)
        return rep.samplesPerPixel >= 4 ? Array(v[0..<4]) : [v[0], v[1], v[2], 255]
    }

    func testDrawContextDrawsWithTopLeftOrigin() throws {
        let logs = LogCollector()
        let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), onLog: logs.add)
        let r = e.runAndWait(path: try write("""
        const ctx = new DrawContext()
        ctx.size = new Size(20, 10)
        ctx.respectScreenScale = false
        ctx.opaque = false
        ctx.setFillColor(new Color("#ff0000"))
        ctx.fillRect(new Rect(0, 0, 10, 5))           // oben links rot
        const p = new Path()
        p.addRoundedRect(new Rect(10, 5, 10, 5), 1, 1)
        ctx.addPath(p); ctx.setFillColor(new Color("#0000ff")); ctx.fillPath()   // unten rechts blau
        ctx.setTextColor(Color.white()); ctx.setFont(Font.boldSystemFont(4)); ctx.drawTextInRect("x", new Rect(0, 5, 10, 5))
        const img = ctx.getImage()
        console.log(img.size.width, img.size.height)
        const fm = FileManager.iCloud()
        fm.write(fm.joinPath(fm.documentsDirectory(), "d.png"), Data.fromPNG(img))
        // Bild in ein zweites Bild zeichnen (Ausrichtung bleibt erhalten)
        const b = new DrawContext(); b.size = new Size(20, 10); b.respectScreenScale = false
        b.drawImageInRect(img, new Rect(0, 0, 20, 10))
        fm.write(fm.joinPath(fm.documentsDirectory(), "e.png"), Data.fromPNG(b.getImage()))
        """), timeout: 20)
        XCTAssertTrue(r.ok, r.errorMessage ?? "")
        XCTAssertEqual(logs.texts, ["20 10"])
        for name in ["d.png", "e.png"] {
            let png = try Data(contentsOf: URL(fileURLWithPath: dir + "/" + name))
            XCTAssertEqual(try pixel(png, 1, 1), [255, 0, 0, 255], name)
            XCTAssertEqual(try pixel(png, 18, 8), [0, 0, 255, 255], name)
            if name == "d.png" { XCTAssertEqual(try pixel(png, 18, 1)[3], 0, "durchsichtig") }
        }
    }

    func testDrawContextRespectsScreenScaleAndOpaque() throws {
        let logs = LogCollector()
        let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), onLog: logs.add)
        let r = e.runAndWait(path: try write("""
        const ctx = new DrawContext()
        ctx.size = new Size(10, 10)
        const img = ctx.getImage()
        const fm = FileManager.iCloud()
        fm.write(fm.joinPath(fm.documentsDirectory(), "s.png"), Data.fromPNG(img))
        console.log(img.size.width, Device.screenScale())
        """), timeout: 20)
        XCTAssertTrue(r.ok, r.errorMessage ?? "")
        let scale = Int(Double(logs.texts.first?.split(separator: " ").last ?? "1") ?? 1)
        let rep = try XCTUnwrap(NSBitmapImageRep(data: try Data(contentsOf: URL(fileURLWithPath: dir + "/s.png"))))
        XCTAssertEqual(rep.pixelsWide, 10 * scale)
        XCTAssertEqual(logs.texts.first?.hasPrefix("10 "), true, "size in Punkten")
        XCTAssertEqual(try pixel(try Data(contentsOf: URL(fileURLWithPath: dir + "/s.png")), 0, 0), [0, 0, 0, 255], "undurchsichtig = schwarz")
    }

    func testSFSymbol() throws {
        let logs = LogCollector()
        let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), onLog: logs.add)
        let r = e.runAndWait(path: try write("""
        const s = SFSymbol.named("star.fill"); s.applyFont(Font.systemFont(30))
        const img = s.image
        console.log(img.size.width > 20, img.size.height > 20, SFSymbol.named("gibt.es.sicher.nicht").image)
        """), timeout: 20)
        XCTAssertTrue(r.ok, r.errorMessage ?? "")
        XCTAssertEqual(logs.texts, ["true true null"])
    }

    func testWidgetTreeInRunResult() throws {
        let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore())
        let r = e.runAndWait(path: try write("""
        const w = new ListWidget()
        w.backgroundColor = Color.dynamic(Color.white(), Color.black())
        const t = w.addText(config.widgetFamily + " " + args.widgetParameter)
        t.font = Font.boldSystemFont(12)
        const s = w.addStack(); s.layoutVertically(); s.addSpacer(4); s.addDate(new Date(0)).applyTimeStyle()
        w.refreshAfterDate = new Date(Date.now() + 3600000)
        Script.setWidget(w)
        Script.complete()
        """), options: RunOptions(widgetParameter: "P", widgetFamily: "small"), timeout: 20)
        XCTAssertTrue(r.ok, r.errorMessage ?? "")
        let tree = try WidgetTree.decode(Data(try XCTUnwrap(r.widgetJSON).utf8))
        XCTAssertEqual(tree.children.count, 2)
        guard case .text(let t) = tree.children[0] else { return XCTFail("Text erwartet") }
        XCTAssertEqual(t.text, "small P")
        XCTAssertEqual(t.font?.weight, "bold")
        guard case .stack(let s) = tree.children[1] else { return XCTFail("Stack erwartet") }
        XCTAssertTrue(s.isVertical)
        XCTAssertEqual(s.children?.count, 2)
        XCTAssertNotNil(tree.refreshAfter)
        XCTAssertEqual(tree.backgroundColor?.dark.red, 0)
        XCTAssertEqual(tree.backgroundColor?.light.red, 1)
    }

    func testWidgetPresentGoesToUIHost() throws {
        let box = UIBox()
        let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), ui: { emit in
            let f = FakeUIHost(emit: emit)
            box.host = f
            return f
        })
        let r = e.runAndWait(path: try write("""
        const w = new ListWidget(); w.addText("x"); await w.presentLarge()
        """), timeout: 20)
        XCTAssertTrue(r.ok, r.errorMessage ?? "")
        XCTAssertEqual(box.host?.calls.map(\.0), ["widget.present"])
        XCTAssertEqual(box.host?.calls.first?.1["family"] as? String, "large")
    }

    func testWidgetUpdaterStoresSnapshots() throws {
        let store = WidgetStore(directory: URL(fileURLWithPath: dir + "/_widgets"))
        let updater = WidgetUpdater(roots: roots, store: store)
        try write("""
        const w = new ListWidget(); w.addText(args.widgetParameter || "ohne")
        w.refreshAfterDate = new Date(Date.now() + 2 * 3600000)
        Script.setWidget(w)
        """, name: "Gut")
        try write(#"console.log("kein Widget")"#, name: "Leer")
        try write(#"throw new Error("kaputt")"#, name: "Kaputt")
        let now = Date()

        let ok = updater.update(WidgetRequest(script: "Gut", parameter: "P", family: "medium"), now: now)
        XCTAssertNil(ok.error)
        XCTAssertNotNil(ok.decodedTree())
        XCTAssertGreaterThan(ok.nextUpdate.timeIntervalSince(now), 3600, "refreshAfterDate übernommen")
        let loaded = try XCTUnwrap(store.snapshot(script: "Gut", parameter: "P", family: "medium"))
        guard case .text(let t) = try XCTUnwrap(loaded.decodedTree()).children.first else { return XCTFail("Text erwartet") }
        XCTAssertEqual(t.text, "P")
        XCTAssertNil(store.snapshot(script: "Gut", parameter: nil, family: "medium"), "Parameter gehört zum Schlüssel")

        XCTAssertEqual(updater.update(WidgetRequest(script: "Leer", parameter: nil, family: "small"), now: now).error,
                       "Das Script hat kein Widget gesetzt (Script.setWidget).")
        let bad = updater.update(WidgetRequest(script: "Kaputt", parameter: "", family: "small"), now: now)
        XCTAssertTrue(bad.error?.contains("kaputt") == true, bad.error ?? "")
        XCTAssertNil(bad.parameter, "leerer Parameter = keiner")
        XCTAssertGreaterThanOrEqual(bad.nextUpdate.timeIntervalSince(now), WidgetUpdater.minimumInterval)
        XCTAssertTrue(updater.update(WidgetRequest(script: "Fehlt", parameter: nil, family: "small")).error?.contains("nicht gefunden") == true)

        updater.publishScripts([])
        XCTAssertEqual(store.scripts(), [])
    }

    @MainActor
    func testWidgetRendersToPNG() throws {
        let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore())
        let r = e.runAndWait(path: try write("""
        const w = new ListWidget()
        const g = new LinearGradient(); g.colors = [Color.red(), Color.blue()]; g.locations = [0, 1]
        w.backgroundGradient = g
        w.addText("Hallo").font = Font.boldRoundedSystemFont(30)
        const s = w.addStack(); s.addImage(SFSymbol.named("star.fill").image).tintColor = Color.yellow()
        Script.setWidget(w)
        """), timeout: 20)
        XCTAssertTrue(r.ok, r.errorMessage ?? "")
        let tree = try WidgetTree.decode(Data(try XCTUnwrap(r.widgetJSON).utf8))
        let png = try XCTUnwrap(WidgetImageExport.png(tree: tree, family: .small, dark: false, scale: 1))
        let rep = try XCTUnwrap(NSBitmapImageRep(data: png))
        XCTAssertEqual(rep.pixelsWide, 170 + 40)
        // Mitte oben: Verlauf beginnt rot
        let top = try pixel(png, 105, 25)
        XCTAssertGreaterThan(top[0], 200)
        XCTAssertLessThan(top[2], 80)
    }

    func testWidgetRequestsFromExtension() throws {
        let store = WidgetStore(directory: URL(fileURLWithPath: dir + "/_widgets"))
        let now = Date()
        try store.recordRequest(script: "Countdown", parameter: "24.12.;X", family: "small", now: now)
        try store.recordRequest(script: "Countdown", parameter: "24.12.;X", family: "small", now: now) // überschreibt
        try store.recordRequest(script: "Alt", parameter: nil, family: "medium", now: now.addingTimeInterval(-4 * 3600))
        let list = store.requests(now: now)
        XCTAssertEqual(list.map(\.script), ["Countdown"], "doppelt gemeldet = einmal, veraltet = weg")
        XCTAssertEqual(list.first?.parameter, "24.12.;X")
    }

    func testMessageTree() throws {
        let t = WidgetTree.message("Titel", detail: "Zeile \"2\"")
        XCTAssertEqual(t.children.count, 2)
    }
}

private final class UIBox: @unchecked Sendable {
    var host: FakeUIHost?
}
