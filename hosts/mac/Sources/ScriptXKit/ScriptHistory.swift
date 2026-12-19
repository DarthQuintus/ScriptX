import CryptoKit
import Foundation

/// Versionsverlauf je Script – nur auf diesem Mac (`~/Library/Application Support/ScriptX/Versions`), nie im Scripts-Ordner,
/// der mit dem iPad geteilt ist. ScriptX legt eine Fassung ab, bevor es eine Datei überschreibt oder löscht, und nach jedem Sichern.
public final class ScriptHistory: @unchecked Sendable {
    public enum Reason: String, Sendable, CaseIterable {
        /// Stand der Datei vor dem Sichern im Editor
        case before = "vorher"
        /// im Editor gesichert
        case saved = "gesichert"
        /// Vorschlag einer KI-App, vom Nutzer übernommen
        case ai = "ki"
        /// vor dem Löschen
        case deleted = "geloescht"

        public var title: String {
            switch self {
            case .before: return String(localized: "Vor dem Sichern", bundle: .module)
            case .saved: return String(localized: "Gesichert", bundle: .module)
            case .ai: return String(localized: "Von der KI, übernommen", bundle: .module)
            case .deleted: return String(localized: "Vor dem Löschen", bundle: .module)
            }
        }
    }

    public struct Version: Sendable, Identifiable, Hashable {
        public var id: URL { url }
        public let url: URL
        public let date: Date
        public let reason: Reason
        public let size: Int

        public func text() throws -> String { try String(contentsOf: url, encoding: .utf8) }
    }

    public static let standard = ScriptHistory(
        directory: URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support/ScriptX/Versions", isDirectory: true))

    public let directory: URL
    /// Höchstens so viele Fassungen je Script; die ältesten fallen weg.
    public let limit: Int
    private let lock = NSLock()

    public init(directory: URL, limit: Int = 100) {
        self.directory = directory
        self.limit = limit
    }

    /// Legt eine Fassung ab, außer sie gleicht der neuesten. Liefert die neue Fassung (nil = nichts abgelegt).
    @discardableResult
    public func record(path: String, text: String, reason: Reason, date: Date = Date()) throws -> Version? {
        lock.lock(); defer { lock.unlock() }
        let dir = folder(for: path)
        let list = versions(in: dir)
        if let last = list.first, (try? last.text()) == text { return nil }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try writeInfo(path: path, in: dir)
        var url = dir.appendingPathComponent(Self.fileName(date, reason))
        var n = 1
        while FileManager.default.fileExists(atPath: url.path) { // mehrere in derselben Millisekunde
            url = dir.appendingPathComponent(Self.fileName(date.addingTimeInterval(Double(n) / 1000), reason))
            n += 1
        }
        try Data(text.utf8).write(to: url, options: .atomic)
        for old in (list.count + 1 > limit ? list.suffix(list.count + 1 - limit) : []) {
            try? FileManager.default.removeItem(at: old.url)
        }
        return versions(in: dir).first { $0.url.lastPathComponent == url.lastPathComponent }
    }

    /// Alle Fassungen eines Scripts, die neueste zuerst.
    public func versions(for path: String) -> [Version] {
        lock.lock(); defer { lock.unlock() }
        return versions(in: folder(for: path))
    }

    /// Scripts aus diesem Ordner, die es nicht mehr gibt, von denen aber Fassungen da sind (Pfad → neueste Fassung).
    public func deletedScripts(inFolder folder: String) -> [(path: String, latest: Version)] {
        lock.lock(); defer { lock.unlock() }
        let base = directory.appendingPathComponent(Self.key(ScriptXRoots.clean(folder)), isDirectory: true)
        let dirs = (try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { dir in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("info.json")),
                  let info = try? JSONDecoder().decode(Info.self, from: data),
                  !FileManager.default.fileExists(atPath: info.path),
                  let latest = versions(in: dir).first else { return nil }
            return (info.path, latest)
        }
        .sorted { $0.latest.date > $1.latest.date }
    }

    // MARK: Ablage

    private struct Info: Codable { let path: String }

    /// Je Scripts-Ordner ein Unterordner (gleichnamige Scripts in verschiedenen Ordnern), darin je Script einer.
    private func folder(for path: String) -> URL {
        let p = ScriptXRoots.clean(path)
        let parent = (p as NSString).deletingLastPathComponent
        let name = ((p as NSString).lastPathComponent as NSString).deletingPathExtension
        return directory.appendingPathComponent(Self.key(parent), isDirectory: true)
            .appendingPathComponent(Self.safe(name) + "-" + Self.key(p).prefix(6), isDirectory: true)
    }

    private func writeInfo(path: String, in dir: URL) throws {
        let url = dir.appendingPathComponent("info.json")
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try JSONEncoder().encode(Info(path: ScriptXRoots.clean(path))).write(to: url, options: .atomic)
    }

    private func versions(in dir: URL) -> [Version] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.compactMap { url -> Version? in
            guard url.pathExtension == "js", let (date, reason) = Self.parse(url.deletingPathExtension().lastPathComponent) else { return nil }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return Version(url: url, date: date, reason: reason, size: size)
        }
        .sorted { $0.date > $1.date }
    }

    private static func key(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    private static func safe(_ name: String) -> String {
        String(name.map { "/:\\".contains($0) ? "_" : $0 }.prefix(80))
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd'T'HHmmss.SSS"
        return f
    }()

    private static func fileName(_ date: Date, _ reason: Reason) -> String {
        formatter.string(from: date) + "_" + reason.rawValue + ".js"
    }

    private static func parse(_ base: String) -> (Date, Reason)? {
        let parts = base.split(separator: "_", maxSplits: 1).map(String.init)
        guard parts.count == 2, let date = formatter.date(from: parts[0]), let reason = Reason(rawValue: parts[1]) else { return nil }
        return (date, reason)
    }
}
