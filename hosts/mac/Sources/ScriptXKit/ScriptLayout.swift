import Foundation

/// Eigene Anordnung der Übersicht: Scripts ohne Abschnitt oben, darunter benannte Abschnitte – jeweils in eigener Reihenfolge.
/// Gemerkt werden nur Namen; Scripts, die gerade fehlen (z. B. noch nicht aus iCloud geladen), behalten so ihren Platz.
/// Neue Scripts landen am Ende der Scripts ohne Abschnitt. Nur auf diesem Mac (Scriptable kennt keine Abschnitte).
public struct ScriptLayout: Codable, Equatable, Sendable {
    public struct Section: Codable, Equatable, Identifiable, Sendable {
        public var id: UUID
        public var title: String
        public var scripts: [String]
        public var collapsed: Bool

        public init(id: UUID = UUID(), title: String, scripts: [String] = [], collapsed: Bool = false) {
            self.id = id
            self.title = title
            self.scripts = scripts
            self.collapsed = collapsed
        }
    }

    /// Scripts ohne Abschnitt (oben, ohne Überschrift).
    public var loose: [String]
    public var sections: [Section]

    public init(loose: [String] = [], sections: [Section] = []) {
        self.loose = loose
        self.sections = sections
    }

    /// Was die Übersicht zeigt: nur vorhandene Scripts, neue am Ende der Scripts ohne Abschnitt (in der gegebenen Reihenfolge).
    public func arranged(_ names: [String]) -> ScriptLayout {
        let present = Set(names)
        var seen = Set<String>()
        func keep(_ list: [String]) -> [String] { list.filter { present.contains($0) && seen.insert($0).inserted } }
        var result = ScriptLayout(loose: keep(loose), sections: sections.map { Section(id: $0.id, title: $0.title, scripts: keep($0.scripts), collapsed: $0.collapsed) })
        result.loose += names.filter { seen.insert($0).inserted }
        return result
    }

    /// Gruppe für Ansichten ohne Bearbeiten (Menüleiste); `title` nil = Scripts ohne Abschnitt.
    public struct Group: Equatable, Identifiable, Sendable {
        public let id: UUID?
        public let title: String?
        public let scripts: [String]
    }

    /// Reihenfolge der Übersicht ohne leere Gruppen. Zugeklappte Abschnitte sind mit dabei:
    /// Die Menüleiste kann nicht aufklappen, ihre Scripts wären dort sonst nicht erreichbar.
    public func groups(_ names: [String]) -> [Group] {
        let a = arranged(names)
        return ([Group(id: nil, title: nil, scripts: a.loose)] + a.sections.map { Group(id: $0.id, title: $0.title, scripts: $0.scripts) })
            .filter { !$0.scripts.isEmpty }
    }

    /// Wie gespeichert, nur kommen Scripts, die noch nirgends stehen, ans Ende der Scripts ohne Abschnitt –
    /// vor dem Verschieben, damit auch neue Scripts einen festen Platz haben.
    public func including(_ names: [String]) -> ScriptLayout {
        var known = Set(loose)
        for s in sections { known.formUnion(s.scripts) }
        var result = self
        result.loose += names.filter { known.insert($0).inserted }
        return result
    }

    /// Abschnitt eines Scripts; nil = ohne Abschnitt (oder unbekannt).
    public func section(of name: String) -> UUID? {
        sections.first { $0.scripts.contains(name) }?.id
    }

    private func list(_ section: UUID?) -> [String] {
        guard let section else { return loose }
        return sections.first { $0.id == section }?.scripts ?? []
    }

    private mutating func update(_ section: UUID?, _ change: (inout [String]) -> Void) {
        if let section {
            if let i = sections.firstIndex(where: { $0.id == section }) { change(&sections[i].scripts) }
        } else {
            change(&loose)
        }
    }

    /// Nimmt ein Script aus seiner Liste; liefert, wo es stand.
    @discardableResult
    private mutating func remove(_ name: String) -> (section: UUID?, index: Int)? {
        if let i = loose.firstIndex(of: name) { loose.remove(at: i); return (nil, i) }
        for s in sections.indices {
            if let i = sections[s].scripts.firstIndex(of: name) { sections[s].scripts.remove(at: i); return (sections[s].id, i) }
        }
        return nil
    }

