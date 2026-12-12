import Foundation

/// fs.* der Host-Schnittstelle. Kennt iCloud-Platzhalter: Eine nicht geladene Datei „X.js“
/// liegt als „.X.js.icloud“ im Ordner; sie zählt als vorhanden und wird beim Lesen heruntergeladen.
struct FileSystemHost {
    var downloadTimeout: TimeInterval = 60
    private var fm: FileManager { .default }

    // MARK: Lesen und Schreiben

    func read(path: String, encoding: String) throws -> [String: Any] {
        let p = try absolute(path)
        try ensureDownloaded(p)
        guard !isDirectory(p) else { throw WireError("host_error", "Ist ein Ordner: \(p)") }
        let data = try mapErrors(p) { try Data(contentsOf: URL(fileURLWithPath: p)) }
        switch encoding {
        case "base64": return ["data": data.base64EncodedString()]
        case "utf8": return ["data": String(decoding: data, as: UTF8.self)]
        default: throw WireError("invalid_params", "Unbekannte Kodierung: \(encoding)")
        }
    }

    func write(path: String, data: String, encoding: String) throws {
        let p = try absolute(path)
        let parent = (p as NSString).deletingLastPathComponent
        guard isDirectory(parent) else { throw WireError("not_found", "Ordner nicht gefunden: \(parent)") }
        guard !isDirectory(p) else { throw WireError("host_error", "Ist ein Ordner: \(p)") }
        let bytes: Data
        switch encoding {
        case "utf8": bytes = Data(data.utf8)
        case "base64":
            guard let d = Data(base64Encoded: data, options: .ignoreUnknownCharacters) else {
                throw WireError("invalid_params", "Ungültiges Base64")
            }
            bytes = d
        default: throw WireError("invalid_params", "Unbekannte Kodierung: \(encoding)")
        }
        try mapErrors(p) { try bytes.write(to: URL(fileURLWithPath: p), options: .atomic) }
    }

    // MARK: Ordner und Metadaten

    func list(path: String) throws -> [String: Any] {
        let p = try absolute(path)
        guard isDirectory(p) else { throw WireError("not_found", "Ordner nicht gefunden: \(p)") }
        let raw = try mapErrors(p) { try fm.contentsOfDirectory(atPath: p) }
        let names = Set(raw.map(Self.logicalName))
        return ["names": names.sorted()]
    }

    func stat(path: String) throws -> [String: Any] {
        let p = try absolute(path)
        let target: String
        if fm.fileExists(atPath: p) { target = p }
        else if fm.fileExists(atPath: Self.placeholder(for: p)) { target = Self.placeholder(for: p) }
        else { return ["exists": false, "isDirectory": false, "size": 0, "created": NSNull(), "modified": NSNull(), "downloaded": false] }
        let attrs = (try? fm.attributesOfItem(atPath: target)) ?? [:]
        let isDir = (attrs[.type] as? FileAttributeType) == .typeDirectory
        let size = target == p ? ((attrs[.size] as? NSNumber)?.intValue ?? 0) : 0
        return [
            "exists": true,
            "isDirectory": isDir,
            "size": size,
            "created": Self.ms(attrs[.creationDate] as? Date),
            "modified": Self.ms(attrs[.modificationDate] as? Date),
            "downloaded": target == p,
        ]
    }

    func mkdir(path: String, recursive: Bool) throws {
        let p = try absolute(path)
        if !recursive {
            let parent = (p as NSString).deletingLastPathComponent
            guard isDirectory(parent) else { throw WireError("not_found", "Ordner nicht gefunden: \(parent)") }
            if exists(p) { throw WireError("host_error", "Existiert schon: \(p)") }
        }
        try mapErrors(p) { try fm.createDirectory(atPath: p, withIntermediateDirectories: recursive) }
    }

    func remove(path: String) throws {
        let p = try absolute(path)
        if fm.fileExists(atPath: p) {
            try mapErrors(p) { try fm.removeItem(atPath: p) }
        } else if fm.fileExists(atPath: Self.placeholder(for: p)) {
            try mapErrors(p) { try fm.removeItem(atPath: Self.placeholder(for: p)) }
        } else {
            throw WireError("not_found", "Nicht gefunden: \(p)")
        }
    }

    func move(from: String, to: String) throws {
        let (f, t) = try prepareTransfer(from: from, to: to)
        try mapErrors(f) { try fm.moveItem(atPath: f, toPath: t) }
    }

    func copy(from: String, to: String) throws {
        let (f, t) = try prepareTransfer(from: from, to: to)
        try mapErrors(f) { try fm.copyItem(atPath: f, toPath: t) }
    }

    func download(path: String) throws {
        try ensureDownloaded(try absolute(path))
    }

    // MARK: Finder-Tags und erweiterte Attribute

