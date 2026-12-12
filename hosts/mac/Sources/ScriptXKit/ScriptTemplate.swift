import Foundation

/// Neue Scripts anlegen.
public enum ScriptTemplate: String, CaseIterable, Sendable {
    case empty, widget

    public var title: String { self == .empty ? String(localized: "Leeres Script", bundle: .module) : String(localized: "Widget", bundle: .module) }

    /// Die Kopfzeilen versteht auch Scriptable (Farbe und Symbol des Scripts).
    func source(name: String) -> String {
        let head = """
        // Variables used by Scriptable.
        // These must be at the very top of the file. Do not edit.
        // icon-color: \(self == .empty ? "deep-gray" : "blue"); icon-glyph: \(self == .empty ? "code" : "magic");

        """
        switch self {
        case .empty: return head
        case .widget: return head + """

        const widget = new ListWidget()
        widget.backgroundColor = Color.dynamic(new Color("#ffffff"), new Color("#1c1c1e"))

        const title = widget.addText(Script.name())
        title.font = Font.boldSystemFont(16)

        widget.addSpacer()

        const formatter = new DateFormatter()
        formatter.useMediumDateStyle()
        const date = widget.addText(formatter.string(new Date()))
        date.font = Font.systemFont(12)
        date.textOpacity = 0.6

        if (config.runsInWidget) {
          Script.setWidget(widget)
        } else {
          await widget.presentMedium()
        }
        Script.complete()

        """
        }
    }

    public struct NameError: LocalizedError, Equatable {
        let message: String
        public var errorDescription: String? { message }
    }

    /// Bereinigt den eingegebenen Namen; wirft, wenn er sich nicht als Dateiname eignet.
    public static func cleanName(_ raw: String) throws -> String {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.lowercased().hasSuffix(".js") { name = String(name.dropLast(3)).trimmingCharacters(in: .whitespaces) }
        guard !name.isEmpty else { throw NameError(message: String(localized: "Gib dem Script einen Namen.", bundle: .module)) }
        guard !name.contains(where: { "/:\\".contains($0) || $0.isNewline }) else { throw NameError(message: String(localized: "Im Namen sind / : und \\ nicht erlaubt.", bundle: .module)) }
        guard !name.hasPrefix(".") else { throw NameError(message: String(localized: "Der Name darf nicht mit einem Punkt beginnen.", bundle: .module)) }
        guard name.utf8.count <= 200 else { throw NameError(message: String(localized: "Der Name ist zu lang.", bundle: .module)) }
        return name
    }

    /// Legt das Script an und liefert seinen Pfad. Überschreibt nie etwas – auch kein noch nicht geladenes Script in iCloud.
    public func create(named raw: String, in folder: String) throws -> String {
        let name = try Self.cleanName(raw)
        let path = folder + "/" + name + ".js"
        let exists = NameError(message: String(localized: "Es gibt schon ein Script „\(name)“.", bundle: .module))
        if FileManager.default.fileExists(atPath: FileSystemHost.placeholder(for: path)) { throw exists }
        do {
            try Data(source(name: name).utf8).write(to: URL(fileURLWithPath: path), options: .withoutOverwriting)
        } catch let e as CocoaError where e.code == .fileWriteFileExists {
            throw exists
        }
        return path
    }
}
