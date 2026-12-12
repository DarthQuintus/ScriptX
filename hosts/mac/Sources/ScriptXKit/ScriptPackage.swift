import Foundation

/// Scripts teilen und importieren (Abrundung 8).
/// Geteilt wird die .js-Datei selbst: Farbe und Glyphe für Scriptable stehen schon in ihrem Kopf, so öffnet sie auch Scriptable auf dem iPad.
/// Was nur ScriptX kennt (gewählte Kachelfarbe, eigenes Symbol als PNG), steht in einer zusätzlichen Kommentarzeile
/// `// scriptx-share: {…}` direkt nach dem Scriptable-Kopf; beim Import nimmt ScriptX sie wieder heraus.
/// Beim Import werden außerdem JSON-Dateien mit `name`, `script` und `icon: {color, glyph}` angenommen (z. B. `.scriptable`).
public enum ScriptPackage {
    public static let marker = "// scriptx-share: "

    public struct Imported: Equatable, Sendable {
        public var name: String
        public var source: String
        public var tileColor: String?
        public var symbolPNG: Data?
    }

    private struct Extras: Codable {
        var v = 1
        var tileColor: String?
        var symbol: String?
    }

    /// Text der geteilten Datei: Quelltext mit (ersetzter) Zusatzzeile.
    public static func export(source: String, tileColor: String?, symbolPNG: Data?) -> String {
        var lines = strip(source).components(separatedBy: "\n")
        guard tileColor != nil || symbolPNG != nil else { return lines.joined(separator: "\n") }
        let extras = Extras(tileColor: tileColor, symbol: symbolPNG?.base64EncodedString())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let json = String(decoding: (try? encoder.encode(extras)) ?? Data("{}".utf8), as: UTF8.self)
        lines.insert(marker + json, at: headerEnd(lines))
        return lines.joined(separator: "\n")
    }

    /// Liest eine Datei zum Import. `fileName` liefert den Namen, wenn die Datei selbst keinen nennt.
    public static func read(_ data: Data, fileName: String) throws -> Imported {
        let fallback = ((fileName as NSString).lastPathComponent as NSString).deletingPathExtension
        guard let text = String(data: data, encoding: .utf8) else { throw failure(String(localized: "Die Datei ist kein Text (UTF-8).", bundle: .module)) }
        if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let script = obj["script"] as? String {
            let icon = obj["icon"] as? [String: Any]
            var source = script
            if headerEnd(script.components(separatedBy: "\n")) == 0, let color = icon?["color"] as? String, let glyph = icon?["glyph"] as? String {
                source = "// Variables used by Scriptable.\n// These must be at the very top of the file. Do not edit.\n"
                    + "// icon-color: \(color); icon-glyph: \(glyph);\n" + script
            }
            let name = (obj["name"] as? String).map(cleanName) ?? fallback
            return try read(Data(source.utf8), fileName: (name.isEmpty ? fallback : name) + ".js")
        }
        var imported = Imported(name: cleanName(fallback), source: strip(text))
        if let line = text.components(separatedBy: "\n").first(where: { $0.hasPrefix(marker) }),
           let extras = try? JSONDecoder().decode(Extras.self, from: Data(line.dropFirst(marker.count).utf8)) {
            if let c = extras.tileColor, c.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil { imported.tileColor = c }
            imported.symbolPNG = extras.symbol.flatMap { Data(base64Encoded: $0) }.flatMap { $0.starts(with: [0x89, 0x50, 0x4E, 0x47]) ? $0 : nil }
        }
        if imported.name.isEmpty { imported.name = String(localized: "Importiertes Script", bundle: .module) }
        return imported
    }

    /// Freier Name im Ordner: „Name“, sonst „Name 2“, „Name 3“ …
    public static func freeName(_ name: String, in folder: String) -> String {
        let fm = FileManager.default
        if !fm.fileExists(atPath: folder + "/" + name + ".js") { return name }
        var n = 2
        while fm.fileExists(atPath: folder + "/\(name) \(n).js") { n += 1 }
        return "\(name) \(n)"
    }

    /// Ohne Schrägstriche, Doppelpunkte und führende Punkte – der Name wird zum Dateinamen.
    static func cleanName(_ name: String) -> String {
        var s = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix(".") { s.removeFirst() }
        return String(s.prefix(100))
    }

    static func strip(_ source: String) -> String {
        source.components(separatedBy: "\n").filter { !$0.hasPrefix(marker) }.joined(separator: "\n")
    }

    /// Zeile nach dem Scriptable-Kopf (die Kommentarzeilen ganz oben bis einschließlich icon-color/icon-glyph), sonst 0.
    static func headerEnd(_ lines: [String]) -> Int {
        for (i, line) in lines.prefix(6).enumerated() {
            guard line.hasPrefix("//") else { return 0 }
            if line.contains("icon-color:") || line.contains("icon-glyph:") { return i + 1 }
        }
        return 0
    }

    private static func failure(_ message: String) -> Error {
        CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
