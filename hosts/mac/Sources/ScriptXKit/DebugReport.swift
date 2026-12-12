import Foundation

/// Fehlerbericht zum Kopieren (etwa für ein GitHub-Issue). ScriptX schickt ihn nirgendwohin – der Nutzer fügt ihn selbst ein.
/// Persönliches wird entschärft: Benutzerordner → `~`, Abfrageteile von Adressen (oft mit Schlüsseln) → `?…`.
public struct DebugReport: Sendable {
    public var scriptName: String
    public var appVersion: String
    public var result: RunResult?
    /// Konsole des letzten Laufs
    public var entries: [LogEntry]
    /// Quelltext nur auf ausdrücklichen Wunsch (kann Schlüssel enthalten).
    public var source: String?
    public var system: String

    public init(scriptName: String, appVersion: String, result: RunResult?, entries: [LogEntry], source: String? = nil,
                system: String = DebugReport.systemDescription) {
        self.scriptName = scriptName
        self.appVersion = appVersion
        self.result = result
        self.entries = entries
        self.source = source
        self.system = system
    }

    /// Einträge ab dem letzten Start („▶︎ …“), höchstens `limit`.
    public static func lastRun(_ entries: [LogEntry], limit: Int = 200) -> [LogEntry] {
        let start = entries.lastIndex { $0.text.hasPrefix("▶︎") } ?? entries.startIndex
        return Array(entries[start...].suffix(limit))
    }

    public static var systemDescription: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        #if arch(arm64)
        let arch = "Apple-Chip"
        #else
        let arch = "Intel"
        #endif
        return "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion), \(arch)"
    }

    /// Markdown für GitHub.
    public var markdown: String {
        var out = ["### " + String(localized: "ScriptX-Fehlerbericht", bundle: .module), "",
                   "- ScriptX: \(appVersion)",
                   "- System: \(system)",
                   "- Script: \(scriptName)"]
        if let r = result {
            if r.ok {
                out.append("- " + String(localized: "Ergebnis: fertig ohne Fehler", bundle: .module))
            } else {
                let line = r.errorLine.map { String(localized: " (Zeile \($0))", bundle: .module) } ?? ""
                out.append("- " + String(localized: "Ergebnis:", bundle: .module) + " \(r.errorName ?? "Error")\(line): \(r.errorMessage ?? "")")
            }
        }
        out += ["", "<details><summary>" + String(localized: "Konsole", bundle: .module) + "</summary>", "", "```"]
        let time = DateFormatter()
        time.dateFormat = "HH:mm:ss.SSS"
        time.locale = Locale(identifier: "en_US_POSIX")
        for e in entries {
            let tag: String
            switch e.level {
            case .log: tag = ""
            case .warn: tag = "[warn] "
            case .error: tag = "[error] "
            case .network: tag = "[net] "
            }
            out.append("\(time.string(from: e.date)) \(tag)\(e.text)")
        }
        if entries.isEmpty { out.append(String(localized: "(leer)", bundle: .module)) }
        out += ["```", "", "</details>"]
        var text = Self.redact(out.joined(separator: "\n"))
        if let source { // so, wie der Nutzer es angehängt hat – nur ohne Benutzerordner
            let s = Self.redact(source, queries: false)
            text += "\n\n<details><summary>" + String(localized: "Quelltext", bundle: .module) + "</summary>\n\n```js\n" + s + "\n```\n\n</details>"
        }
        return text + "\n"
    }

    /// Benutzerordner und Abfrageteile von Adressen entfernen.
    public static func redact(_ text: String, home: String = NSHomeDirectory(), queries: Bool = true) -> String {
        var s = home.count > 1 ? text.replacingOccurrences(of: home, with: "~") : text
        if queries, let re = try? NSRegularExpression(pattern: #"(https?://[^\s?#"'`<>]+)\?[^\s"'`<>]*"#) {
            s = re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "$1?…")
        }
        return s
    }
}
