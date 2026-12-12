import AppKit
import ImageIO
import ScriptXKit
import SwiftUI

/// Galerie: die Sammlungen awesome-scriptable (GitHub) und scriptables.net. Geladen werden sie erst, wenn man die Galerie
/// öffnet, und höchstens einmal am Tag; die letzte Fassung bleibt für unterwegs gesichert.
@MainActor
final class GalleryStore: ObservableObject {
    static let shared = GalleryStore()

    @Published private var lists: [GallerySource: [GalleryCategory]] = [:]
    @Published private(set) var errors: [GallerySource: String] = [:]
    @Published private var loading: Set<GallerySource> = []
    private let directory = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support/ScriptX/Gallery", isDirectory: true)

    var isLoading: Bool { !loading.isEmpty }

    /// nil = alle Sammlungen gemischt. Gibt es ein Script in beiden, gewinnt die deutsche Beschreibung.
    func categories(_ source: GallerySource?) -> [GalleryCategory] {
        let list = source.map { lists[$0] ?? [] } ?? Gallery.merge([.scriptables, .awesome].map { lists[$0] ?? [] })
        return list.sorted { CategoryStyle($0.name) < CategoryStyle($1.name) }
    }

    func load(again: Bool = false) async {
        async let a: Void = load(.awesome, again: again)
        async let b: Void = load(.scriptables, again: again)
        _ = await (a, b)
    }

    private func load(_ source: GallerySource, again: Bool) async {
        guard !loading.contains(source) else { return }
        let cache = directory.appendingPathComponent(source.rawValue + ".txt")
        if lists[source] == nil, let text = try? String(contentsOf: cache, encoding: .utf8) { lists[source] = source.parse(text) }
        let saved = (try? FileManager.default.attributesOfItem(atPath: cache.path))?[.modificationDate] as? Date
        if !again, lists[source]?.isEmpty == false, let saved, Date().timeIntervalSince(saved) < 24 * 3600 { return }
        loading.insert(source)
        defer { loading.remove(source) }
        do {
            var all = "", n = 1
            while let url = source.address(page: n) {
                let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                let text = String(decoding: data, as: UTF8.self)
                guard !source.parse(text).isEmpty else { break } // hinter der letzten Seite
                all += text + "\n"
                n += 1
                // Beim ersten Mal schon zeigen, was da ist.
                if saved == nil { lists[source] = source.parse(all) }
            }
            guard n > 1 else { throw URLError(.cannotParseResponse) }
            lists[source] = source.parse(all)
            errors[source] = nil
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? Data(all.utf8).write(to: cache, options: .atomic)
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch {
            errors[source] = error.localizedDescription
        }
    }
}

/// Vorschaubilder: verkleinert, im Speicher und auf der Platte gepuffert (manche Bilder sind mehrere MB groß).
enum GalleryImages {
    private static let memory = NSCache<NSURL, NSImage>()
    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 4 << 20, diskCapacity: 200 << 20)
        c.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: c)
    }()

    static func cached(_ url: URL) -> NSImage? { memory.object(forKey: url as NSURL) }

    static func load(_ url: URL) async -> NSImage? {
        if let image = cached(url) { return image }
        guard let (data, response) = try? await session.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 800] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        let image = NSImage(cgImage: cg, size: .zero)
        memory.setObject(image, forKey: url as NSURL)
        return image
    }
}

/// Deutscher Name, Symbol und Farben je Kategorie; neue Kategorien der Sammlung erscheinen mit ihrem eigenen Namen.
private struct CategoryStyle {
    let title: String, symbol: String, hex: String
    /// Kategorien, die keine Scripts sind, stehen am Ende.
    private let last: Bool