    func tags(path: String, set: [String]?) throws -> [String] {
        let p = try absolute(path)
        try ensureDownloaded(p)
        let url = NSURL(fileURLWithPath: p)
        if let set { try mapErrors(p) { try url.setResourceValue(set as NSArray, forKey: .tagNamesKey) } }
        var value: AnyObject?
        try mapErrors(p) { try url.getResourceValue(&value, forKey: .tagNamesKey) }
        return value as? [String] ?? []
    }

    func xattr(path: String, action: String, name: String?, value: String?) throws -> [String: Any] {
        let p = try absolute(path)
        try ensureDownloaded(p)
        func check(_ ok: Bool) throws {
            if !ok { throw WireError("host_error", "Erweitertes Attribut: \(String(cString: strerror(errno)))") }
        }
        if action != "list", name?.isEmpty != false { throw WireError("invalid_params", "Name des Attributs fehlt") }
        let name = name ?? ""
        switch action {
        case "list":
            let size = listxattr(p, nil, 0, 0)
            try check(size >= 0)
            var buffer = [CChar](repeating: 0, count: max(size, 1))
            let n = listxattr(p, &buffer, size, 0)
            try check(n >= 0)
            let names = buffer.prefix(n).split(separator: 0).map { String(decoding: $0.map { UInt8(bitPattern: $0) }, as: UTF8.self) }
            return ["names": names.sorted(), "value": NSNull()]
        case "get":
            let size = getxattr(p, name, nil, 0, 0, 0)
            if size < 0 && errno == ENOATTR { return ["names": [], "value": NSNull()] }
            try check(size >= 0)
            var data = [UInt8](repeating: 0, count: max(size, 1))
            let n = getxattr(p, name, &data, size, 0, 0)
            try check(n >= 0)
            return ["names": [], "value": String(decoding: data.prefix(n), as: UTF8.self)]
        case "set":
            let bytes = Array((value ?? "").utf8)
            try check(setxattr(p, name, bytes, bytes.count, 0, 0) == 0)
        case "remove":
            try check(removexattr(p, name, 0) == 0 || errno == ENOATTR)
        default: throw WireError("invalid_params", "Unbekannte Aktion: \(action)")
        }
        return ["names": [], "value": NSNull()]
    }

    // MARK: iCloud

    /// Lädt eine iCloud-Datei herunter, falls nur der Platzhalter da ist, und wartet darauf.
    func ensureDownloaded(_ p: String) throws {
        if fm.fileExists(atPath: p) { return }
        let ph = Self.placeholder(for: p)
        guard fm.fileExists(atPath: ph) else { throw WireError("not_found", "Nicht gefunden: \(p)") }
        do {
            try fm.startDownloadingUbiquitousItem(at: URL(fileURLWithPath: p))
        } catch {
            throw WireError("host_error", "iCloud-Download nicht möglich: \(error.localizedDescription)")
        }
        let deadline = Date().addingTimeInterval(downloadTimeout)
        while !fm.fileExists(atPath: p) {
            if Date() > deadline { throw WireError("host_error", "iCloud-Download dauert zu lange: \(p)") }
            Thread.sleep(forTimeInterval: 0.2)
        }
    }

    static func placeholder(for path: String) -> String {
        let ns = path as NSString
        return ns.deletingLastPathComponent + "/." + ns.lastPathComponent + ".icloud"
    }

    /// ".X.js.icloud" → "X.js"
    static func logicalName(_ name: String) -> String {
        guard name.hasPrefix("."), name.hasSuffix(".icloud"), name.count > ".icloud".count + 1 else { return name }
        return String(name.dropFirst().dropLast(".icloud".count))
    }

    // MARK: Helfer

    private func prepareTransfer(from: String, to: String) throws -> (String, String) {
        let f = try absolute(from), t = try absolute(to)
        try ensureDownloaded(f)
        let parent = (t as NSString).deletingLastPathComponent
        guard isDirectory(parent) else { throw WireError("not_found", "Ordner nicht gefunden: \(parent)") }
        if exists(t) { throw WireError("host_error", "Ziel existiert schon: \(t)") }
        return (f, t)
    }

    private func absolute(_ path: String) throws -> String {
        guard path.hasPrefix("/") else { throw WireError("invalid_params", "Pfad muss absolut sein: \(path)") }
        return ScriptXRoots.clean(path)
    }

    private func exists(_ p: String) -> Bool {
        fm.fileExists(atPath: p) || fm.fileExists(atPath: Self.placeholder(for: p))
    }

    private func isDirectory(_ p: String) -> Bool {
        var dir: ObjCBool = false
        return fm.fileExists(atPath: p, isDirectory: &dir) && dir.boolValue
    }

    private func mapErrors<T>(_ path: String, _ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch let e as CocoaError where [.fileNoSuchFile, .fileReadNoSuchFile].contains(e.code) {
            throw WireError("not_found", "Nicht gefunden: \(path)")
        } catch let e as WireError {
            throw e
        } catch {
            throw WireError("host_error", raw: error.localizedDescription)
        }
    }

    private static func ms(_ date: Date?) -> Any {
        guard let date else { return NSNull() }
        return (date.timeIntervalSince1970 * 1000).rounded()
    }
}
