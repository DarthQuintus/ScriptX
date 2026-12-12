import CoreGraphics
import XCTest
@testable import ScriptXKit

/// Übersicht der App: Galerie und Kachelfarben.
final class OverviewTests: XCTestCase {
    func testGalerieLesen() throws {
        let list = Gallery.parse("""
        # Awesome Scriptable
        [<img src="https://example.org/logo.png" width="100">](https://scriptable.app/)
        ## Contents
        - [Art](#art)
          - [Articles](#articles)
        ## Art
        - [Zeichnen](https://github.com/jemand/zeichnen) - Malt ein [Bild](https://example.org) – hübsch.

          <img src="https://example.org/a.png" width="400"/>
          <img src="https://example.org/b.png" width="400"/>

        - [Ohne Bild](https://gist.github.com/wer/123) -  Text.
        ## Related
        ### Articles
        - [Artikel](https://example.org/x) - Lesen.
        """)
        XCTAssertEqual(list.map(\.name), ["Art", "Articles"])
        let art = try XCTUnwrap(list.first).items
        XCTAssertEqual(art.map(\.title), ["Zeichnen", "Ohne Bild"])
        XCTAssertEqual(art[0].summary, "Malt ein Bild – hübsch.")
        XCTAssertEqual(art[0].image?.absoluteString, "https://example.org/a.png")
        XCTAssertEqual(art.map(\.author), ["jemand", "wer"])
        XCTAssertNil(art[1].image)
        XCTAssertEqual(art[1].summary, "Text.")
        XCTAssertNil(list[1].items[0].author)
        XCTAssertEqual(Gallery.parse("kein Inhalt"), [])
        // Windows-Zeilenenden
        XCTAssertEqual(Gallery.parse("## A\r\n- [x](https://example.org) - y\r\n").first?.items.first?.summary, "y")
    }

    func testScriptablesSeiteLesen() throws {
        func card(_ title: String, _ url: String, _ category: String) -> String {
            """
            <div class="row card-body"><a href="\(url)" target="_blank"
               onclick="x">
            <img class="img-fluid"
                 src="/assets/images/a_light.png"
                 alt="x"></a>
            <a href="\(url)"><h4 class="card-title font-weight-normal">\(title)</h4></a>
            <ul class="list"><li>Zeigt <b>Preise</b> &amp; mehr</li>
            <li>Zweitens</li></ul>
            <a href="/widget/x">x</a> | <a href="/category/x"><span class="badge badge-pill category-red">\(category)</span></a>
            <a href="https://scriptdu.de/?name=x"></a></div>
            """
        }
        let nav = "<a href=\"/category/Auto\"><span class=\"category-cranberry\">Auto</span></a>"
        let a = card("Tanken &amp; Co", "https://github.com/A/Tanken", "Auto")
        let list = GallerySource.scriptables.parse(nav + a + card("Wolken", "https://gist.github.com/b/1", "Wetter") + a + card("Neu", "https://example.org", "Garten"))
        XCTAssertEqual(list.map(\.name), ["Cars", "Weather", "Garten"])
        XCTAssertEqual(list[0].items.count, 1) // doppelt gelieferte Einträge zählen einmal
        let item = list[0].items[0]
        XCTAssertEqual(item.title, "Tanken & Co")
        XCTAssertEqual(item.summary, "Zeigt Preise & mehr · Zweitens")
        XCTAssertEqual(item.image?.absoluteString, "https://www.scriptables.de/assets/images/a_light.png")
        XCTAssertEqual(GallerySource.scriptables.parse("<html></html>"), [])

        let other = Gallery.parse("## Cars\n- [T](https://github.com/a/tanken/) - Englisch\n- [Zwei](https://github.com/c/d) - x\n## Art\n- [Bild](https://github.com/e/f) - x")
        let merged = Gallery.merge([list, other])
        XCTAssertEqual(merged.map(\.name), ["Cars", "Weather", "Garten", "Art"])
        XCTAssertEqual(merged[0].items.map(\.title), ["Tanken & Co", "Zwei"])
    }

    private func image(_ draw: (CGContext) -> Void) -> CGImage {
        let c = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(c)
        return c.makeImage()!
    }

    private func fill(_ c: CGContext, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ rect: CGRect) {
        c.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1))
        c.fill(rect)
    }

    private func components(_ hex: String) -> [Int] {
        let v = Int(hex.dropFirst(), radix: 16)!
        return [v >> 16, (v >> 8) & 255, v & 255]
    }

    func testFarbeAusSymbol() throws {
        let all = CGRect(x: 0, y: 0, width: 64, height: 64)
        // Blaues Symbol mit weißem Zeichen → Blau, obwohl Weiß viel Fläche hat.
        let blue = components(try XCTUnwrap(TileColor.dominant(in: image {
            self.fill($0, 1, 1, 1, all)
            self.fill($0, 0.1, 0.4, 0.9, CGRect(x: 0, y: 0, width: 64, height: 24))
        })))
        XCTAssertGreaterThan(blue[2], blue[0] + 80)
        XCTAssertGreaterThan(blue[2], blue[1] + 40)
        // Helles Gelb wird dunkler, bleibt aber gelb.
        let yellow = try XCTUnwrap(TileColor.dominant(in: image { self.fill($0, 1, 0.95, 0.3, all) }))
        XCTAssertFalse(TileColor.needsDarkText(yellow))
        XCTAssertGreaterThan(components(yellow)[0], components(yellow)[2] + 60)
        // Rot liegt an beiden Enden des Farbkreises.
        let red = components(try XCTUnwrap(TileColor.dominant(in: image { self.fill($0, 0.9, 0.1, 0.12, all) })))
        XCTAssertEqual(red[0], 230, accuracy: 4)
        XCTAssertLessThan(red[2], 60)
        // Schwarzweiß → Grau, leer → nichts.
        let gray = components(try XCTUnwrap(TileColor.dominant(in: image { self.fill($0, 0, 0, 0, all) })))
        XCTAssertEqual(Set(gray).count, 1)
        XCTAssertNil(TileColor.dominant(in: image { _ in }))
    }

    func testSchriftfarbe() {
        XCTAssertTrue(TileColor.needsDarkText("#FFFFFF"))
        XCTAssertFalse(TileColor.needsDarkText("#5A50E0"))
    }
}
