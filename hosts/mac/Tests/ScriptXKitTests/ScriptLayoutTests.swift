import XCTest
@testable import ScriptXKit

/// Eigene Anordnung der Übersicht: Abschnitte und Reihenfolge.
final class ScriptLayoutTests: XCTestCase {
    func testNeueScriptsUndFehlende() {
        var layout = ScriptLayout(loose: ["B", "Weg"], sections: [.init(title: "Widgets", scripts: ["C", "Weg2"])])
        let shown = layout.arranged(["A", "B", "C", "D"])
        XCTAssertEqual(shown.loose, ["B", "A", "D"])
        XCTAssertEqual(shown.sections[0].scripts, ["C"])
        // Gespeichert bleiben auch fehlende Scripts (z. B. noch nicht aus iCloud geladen).
        XCTAssertEqual(layout.loose, ["B", "Weg"])
        // Doppelte Einträge zeigen nur einmal.
        layout.sections[0].scripts.append("B")
        XCTAssertEqual(layout.arranged(["B"]).sections[0].scripts, [])
        XCTAssertEqual(ScriptLayout().arranged(["X", "Y"]).loose, ["X", "Y"])
        // Vor dem Verschieben: neue Scripts dazu, fehlende bleiben.
        var full = ScriptLayout(loose: ["B", "Weg"]).including(["A", "B"])
        XCTAssertEqual(full.loose, ["B", "Weg", "A"])
        full.move("A", onto: "B")
        XCTAssertEqual(full.loose, ["A", "B", "Weg"])
    }

    func testVerschiebenWieHomeBildschirm() {
        var layout = ScriptLayout(loose: ["A", "B", "C", "D"])
        layout.move("A", onto: "C") // nach hinten: dahinter
        XCTAssertEqual(layout.loose, ["B", "C", "A", "D"])
        layout.move("D", onto: "B") // nach vorn: davor
        XCTAssertEqual(layout.loose, ["D", "B", "C", "A"])
        layout.move("D", onto: "D")
        XCTAssertEqual(layout.loose, ["D", "B", "C", "A"])

        let id = layout.addSection(title: "Arbeit", with: ["C"])
        XCTAssertEqual(layout.loose, ["D", "B", "A"])
        layout.move("A", onto: "C") // in einen anderen Abschnitt: davor
        XCTAssertEqual(layout.sections[0].scripts, ["A", "C"])
        XCTAssertEqual(layout.section(of: "A"), id)
        layout.move("B", to: id, at: 1)
        XCTAssertEqual(layout.sections[0].scripts, ["A", "B", "C"])
        layout.move("C", to: nil)
        XCTAssertEqual(layout.loose, ["D", "C"])
        layout.move("D", to: UUID()) // unbekannter Abschnitt: nichts tun
        XCTAssertEqual(layout.loose, ["D", "C"])
        // Ziel unbekannt: bleibt, wo es war.
        layout.move("D", onto: "Gibt es nicht")
        XCTAssertEqual(layout.loose, ["D", "C"])
    }

    func testAbschnitteBearbeiten() {
        var layout = ScriptLayout(loose: ["A", "B", "c", "D"])
        let eins = layout.addSection(title: "Eins", with: ["D", "B"])
        let zwei = layout.addSection(title: "Zwei")
        layout.rename(eins, to: "Erstens")
        layout.setCollapsed(zwei, true)
        layout.moveSection(zwei, by: -1)
        XCTAssertEqual(layout.sections.map(\.title), ["Zwei", "Erstens"])
        XCTAssertTrue(layout.sections[0].collapsed)
        layout.moveSection(zwei, by: -5)
        XCTAssertEqual(layout.sections.map(\.title), ["Zwei", "Erstens"])
        layout.sortByName(eins)
        XCTAssertEqual(layout.sections[1].scripts, ["B", "D"])
        layout.loose = ["c", "A"]
        layout.sortByName(nil)
        XCTAssertEqual(layout.loose, ["A", "c"])
        layout.removeSection(eins)
        XCTAssertEqual(layout.loose, ["A", "c", "B", "D"])
        XCTAssertEqual(layout.sections.map(\.id), [zwei])
    }

    func testGruppenFuerDieMenueleiste() {
        let layout = ScriptLayout(loose: ["C", "Fehlt", "A"], sections: [
            .init(title: "Zu", scripts: ["E", "B"], collapsed: true), .init(title: "Leer"), .init(title: "Auf", scripts: ["D"])])
        let groups = layout.groups(["A", "B", "C", "D", "E", "Neu"])
        XCTAssertEqual(groups.map(\.title), [nil, "Zu", "Auf"])
        XCTAssertEqual(groups.map(\.scripts), [["C", "A", "Neu"], ["E", "B"], ["D"]])
        XCTAssertEqual(ScriptLayout().groups(["A", "B"]).map(\.scripts), [["A", "B"]])
        XCTAssertTrue(layout.groups([]).isEmpty)
    }

    func testUmbenennenUndLoeschen() {
        var layout = ScriptLayout(loose: ["A"], sections: [.init(title: "S", scripts: ["B", "C"])])
        layout.rename(script: "B", to: "Neu")
        XCTAssertEqual(layout.sections[0].scripts, ["Neu", "C"])
        layout.forget("C")
        XCTAssertEqual(layout.sections[0].scripts, ["Neu"])
        layout.rename(script: "Fehlt", to: "X")
        XCTAssertEqual(layout.loose, ["A"])
    }

    func testSpeichernJeOrdner() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ScriptLayoutTests"))
        defaults.removePersistentDomain(forName: "ScriptLayoutTests")
        defer { defaults.removePersistentDomain(forName: "ScriptLayoutTests") }
        var layout = ScriptLayout(loose: ["A"])
        layout.addSection(title: "Widgets", with: ["A"])
        ScriptLayoutStore.save(layout, folder: "/eins", defaults: defaults)
        XCTAssertEqual(ScriptLayoutStore.load(folder: "/eins", defaults: defaults), layout)
        XCTAssertEqual(ScriptLayoutStore.load(folder: "/zwei", defaults: defaults), ScriptLayout())
    }
}
