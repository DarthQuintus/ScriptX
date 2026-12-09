import Foundation
#if canImport(AppKit)
import AppKit
#endif

/// Fehler im Format der Host-Schnittstelle ({code, message}); siehe docs/host-api.md.
struct WireError: Error {
    let code: String
    let message: String
    var feature: String?
    var platform: String?

    init(_ code: String, _ message: String, feature: String? = nil, platform: String? = nil) {
        self.code = code
        self.message = message
        self.feature = feature
        self.platform = platform
    }
}

/// Setzt die Host-Aufrufe für macOS um. Alles kommt und geht als JSON-String.
final class HostDispatcher: @unchecked Sendable {
    static let apiVersion = 1
    static let platform = "mac"
    static let hostVersion = "0.1.0"

    /// Fähigkeiten, die dieser Host schon kann. Wächst mit jeder Phase.
    let capabilities = ["fs"]

    let roots: ScriptXRoots
    let fs = FileSystemHost()
    let onLog: @Sendable (LogEntry) -> Void

    init(roots: ScriptXRoots, onLog: @escaping @Sendable (LogEntry) -> Void) {
        self.roots = roots
        self.onLog = onLog
    }

    // MARK: Transport

    func handleSync(_ raw: String) -> String {
        do {
            let (name, params, _) = try Self.parse(raw)
            return Self.encode(["ok": true, "result": try sync(name, params) ?? NSNull()])
        } catch {
            return Self.encode(Self.errorPayload(error))
        }
    }

    func handleAsync(_ raw: String, reply: @escaping @Sendable (String) -> Void) {
        guard let (name, params, id) = try? Self.parse(raw), let id else { return }
        let idValue = id as? NSNumber ?? 0
        DispatchQueue.global(qos: .userInitiated).async {
            var payload: [String: Any]
            do {
                payload = ["ok": true, "result": try self.async(name, params) ?? NSNull()]
            } catch {
                payload = Self.errorPayload(error)
            }
            payload["id"] = idValue
            reply(Self.encode(payload))
        }
    }

    // MARK: Aufrufe

    private func sync(_ name: String, _ p: [String: Any]) throws -> Any? {
        switch name {
        case "host.info":
            return [
                "apiVersion": Self.apiVersion,
                "platform": Self.platform,
                "hostVersion": Self.hostVersion,
                "capabilities": capabilities,
                "locale": Locale.current.identifier.replacingOccurrences(of: "_", with: "-"),
                "languages": Locale.preferredLanguages,
                "darkMode": UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark",
            ]
        case "log.write":
            let level = LogLevel(rawValue: (p["level"] as? String) ?? "log") ?? .log
            onLog(LogEntry(level: level, text: (p["text"] as? String) ?? ""))
            return nil
        case "fs.roots":
            return roots.dictionary
        case "fs.read":
            return try fs.read(path: try str(p, "path"), encoding: (p["encoding"] as? String) ?? "utf8")
        case "fs.write":
            try fs.write(path: try str(p, "path"), data: try str(p, "data"), encoding: (p["encoding"] as? String) ?? "utf8")
            return nil
        case "fs.list":
            return try fs.list(path: try str(p, "path"))
        case "fs.stat":
            return try fs.stat(path: try str(p, "path"))
        case "fs.mkdir":
            try fs.mkdir(path: try str(p, "path"), recursive: (p["recursive"] as? Bool) ?? false)
            return nil
        case "fs.remove":
            try fs.remove(path: try str(p, "path"))
            return nil
        case "fs.move":
            try fs.move(from: try str(p, "from"), to: try str(p, "to"))
            return nil
        case "fs.copy":
            try fs.copy(from: try str(p, "from"), to: try str(p, "to"))
            return nil
        default:
            throw unsupported(name)
        }
    }

    private func async(_ name: String, _ p: [String: Any]) throws -> Any? {
        switch name {
        case "fs.download":
            try fs.download(path: try str(p, "path"))
            return nil
        case "sys.openURL":
            let raw = try str(p, "url")
            guard let url = URL(string: raw) else { throw WireError("invalid_params", "Ungültige URL: \(raw)") }
            #if canImport(AppKit)
            return ["opened": NSWorkspace.shared.open(url)]
            #else
            throw unsupported(name)
            #endif
        default:
            throw unsupported(name)
        }
    }

    // MARK: JSON

    private func unsupported(_ name: String) -> WireError {
        WireError("unsupported", "\(name) nicht unterstützt", feature: name, platform: Self.platform)
    }

    private func str(_ p: [String: Any], _ key: String) throws -> String {
        guard let v = p[key] as? String else { throw WireError("invalid_params", "Parameter fehlt: \(key)") }
        return v
    }

    static func parse(_ raw: String) throws -> (String, [String: Any], Any?) {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              let name = obj["name"] as? String
        else { throw WireError("invalid_params", "Ungültige Anfrage") }
        return (name, obj["params"] as? [String: Any] ?? [:], obj["id"])
    }

    static func errorPayload(_ error: Error) -> [String: Any] {
        var e: [String: Any]
        if let w = error as? WireError {
            e = ["code": w.code, "message": w.message]
            if let f = w.feature { e["feature"] = f }
            if let p = w.platform { e["platform"] = p }
        } else {
            e = ["code": "host_error", "message": error.localizedDescription]
        }
        return ["ok": false, "error": e]
    }

    static func encode(_ obj: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else {
            return #"{"ok":false,"error":{"code":"host_error","message":"Antwort nicht als JSON darstellbar"}}"#
        }
        return String(decoding: data, as: UTF8.self)
    }
}
