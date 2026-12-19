import Foundation

/// Zeilenweiser Vergleich zweier Texte – damit der Nutzer sieht, was eine KI-App an einem Script ändern will.
public struct LineDiff: Sendable {
    public enum Kind: Sendable { case same, added, removed, skipped }

    public struct Line: Sendable, Identifiable, Equatable {
        public let id: Int
        public let kind: Kind
        public let text: String
        /// Zeile im neuen Text (bei entfernten Zeilen im alten).
        public let number: Int?
    }

    public let lines: [Line]
    public let added: Int
    public let removed: Int

    /// Unveränderte Stellen werden bis auf `context` Zeilen um jede Änderung zusammengefasst.
    public init(from old: String, to new: String, context: Int = 3) {
        let a = old.isEmpty ? [] : old.components(separatedBy: "\n")
        let b = new.isEmpty ? [] : new.components(separatedBy: "\n")
        let diff = b.difference(from: a)
        var gone: Set<Int> = [], fresh: Set<Int> = []
        for change in diff {
            switch change {
            case .remove(let i, _, _): gone.insert(i)
            case .insert(let i, _, _): fresh.insert(i)
            }
        }
        added = fresh.count
        removed = gone.count

        var all: [(Kind, String, Int)] = []
        var i = 0, j = 0
        while i < a.count || j < b.count {
            if i < a.count, gone.contains(i) {
                all.append((.removed, a[i], i + 1)); i += 1
            } else if j < b.count, fresh.contains(j) {
                all.append((.added, b[j], j + 1)); j += 1
            } else {
                all.append((.same, b[j], j + 1)); i += 1; j += 1
            }
        }

        var keep = [Bool](repeating: false, count: all.count)
        for (n, line) in all.enumerated() where line.0 != .same {
            for k in max(0, n - context)...min(all.count - 1, n + context) { keep[k] = true }
        }
        var out: [Line] = []
        var n = 0
        while n < all.count {
            if keep[n] {
                out.append(Line(id: n, kind: all[n].0, text: Self.visible(all[n].1), number: all[n].2))
                n += 1
            } else {
                let start = n
                while n < all.count, !keep[n] { n += 1 }
                out.append(Line(id: start, kind: .skipped, text: "", number: n - start))
            }
        }
        lines = out
    }

    /// Macht unsichtbare Zeichen sichtbar: Steuerzeichen für die Schreibrichtung und Leerzeichen ohne Breite
    /// könnten sonst verbergen, was ein Script wirklich tut.
    static func visible(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            let hidden = (u.properties.generalCategory == .format && u.value != 0x200D) // Verbinder in Emojis bleibt
                || (u.properties.generalCategory == .control && u != "\t")
                || u.value == 0x2028 || u.value == 0x2029
            if hidden { out.append(contentsOf: "⟨U+\(String(u.value, radix: 16, uppercase: true))⟩".unicodeScalars) } else { out.append(u) }
        }
        return String(out)
    }
}
