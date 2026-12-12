import Foundation

/// Ablage zwischen ScriptX (schreibt) und der Widget-Erweiterung (liest, in der Sandbox nur dieser Ordner):
/// `~/Library/Application Support/ScriptX/Widgets/`
///   scripts.json          Script-Liste für die Auswahl im Widget
///   <schlüssel>.json      letzter Stand je Script + Parameter + Familie
///   requests/<schlüssel>.json  von der Erweiterung: dieses Widget ist platziert (zuletzt gesehen …)
public struct WidgetStore: Sendable {
    public let directory: URL

    public init(directory: URL = WidgetStore.defaultDirectory) {
        self.directory = directory
    }

    /// Echter Benutzerordner – in der Sandbox der Erweiterung zeigt NSHomeDirectory() in den Container.
    public static var realHome: String {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { return String(cString: dir) }
        return NSHomeDirectory()
    }

    /// Mit SCRIPTX_WIDGETS lässt sich die Ablage umlenken – für Probeläufe, die die echten Widgets nicht anfassen sollen.
    public static var defaultDirectory: URL {
        if let dir = ProcessInfo.processInfo.environment["SCRIPTX_WIDGETS"], !dir.isEmpty { return URL(fileURLWithPath: dir, isDirectory: true) }
        return URL(fileURLWithPath: realHome).appendingPathComponent("Library/Application Support/ScriptX/Widgets", isDirectory: true)
    }

    /// Widget-Art (kind) der Erweiterung.
    public static let kind = "ScriptXWidget"

    // MARK: Script-Liste

    public struct ScriptEntry: Codable, Sendable, Hashable {
        public var name: String
        public var colorHex: String
        public var glyph: String?

        public init(name: String, colorHex: String, glyph: String?) {
            self.name = name
            self.colorHex = colorHex
            self.glyph = glyph
        }
    }

    public func writeScripts(_ scripts: [ScriptEntry]) throws {
        try write(JSONEncoder().encode(scripts), to: "scripts.json")
    }