    /// Legt ein Script in einen Abschnitt (nil = ohne Abschnitt) an die Stelle `index` (nil = ans Ende).
    public mutating func move(_ name: String, to section: UUID?, at index: Int? = nil) {
        guard section == nil || sections.contains(where: { $0.id == section }) else { return }
        remove(name)
        update(section) { $0.insert(name, at: min(max(index ?? $0.count, 0), $0.count)) }
    }

    /// Schiebt ein Script an die Stelle eines anderen – wie auf dem Home-Bildschirm: nach vorn gezogen davor,
    /// innerhalb desselben Abschnitts nach hinten gezogen dahinter.
    public mutating func move(_ name: String, onto target: String) {
        guard name != target else { return }
        let targetSection = section(of: target)
        let from = remove(name)
        guard let t = list(targetSection).firstIndex(of: target) else {
            if let from { update(from.section) { $0.insert(name, at: min(from.index, $0.count)) } }
            return
        }
        let after = from.map { $0.section == targetSection && $0.index <= t } ?? false
        update(targetSection) { $0.insert(name, at: after ? t + 1 : t) }
    }

    /// Neuer Abschnitt am Ende; liefert seine Kennung.
    @discardableResult
    public mutating func addSection(title: String, with scripts: [String] = []) -> UUID {
        for name in scripts { remove(name) }
        let section = Section(title: title, scripts: scripts)
        sections.append(section)
        return section.id
    }

    public mutating func rename(_ section: UUID, to title: String) {
        if let i = sections.firstIndex(where: { $0.id == section }) { sections[i].title = title }
    }

    public mutating func setCollapsed(_ section: UUID, _ collapsed: Bool) {
        if let i = sections.firstIndex(where: { $0.id == section }) { sections[i].collapsed = collapsed }
    }

    /// Löst einen Abschnitt auf; seine Scripts kommen ans Ende der Scripts ohne Abschnitt.
    public mutating func removeSection(_ section: UUID) {
        guard let i = sections.firstIndex(where: { $0.id == section }) else { return }
        loose += sections.remove(at: i).scripts
    }

    /// Verschiebt einen Abschnitt um `offset` Plätze (−1 = nach oben).
    public mutating func moveSection(_ section: UUID, by offset: Int) {
        guard let i = sections.firstIndex(where: { $0.id == section }) else { return }
        let j = min(max(i + offset, 0), sections.count - 1)
        guard i != j else { return }
        sections.insert(sections.remove(at: i), at: j)
    }

    /// Sortiert einen Abschnitt (nil = ohne Abschnitt) nach Namen.
    public mutating func sortByName(_ section: UUID?) {
        update(section) { $0.sort { $0.localizedStandardCompare($1) == .orderedAscending } }
    }

    /// Script gelöscht oder umbenannt: Eintrag entfernen bzw. Namen mitnehmen.
    public mutating func forget(_ name: String) { remove(name) }

    public mutating func rename(script old: String, to new: String) {
        guard let from = remove(old) else { return }
        remove(new)
        update(from.section) { $0.insert(new, at: min(from.index, $0.count)) }
    }
}

/// Anordnung je Scripts-Ordner in den Einstellungen (UserDefaults `scriptLayouts`: Ordnerpfad → JSON).
public enum ScriptLayoutStore {
    public static let key = "scriptLayouts"

    public static func load(folder: String, defaults: UserDefaults = .standard) -> ScriptLayout {
        guard let data = (defaults.dictionary(forKey: key)?[folder] as? Data),
              let layout = try? JSONDecoder().decode(ScriptLayout.self, from: data) else { return ScriptLayout() }
        return layout
    }

    public static func save(_ layout: ScriptLayout, folder: String, defaults: UserDefaults = .standard) {
        var all = defaults.dictionary(forKey: key) ?? [:]
        all[folder] = try? JSONEncoder().encode(layout)
        defaults.set(all, forKey: key)
    }
}
