import AppKit

/// TypeScript-Typen der Scriptable-API (types/scriptable.d.ts, beim Bau als scriptable.dts in die App kopiert) für VS Code & Co.
enum VSCodeTypes {
    static let typesName = "scriptable.d.ts"
    static let configName = "jsconfig.json"

    /// Fragt nach und legt die Typen in den Ordner. scriptable.d.ts wird ersetzt (gehört ScriptX), eine vorhandene jsconfig.json nie.
    @MainActor
    static func offerInstall(into folder: String) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Typen für VS Code in den Scripts-Ordner legen?")
        alert.informativeText = String(localized: "ScriptX legt \(typesName) und – falls noch keine da ist – \(configName) in „\(folder)“. Öffne danach den Ordner in VS Code.")
        alert.addButton(withTitle: String(localized: "Ablegen"))
        alert.addButton(withTitle: String(localized: "Abbrechen"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            let written = try install(into: folder)
            let done = NSAlert()
            done.messageText = String(localized: "Typen abgelegt")
            done.informativeText = written.joined(separator: ", ")
            done.addButton(withTitle: String(localized: "OK"))
            done.addButton(withTitle: String(localized: "Im Finder zeigen"))
            if done.runModal() == .alertSecondButtonReturn {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: folder + "/" + typesName)])
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    /// Schreibt die Dateien; Ergebnis = Namen der geschriebenen Dateien.
    static func install(into folder: String, bundle: Bundle = .main) throws -> [String] {
        guard let types = bundle.url(forResource: "scriptable", withExtension: "dts"),
              let config = bundle.url(forResource: "scriptx-jsconfig", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: String(localized: "Die Typen fehlen in dieser ScriptX-Fassung.")])
        }
        var written = [typesName]
        try Data(contentsOf: types).write(to: URL(fileURLWithPath: folder + "/" + typesName), options: .atomic)
        let configPath = folder + "/" + configName
        if !FileManager.default.fileExists(atPath: configPath) {
            try Data(contentsOf: config).write(to: URL(fileURLWithPath: configPath), options: .withoutOverwriting)
            written.append(configName)
        }
        return written
    }
}