    public func scripts() -> [ScriptEntry] {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("scripts.json")) else { return [] }
        return (try? JSONDecoder().decode([ScriptEntry].self, from: data)) ?? []
    }

    // MARK: Stände

    /// Ein gespeicherter Lauf: Widget-Baum (roh, wie vom Kern) oder Fehlermeldung.
    public struct Snapshot: Codable, Sendable {
        public var script: String
        public var parameter: String?
        public var family: String
        public var updated: Date
        /// Baum als JSON-Text (so bleibt er unverändert, auch wenn Swift nicht jedes Feld kennt).
        public var tree: String?
        public var error: String?
        /// Wann ScriptX das Script wieder laufen lässt.
        public var nextUpdate: Date

        public init(script: String, parameter: String?, family: String, updated: Date = Date(), tree: String?, error: String?, nextUpdate: Date) {
            self.script = script
            self.parameter = parameter
            self.family = family
            self.updated = updated
            self.tree = tree
            self.error = error
            self.nextUpdate = nextUpdate
        }

        public func decodedTree() -> WidgetTree? {
            tree.flatMap { try? WidgetTree.decode(Data($0.utf8)) }
        }
    }

    public static func key(script: String, parameter: String?, family: String) -> String {
        // FNV-1a 64 Bit: stabiler, dateinamentauglicher Schlüssel
        var h: UInt64 = 0xcbf29ce484222325
        for b in "\(script)\n\(parameter ?? "")\n\(family)".utf8 {
            h ^= UInt64(b)
            h = h &* 0x100000001b3
        }
        return String(h, radix: 16)
    }

    public func save(_ s: Snapshot) throws {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .millisecondsSince1970
        try write(enc.encode(s), to: Self.key(script: s.script, parameter: s.parameter, family: s.family) + ".json")
    }

    public func snapshot(script: String, parameter: String?, family: String) -> Snapshot? {
        let url = directory.appendingPathComponent(Self.key(script: script, parameter: parameter, family: family) + ".json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .millisecondsSince1970
        return try? dec.decode(Snapshot.self, from: data)
    }

    // MARK: Platzierte Widgets (schreibt die Erweiterung, liest ScriptX)

    public struct Request: Codable, Sendable, Hashable {
        public var script: String
        public var parameter: String?
        public var family: String
        public var lastSeen: Date
    }

    /// Von der Erweiterung bei jedem Zeitplan aufgerufen: Dieses Widget gibt es (noch).
    public func recordRequest(script: String, parameter: String?, family: String, now: Date = Date()) throws {
        let r = Request(script: script, parameter: parameter, family: family, lastSeen: now)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .millisecondsSince1970
        try write(enc.encode(r), to: "requests/" + Self.key(script: script, parameter: parameter, family: family) + ".json")
    }

    /// Widgets, deren Zeitplan die Erweiterung innerhalb von `maxAge` abgefragt hat.
    public func requests(maxAge: TimeInterval = 3 * 3600, now: Date = Date()) -> [Request] {
        let dir = directory.appendingPathComponent("requests")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .millisecondsSince1970
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? dec.decode(Request.self, from: Data(contentsOf: $0)) }
            .filter { now.timeIntervalSince($0.lastSeen) <= maxAge }
            .sorted { ($0.script, $0.family) < ($1.script, $1.family) }
    }

    // MARK: Widget-Aktionen (Knopf, Schalter …; schreibt die Erweiterung, erledigt ScriptX)

    /// Ein Antippen im Widget. `action` nil = nur neu laden.
    public struct ActionRequest: Codable, Sendable, Equatable {
        public var script: String
        public var parameter: String?
        public var family: String
        public var action: WidgetAction?
        public var date: Date

        public init(script: String, parameter: String?, family: String, action: WidgetAction?, date: Date = Date()) {
            self.script = script
            self.parameter = parameter
            self.family = family
            self.action = action
            self.date = date
        }
    }

    public var actionsDirectory: URL { directory.appendingPathComponent("actions", isDirectory: true) }

    /// Erweiterung: Aktion hinterlegen. Liefert die Datei; sie verschwindet, sobald ScriptX fertig ist.
    public func postAction(_ a: ActionRequest) throws -> URL {
        let name = "actions/" + UUID().uuidString + ".json"
        try write(JSONEncoder().encode(a), to: name)
        return directory.appendingPathComponent(name)
    }

    private static func claimedURL(_ url: URL) -> URL { url.deletingPathExtension().appendingPathExtension("run") }

    /// Erweiterung: wartet, bis ScriptX die Aktion erledigt hat. Läuft ScriptX nicht, verfällt sie – sie soll nicht
    /// Stunden später noch etwas umschalten. Liefert, ob sie erledigt wurde.
    public func waitForAction(_ url: URL, claim: TimeInterval = 4, finish: TimeInterval = 25) async -> Bool {
        let fm = FileManager.default
        let start = Date()
        while fm.fileExists(atPath: url.path) {
            if Date().timeIntervalSince(start) > claim {
                // Gelingt das Löschen, hat ScriptX sie nicht angenommen.
                if (try? fm.removeItem(at: url)) != nil { return false }
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        while fm.fileExists(atPath: Self.claimedURL(url).path) {
            if Date().timeIntervalSince(start) > finish { return false }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return true
    }

    /// ScriptX: wartende Aktionen annehmen (jede genau einmal), älteste zuerst; veraltete werden verworfen.
    public func claimActions(maxAge: TimeInterval = 10, now: Date = Date()) -> [(file: URL, action: ActionRequest)] {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: actionsDirectory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { url -> (file: URL, action: ActionRequest)? in
            let claimed = Self.claimedURL(url)
            guard (try? fm.moveItem(at: url, to: claimed)) != nil else { return nil }
            guard let data = try? Data(contentsOf: claimed), let a = try? JSONDecoder().decode(ActionRequest.self, from: data),
                  now.timeIntervalSince(a.date) <= maxAge else {
                try? fm.removeItem(at: claimed)
                return nil
            }
            return (claimed, a)
        }.sorted { $0.action.date < $1.action.date }
    }

    public func finishAction(_ file: URL) { try? FileManager.default.removeItem(at: file) }

    private func write(_ data: Data, to name: String) throws {
        let url = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}