    init(_ name: String) {
        let known: [String: (String, String, String)] = [
            "Art": ("Kunst", "paintpalette.fill", "#BB30D5"), "Cars": ("Autos", "car.fill", "#F03A3A"),
            "Calendar": ("Kalender", "calendar", "#F5862A"), "Finance": ("Finanzen", "chart.line.uptrend.xyaxis", "#34B858"),
            "Food": ("Essen", "fork.knife", "#E0533D"), "Gaming": ("Spiele", "gamecontroller.fill", "#5A50E0"),
            "Health": ("Gesundheit", "heart.fill", "#F23058"), "Mobile": ("Mobilfunk", "antenna.radiowaves.left.and.right", "#00B0B9"),
            "Music": ("Musik", "music.note", "#F23058"), "Reading": ("Lesen", "book.fill", "#A07855"),
            "Social": ("Soziales", "person.2.fill", "#0A7EF0"), "Shopping": ("Einkaufen", "cart.fill", "#EDB900"),
            "Space": ("Weltraum", "moon.stars.fill", "#33366F"), "Sports": ("Sport", "figure.run", "#86B32B"),
            "Leisure": ("Freizeit", "sun.max.fill", "#F5862A"), "Media": ("Medien", "play.tv.fill", "#BB30D5"),
            "Weather": ("Wetter", "cloud.sun.fill", "#0A7EF0"),
            "Tools": ("Technik & Werkzeuge", "wrench.and.screwdriver.fill", "#5F6470"), "Traveling": ("Reisen", "airplane", "#00AEDB"),
            "Download helper": ("Download-Helfer", "arrow.down.circle.fill", "#0A7EF0"),
            "Additional resources": ("Mehr im Netz", "globe", "#00B0B9"), "Articles": ("Artikel", "newspaper.fill", "#8E8E93"),
        ]
        let k = known[name] ?? (name, "square.grid.2x2.fill", "#5A50E0")
        (title, symbol, hex) = (String(localized: String.LocalizationValue(k.0)), k.1, k.2)
        last = ["Download helper", "Additional resources", "Articles"].contains(name)
    }

    static func < (a: CategoryStyle, b: CategoryStyle) -> Bool {
        a.last != b.last ? b.last : a.title.localizedStandardCompare(b.title) == .orderedAscending
    }
}

struct GalleryView: View {
    @ObservedObject private var store = GalleryStore.shared
    @State private var search = ""
    @State private var category: String?
    @State private var source: GallerySource?

    private func shown(_ categories: [GalleryCategory]) -> [GalleryCategory] {
        let s = search.trimmingCharacters(in: .whitespaces)
        return categories.compactMap { c in
            guard category == nil || category == c.name else { return nil }
            var c = c
            if !s.isEmpty {
                let title = CategoryStyle(c.name).title
                c.items = c.items.filter { i in [i.title, i.summary, i.author ?? "", title].contains { $0.localizedStandardContains(s) } }
            }
            return c.items.isEmpty ? nil : c
        }
    }

