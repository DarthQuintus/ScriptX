import AppKit
import ScriptXKit
import SwiftUI
import UniformTypeIdentifiers

/// Eigene Symbole für Scripts (Bild oder Symbol eines Programms) statt der Scriptable-Symbole. Sie liegen nur auf diesem Mac
/// – die Script-Dateien bleiben unverändert.
@MainActor
final class IconStore: ObservableObject {
    static let shared = IconStore()

    @Published private var images: [String: NSImage] = [:]
    /// Farbe des eigenen Symbols (automatische Kachelfarbe).
    @Published private var iconColors: [String: String] = [:]
    /// Selbst gewählte Kachelfarben.
    @Published private var chosenColors: [String: String]
    private static let colorsKey = "tileColors"
    private let directory = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support/ScriptX/Icons", isDirectory: true)

    private init() {
        chosenColors = UserDefaults.standard.dictionary(forKey: Self.colorsKey) as? [String: String] ?? [:]
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for f in files where f.pathExtension == "png" { set(NSImage(contentsOf: f), for: f.deletingPathExtension().lastPathComponent) }
    }

    func image(for script: String) -> NSImage? { images[script] }

    private func set(_ image: NSImage?, for script: String) {
        images[script] = image
        iconColors[script] = image?.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap { TileColor.dominant(in: $0) }
    }

    // MARK: Kachelfarbe

    /// Gewählte Farbe, sonst passend zum eigenen Symbol, sonst die aus Scriptable.
    func tileColor(for script: ScriptInfo) -> String { chosenColors[script.name] ?? iconColors[script.name] ?? script.colorHex }

    func textColor(for script: ScriptInfo) -> Color { TileColor.needsDarkText(tileColor(for: script)) ? .black : .white }

    func chosenColor(for script: String) -> String? { chosenColors[script] }

    /// nil = automatisch
    func setColor(_ hex: String?, for script: String) {
        guard chosenColors[script] != hex else { return }
        chosenColors[script] = hex
        UserDefaults.standard.set(chosenColors, forKey: Self.colorsKey)
    }

    // MARK: Symbol

    func remove(for script: String) {
        try? FileManager.default.removeItem(at: url(script))
        set(nil, for: script)
    }

    private func url(_ script: String) -> URL { directory.appendingPathComponent(script + ".png") }

    /// Eigenes Symbol als PNG (für „Teilen“).
    func pngData(for script: String) -> Data? { try? Data(contentsOf: url(script)) }

    /// Übernimmt ein geteiltes Symbol (PNG, wie von render erzeugt).
    func setPNG(_ png: Data, for script: String) throws {
        guard let image = NSImage(data: png), let data = Self.render(image, isApp: false) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url(script), options: .atomic)
        set(NSImage(data: data), for: script)
    }

    /// Dialog: Bilddatei oder Programm wählen.
    func choose(for script: String, startInApplications: Bool) {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image, .icns, .applicationBundle]
        p.prompt = String(localized: "Auswählen")
        p.message = startInApplications ? String(localized: "Wähle ein Programm – sein Symbol erscheint bei „\(script)“.")
            : String(localized: "Wähle ein Bild oder ein Programm als Symbol für „\(script)“.")
        if startInApplications { p.directoryURL = URL(fileURLWithPath: "/Applications") }
        guard p.runModal() == .OK, let file = p.url else { return }
        use(file, for: script)
    }

    /// Übernimmt eine Datei als Symbol (Auswahl oder hierher gezogen).
    @discardableResult
    func use(_ file: URL, for script: String) -> Bool {
        let isApp = (try? file.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.conforms(to: .applicationBundle) == true
        do {
            guard let source = isApp ? NSWorkspace.shared.icon(forFile: file.path) : NSImage(contentsOf: file),
                  let png = Self.render(source, isApp: isApp) else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: String(localized: "„\(file.lastPathComponent)“ ist kein lesbares Bild.")])
            }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try png.write(to: url(script), options: .atomic)
            set(NSImage(data: png), for: script)
            return true
        } catch {
            NSAlert(error: error).runModal()
            return false
        }
    }

    /// Quadratisches PNG mit 256 Pixeln. Bilder füllen die Fläche mit runden Ecken; Symbole mit durchsichtigem Rand bleiben ganz.
    static func render(_ image: NSImage, isApp: Bool) -> Data? {
        let side = 256.0
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(side), pixelsHigh: Int(side), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              image.size.width > 0, image.size.height > 0, let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        let all = NSRect(x: 0, y: 0, width: side, height: side)
        let shaped = isApp || Self.hasClearCorner(image)
        if !shaped { NSBezierPath(roundedRect: all, xRadius: side * 0.24, yRadius: side * 0.24).addClip() }
        // Programmsymbole haben rundum einen Rand; etwas vergrößert wirken sie so groß wie die übrigen.
        let fit = side / (shaped ? max(image.size.width, image.size.height) : min(image.size.width, image.size.height)) * (isApp ? 1.2 : 1)
        let size = NSSize(width: image.size.width * fit, height: image.size.height * fit)
        image.draw(in: NSRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        return rep.representation(using: .png, properties: [:])
    }

    private static func hasClearCorner(_ image: NSImage) -> Bool {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
        return (NSBitmapImageRep(cgImage: cg).colorAt(x: 0, y: 0)?.alphaComponent ?? 1) < 0.5
    }
}

/// Symbol im Kopf des Scripts: anklicken zum Ändern, Bild oder Programm darauf ziehen.
struct ScriptIconButton: View {
    @EnvironmentObject var model: AppModel
    let script: ScriptInfo
    @ObservedObject private var icons = IconStore.shared
    @State private var targeted = false

    var body: some View {
        Menu {
            ScriptIconActions(script: script)
            Divider()
            Button("Farbe …") { model.lookScript = script }
        } label: {
            ScriptIcon(script: script, size: 44)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "pencil.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white, .gray)
                .font(.system(size: 15)).offset(x: 5, y: 5).allowsHitTesting(false)
        }
        .overlay { if targeted { RoundedRectangle(cornerRadius: 11).stroke(Color.accentColor, lineWidth: 3) } }
        .dropDestination(for: URL.self) { urls, _ in
            urls.first.map { icons.use($0, for: script.name) } ?? false
        } isTargeted: { targeted = $0 }
        .help("Symbol ändern – oder ein Bild oder Programm hierher ziehen")
        .accessibilityLabel("Symbol ändern")
    }
}

/// Knöpfe bzw. Menü-Einträge zum Ändern des Symbols.
struct ScriptIconActions: View {
    let script: ScriptInfo
    @ObservedObject private var icons = IconStore.shared

    var body: some View {
        Button("Symbol eines Programms …") { icons.choose(for: script.name, startInApplications: true) }
        Button("Eigenes Bild …") { icons.choose(for: script.name, startInApplications: false) }
        if icons.image(for: script.name) != nil {
            Button("Scriptable-Symbol verwenden") { icons.remove(for: script.name) }
        }
    }
}
