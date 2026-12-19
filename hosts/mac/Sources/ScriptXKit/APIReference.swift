import Foundation

/// Nachschlagen in den TypeScript-Typen (`types/scriptable.d.ts`) für KI-Apps: Klassenliste, ganze Klassen, einzelne Zeilen.
public struct APIReference: Sendable {
    struct Block: Sendable {
        let name: String
        let lines: [String]
    }

    let blocks: [Block]
    /// Anleitung zu den ScriptX-Extras (docs/scripting.md).
    let guide: String?
    /// Ab so vielen ganzen Klassen nur noch Zeilen.
    private static let maxLines = 200

    public init(types: String, guide: String? = nil) {
        self.guide = guide
        var found: [Block] = []
        var open: [String]?
        for line in types.components(separatedBy: "\n") {
            if open != nil {
                open?.append(line)
                if line == "}" || line == "};" {
                    found.append(Block(name: Self.name(open![0]), lines: open!))
                    open = nil
                }
            } else if line.hasPrefix("declare ") || line.hasPrefix("interface ") {
                if line.hasSuffix("{") { open = [line] } else { found.append(Block(name: Self.name(line), lines: [line])) }
            }
        }
        blocks = found
    }

    /// „declare class ListWidget extends X {“ → „ListWidget“
    private static func name(_ line: String) -> String {
        let words = line.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "_") }).map(String.init)
        let kinds: Set<String> = ["declare", "class", "const", "function", "interface", "namespace", "var", "let", "type"]
        return words.first { !kinds.contains($0) } ?? ""
    }

    /// Klassen, die es nur in ScriptX gibt: Ihre Typen allein (`add(tool?: any)`) reichen nicht, um sie zu benutzen.
    private static let extras: Set<String> = ["AI", "AITools", "MCPClient"]

    /// Abschnitte der Anleitung („## …“), die eine solche Klasse im Beispiel anlegen.
    private func guideSections(for name: String) -> [String] {
        guard Self.extras.contains(name), let guide else { return [] }
        return ("\n" + guide).components(separatedBy: "\n## ").dropFirst()
            .filter { $0.contains("new \(name)(") }
            .map { "## " + $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    public func lookup(_ query: String?) -> String {
        let q = (query ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return blocks.map(\.name).joined(separator: ", ") }
        if q.lowercased() == "scriptx", let guide {
            let own = blocks.first { $0.name == "ScriptX" }?.lines.joined(separator: "\n")
            return [own, guide].compactMap { $0 }.joined(separator: "\n\n")
        }
        // „ListWidget.addText“ und „new Alert()“ wie getippt annehmen
        let words = q.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "_") }).map { $0.lowercased() }.filter { $0 != "new" }
        if words.count == 1, let exact = blocks.first(where: { $0.name.lowercased() == words[0] }) {
            return ([exact.lines.joined(separator: "\n")] + guideSections(for: exact.name)).joined(separator: "\n\n")
        }
        var out: [String] = []
        for b in blocks {
            let inName = b.name.lowercased()
            let hits = b.lines.dropFirst().filter { line in
                let l = line.lowercased()
                return words.allSatisfy { l.contains($0) || inName.contains($0) } && words.contains { l.contains($0) }
            }
            if !words.isEmpty, words.allSatisfy({ inName.contains($0) }) {
                out += b.lines
            } else if !hits.isEmpty {
                out += [b.lines[0]] + hits + ["}"]
            }
        }
        if out.isEmpty { return String(localized: "Nichts gefunden zu „\(q)“. Ohne query gibt es die Liste aller Klassen.", bundle: .module) }
        if out.count > Self.maxLines { out = Array(out.prefix(Self.maxLines)) + ["…"] }
        return out.joined(separator: "\n")
    }
}