    var body: some View {
        let categories = store.categories(source)
        let shown = shown(categories)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                header
                SearchField(text: $search, prompt: String(localized: "Galerie durchsuchen"))
                if !categories.isEmpty { chips(categories) }
                if !categories.isEmpty, let error = errors.first {
                    Label("\(error.key.name) wurde nicht aktualisiert. \(error.value)", systemImage: "wifi.slash")
                        .font(.callout).foregroundStyle(.secondary)
                }
                ForEach(shown) { section($0) }
            }
            .padding(24)
        }
        .overlay { empty(categories, shown) }
        .onChange(of: source) {
            // Eine Kategorie, die es in dieser Sammlung nicht gibt, ließe die Galerie leer.
            if let c = category, !store.categories(source).contains(where: { $0.name == c }) { category = nil }
        }
        .navigationTitle("Galerie")
        .toolbar {
            ToolbarItem {
                Button { Task { await store.load(again: true) } } label: { Label("Neu laden", systemImage: "arrow.clockwise") }
                    .help("Galerie neu laden")
                    .disabled(store.isLoading)
            }
            ToolbarItem {
                Menu {
                    ForEach(GallerySource.allCases, id: \.self) { s in
                        Button(s.name) { NSWorkspace.shared.open(s.page) }
                    }
                } label: { Label("Sammlung im Browser öffnen", systemImage: "safari") }
                    .help("Sammlung im Browser öffnen")
            }
        }
        .task { await store.load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Galerie").font(.largeTitle.bold())
            Text("Widgets und Scripts aus zwei Sammlungen im Netz. Ein Klick öffnet die Seite des Scripts.")
                .foregroundStyle(.secondary)
            Picker("Sammlung", selection: $source) {
                Text("Alle").tag(GallerySource?.none)
                ForEach(GallerySource.allCases, id: \.self) { Text($0.name).tag(GallerySource?.some($0)) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.top, 8)
        }
    }

    private var errors: [GallerySource: String] { store.errors.filter { source == nil || source == $0.key } }

    private func chips(_ categories: [GalleryCategory]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip("Alle", symbol: "square.grid.2x2.fill", hex: "#5A50E0", name: nil)
                ForEach(categories) { c in
                    let s = CategoryStyle(c.name)
                    chip(s.title, symbol: s.symbol, hex: s.hex, name: c.name)
                }
            }
        }
        .scrollIndicators(.never)
    }

    private func chip(_ title: String, symbol: String, hex: String, name: String?) -> some View {
        let on = category == name
        return Button { category = name } label: {
            Label(title, systemImage: symbol).font(.callout.weight(.medium))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background(Capsule().fill(on ? AnyShapeStyle(Color(hex: hex)) : AnyShapeStyle(.quaternary.opacity(0.6))))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func section(_ c: GalleryCategory) -> some View {
        let style = CategoryStyle(c.name)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: style.symbol).foregroundStyle(Color(hex: style.hex))
                Text(style.title)
                Text("\(c.items.count)").foregroundStyle(.tertiary)
            }
            .font(.title2.weight(.semibold))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 360), spacing: 16)], alignment: .leading, spacing: 16) {
                ForEach(c.items) { GalleryCard(item: $0, style: style) }
            }
        }
    }

    @ViewBuilder private func empty(_ categories: [GalleryCategory], _ shown: [GalleryCategory]) -> some View {
        if categories.isEmpty {
            if let error = errors.first?.value, !store.isLoading {
                ContentUnavailableView {
                    Label("Galerie nicht erreichbar", systemImage: "wifi.slash")
                } description: {
                    Text(error)
                } actions: {
                    Button("Erneut versuchen") { Task { await store.load(again: true) } }
                }
            } else {
                ProgressView("Galerie wird geladen …")
            }
        } else if shown.isEmpty {
            ContentUnavailableView.search(text: search)
        }
    }
}

private struct GalleryCard: View {
    let item: GalleryItem
    let style: CategoryStyle
    @State private var image: NSImage?
    @State private var hovering = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button { openURL(item.url) } label: {
            VStack(alignment: .leading, spacing: 0) {
                picture.frame(height: 160).frame(maxWidth: .infinity).clipped()
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.title).font(.headline).lineLimit(1)
                    Text(item.summary).font(.callout).foregroundStyle(.secondary).lineLimit(3)
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        Image(systemName: item.author == nil ? "globe" : "person.crop.circle")
                        Text(item.author ?? item.url.host ?? "").lineLimit(1)
                        Spacer()
                        Image(systemName: "arrow.up.right").opacity(hovering ? 1 : 0)
                    }
                    .font(.caption).foregroundStyle(.tertiary)
                }
                .multilineTextAlignment(.leading)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 128)
            }
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.primary.opacity(0.08)))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .shadow(color: .black.opacity(hovering ? 0.22 : 0.08), radius: hovering ? 12 : 5, y: hovering ? 5 : 2)
        .scaleEffect(hovering ? 1.015 : 1)
        .animation(.easeOut(duration: 0.15), value: hovering)
        .onHover { hovering = $0 }
        .help(item.summary)
        .contextMenu {
            Button("Im Browser öffnen") { openURL(item.url) }
            Button("Link kopieren") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.url.absoluteString, forType: .string)
            }
        }
        .task(id: item.image) {
            guard let url = item.image else { return }
            image = GalleryImages.cached(url)
            if image == nil { image = await GalleryImages.load(url) }
        }
    }

    /// Das ganze Bild, dahinter unscharf vergrößert – die Vorschaubilder haben sehr verschiedene Formate.
    private var picture: some View {
        ZStack {
            Color(hex: style.hex)
                .overlay(LinearGradient(colors: [.white.opacity(0.2), .black.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing))
            if let image {
                Color.clear.overlay { Image(nsImage: image).resizable().scaledToFill().blur(radius: 24).opacity(0.75) }.clipped()
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
                    .padding(12)
            } else {
                Image(systemName: style.symbol).font(.system(size: 46, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
            }
        }
        .animation(.easeOut(duration: 0.2), value: image == nil)
    }
}
