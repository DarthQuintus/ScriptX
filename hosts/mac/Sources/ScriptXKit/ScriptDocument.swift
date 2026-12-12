import Foundation

/// Ein im Editor geöffnetes Script. Merkt sich den zuletzt bekannten Stand der Datei, damit Änderungen von außen
/// (iPad über iCloud, VS Code) weder verloren gehen noch ungesicherte Eingaben überschreiben.
public struct ScriptDocument: Sendable {
    public enum Conflict: Sendable, Equatable { case changed, deleted }
    public enum DiskChange: Sendable, Equatable { case none, reloaded, conflict(Conflict) }

    public enum DocumentError: Error, LocalizedError, Equatable {
        case notUTF8, conflict

        public var errorDescription: String? {
            switch self {
            case .notUTF8: return String(localized: "Die Datei ist kein UTF-8-Text.", bundle: .module)
            case .conflict: return String(localized: "Die Datei wurde inzwischen außerhalb des Editors geändert.", bundle: .module)
            }
        }
    }

    public let path: String
    /// Text im Editor, Zeilenenden immer \n.
    public private(set) var text: String
    public private(set) var conflict: Conflict?
    /// Zuletzt gesicherter bzw. geladener Text.
    public private(set) var savedText: String
    /// Letzter bekannter Stand der Datei; nil = es gibt sie nicht (mehr).
    private var disk: Data?
    /// Stand, der zum Konflikt geführt hat.
    private var conflicting: Data?
    private var crlf: Bool

    public var isDirty: Bool { text != savedText || disk == nil }

    public init(path: String, data: Data) throws {
        self.path = path
        (text, crlf) = try Self.decode(data)
        savedText = text
        disk = data
    }

    public mutating func edit(_ text: String) { self.text = text }

    /// Meldet den aktuellen Inhalt der Datei (nil = gelöscht).
    public mutating func diskChanged(to data: Data?) throws -> DiskChange {
        if data == disk {
            conflict = nil
            conflicting = nil
            return .none
        }
        guard let data else { return clash(.deleted, nil) }
        let (t, eol) = try Self.decode(data)
        if isDirty && t != text { return clash(.changed, data) }
        let changed = t != text
        (text, savedText, disk, crlf, conflict, conflicting) = (t, t, data, eol, nil, nil)
        return changed ? .reloaded : .none
    }

    /// Konflikt lösen: Fassung der Datei übernehmen.
    public mutating func useDisk() throws {
        guard conflict == .changed, let data = conflicting else { return }
        let (t, eol) = try Self.decode(data)
        (text, savedText, disk, crlf, conflict, conflicting) = (t, t, data, eol, nil, nil)
    }

    /// Konflikt lösen: eigene Fassung behalten – das nächste Sichern überschreibt die Datei.
    public mutating func keepMine() {
        guard conflict != nil else { return }
        disk = conflicting
        conflict = nil
        conflicting = nil
    }

    /// Schreibt die Datei – außer sie hat sich seit dem letzten bekannten Stand geändert (dann `conflict`).
    public mutating func save() throws {
        guard conflict == nil else { throw DocumentError.conflict }
        if case .conflict = try diskChanged(to: Self.readIfExists(path)) { throw DocumentError.conflict }
        guard isDirty else { return }
        let data = Data((crlf ? text.replacingOccurrences(of: "\n", with: "\r\n") : text).utf8)
        var coordination: NSError?
        var failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: URL(fileURLWithPath: path), options: .forReplacing, error: &coordination) { url in
            do { try data.write(to: url, options: .atomic) } catch { failure = error }
        }
        if let e = failure ?? coordination { throw e }
        disk = data
        savedText = text
    }

    /// Liest die Datei, lädt sie bei Bedarf aus iCloud (kann dauern – nicht auf dem Haupt-Thread).
    public static func read(_ path: String) throws -> Data {
        try FileSystemHost().ensureDownloaded(path)
        return try Data(contentsOf: URL(fileURLWithPath: path))
    }

    /// Wie `read`, aber nil, wenn es die Datei nicht gibt. Andere Lesefehler werden gemeldet, nicht als „gelöscht“ gedeutet.
    public static func readIfExists(_ path: String) throws -> Data? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path) || fm.fileExists(atPath: FileSystemHost.placeholder(for: path)) else { return nil }
        return try read(path)
    }

    private mutating func clash(_ c: Conflict, _ data: Data?) -> DiskChange {
        conflict = c
        conflicting = data
        return .conflict(c)
    }

    private static func decode(_ data: Data) throws -> (String, Bool) {
        guard let s = String(data: data, encoding: .utf8) else { throw DocumentError.notUTF8 }
        // Swift sieht \r\n als ein Zeichen – darum auf Unicode-Ebene suchen.
        let crlf = s.range(of: "\r\n", options: .literal) != nil
        let lf = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        return (lf, crlf)
    }
}
