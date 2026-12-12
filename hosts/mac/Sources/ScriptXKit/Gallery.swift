import Foundation

/// Ein Eintrag der Galerie: ein Script oder Widget aus einer der Sammlungen.
public struct GalleryItem: Identifiable, Hashable, Sendable {
    public var id: String { url.absoluteString + "#" + title }
    public let title: String
    public let url: URL
    public let summary: String
    public var image: URL?

    /// Name auf GitHub (erster Teil der Adresse), sonst nil.
    public var author: String? {
        guard let host = url.host, host == "github.com" || host == "gist.github.com" else { return nil }
        return url.pathComponents.first { $0 != "/" }
    }
}

public struct GalleryCategory: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public var items: [GalleryItem]
}

public enum GallerySource: String, CaseIterable, Sendable {
    case awesome, scriptables

    public var name: String { self == .awesome ? "awesome-scriptable" : "scriptables.net" }

    /// Seite zum Ansehen. Von scriptables.net die deutsche Fassung.
    public var page: URL { URL(string: self == .awesome ? "https://github.com/dersvenhesse/awesome-scriptable" : "https://www.scriptables.de/")! }

    /// Adresse der n-ten Seite (ab 1); nil = gibt es nicht.
    public func address(page n: Int) -> URL? {
        switch self {
        case .awesome: return n == 1 ? URL(string: "https://raw.githubusercontent.com/dersvenhesse/awesome-scriptable/HEAD/README.md") : nil
        case .scriptables: return n <= 40 ? URL(string: "https://www.scriptables.de/?page=\(n)") : nil
        }
    }

    public func parse(_ text: String) -> [GalleryCategory] {
        self == .awesome ? Gallery.parse(text) : Gallery.parseScriptables(text)
    }
}

public enum Gallery {
    /// README von awesome-scriptable (CC0): Überschriften werden zu Kategorien, „- [Name](Adresse) - Text“ zu Einträgen, das erste `<img>` danach zum Vorschaubild.
    public static func parse(_ markdown: String) -> [GalleryCategory] {
        var list: [GalleryCategory] = []
        for line in markdown.components(separatedBy: .newlines) {
            if let m = line.firstMatch(of: #/^#{2,3}\s+(.+?)\s*$/#) {
                list.append(GalleryCategory(name: String(m.1), items: []))
            } else if let m = line.firstMatch(of: #/^- \[([^\]]+)\]\((https?://[^)\s]+)\)(?:\s+-)?\s*(.*)$/#),
                      let url = URL(string: String(m.2)), !list.isEmpty {
                list[list.count - 1].items.append(GalleryItem(title: String(m.1), url: url, summary: plain(String(m.3))))
            } else if let m = line.firstMatch(of: #/<img[^>]*\ssrc="(https://[^"]+)"/#), let last = list.last, let item = last.items.last, item.image == nil {
                list[list.count - 1].items[last.items.count - 1].image = URL(string: String(m.1))
            }
        }
        return list.filter { !$0.items.isEmpty }
    }

    /// Seiten von scriptables.de (auch mehrere aneinandergehängt): je Eintrag ein Kasten „card-body“.
    static func parseScriptables(_ html: String) -> [GalleryCategory] {
        // Kategorien heißen wie in awesome-scriptable, damit sich beide Sammlungen mischen lassen.
        let names = ["Auto": "Cars", "Finanzen": "Finance", "Freizeit": "Leisure", "Gesundheit": "Health", "Medien": "Media",
                     "Sport": "Sports", "Technik": "Tools", "Wetter": "Weather"]
        var list: [GalleryCategory] = []
        for card in html.components(separatedBy: "card-body\"").dropFirst() {
            guard let link = card.firstMatch(of: #/<a href="(https?://[^"]+)"/#), let url = URL(string: text(link.1)),
                  let title = card.firstMatch(of: #/<h4 class="card-title[^>]*>([^<]+)</#),
                  let category = card.firstMatch(of: #/category-[a-z]+">([^<]+)</#) else { continue }
            var item = GalleryItem(title: text(title.1), url: url, summary: card.matches(of: #/<li>((?:[^<]|<(?!/li>))*)/#).map { text($0.1) }.joined(separator: " · "))
            if let image = card.firstMatch(of: #/<img class="img-fluid"\s+src="([^"]+)"/#) {
                item.image = URL(string: text(image.1), relativeTo: GallerySource.scriptables.page)?.absoluteURL
            }
            let name = names[text(category.1)] ?? text(category.1)
            if let i = list.firstIndex(where: { $0.name == name }) {
                if !list[i].items.contains(item) { list[i].items.append(item) }
            } else {
                list.append(GalleryCategory(name: name, items: [item]))
            }
        }
        return list
    }

    /// Mischt Sammlungen. Was schon in einer früheren steht (gleiche Adresse), fällt weg.
    public static func merge(_ lists: [[GalleryCategory]]) -> [GalleryCategory] {
        var result: [GalleryCategory] = []
        var seen: Set<String> = []
        for list in lists {
            let known = seen // Innerhalb einer Sammlung dürfen mehrere Einträge auf dieselbe Seite zeigen.
            for category in list {
                let items = category.items.filter { !known.contains(key($0.url)) }
                seen.formUnion(items.map { key($0.url) })
                guard !items.isEmpty else { continue }
                if let i = result.firstIndex(where: { $0.name == category.name }) {
                    result[i].items += items
                } else {
                    result.append(GalleryCategory(name: category.name, items: items))
                }
            }
        }
        return result
    }

    private static func key(_ url: URL) -> String {
        var s = ((url.host ?? "") + url.path).lowercased()
        if s.hasSuffix(".git") { s.removeLast(4) }
        return s
    }

    /// HTML → Text
    private static func text(_ html: Substring) -> String {
        var s = html.replacing(#/<[^>]*>/#, with: "")
        for (a, b) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#039;", "'"), ("&#39;", "'"), ("&nbsp;", " "), ("&amp;", "&")] { s = s.replacing(a, with: b) }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Markdown-Links durch ihren Text ersetzen.
    private static func plain(_ s: String) -> String {
        s.replacing(#/\[([^\]]+)\]\([^)]*\)/#) { String($0.1) }.trimmingCharacters(in: .whitespaces)
    }
}
