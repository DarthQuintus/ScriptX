// Kurzbefehle: „Script ausführen“. Das Script ist wie im Widget ein Text mit Auswahlliste und keine AppEntity
// (Entity-Kennungen löst macOS bei ad hoc signierten Apps nicht zuverlässig auf).
import AppIntents
import Foundation
import ScriptXKit

struct ScriptNameOptions: DynamicOptionsProvider {
    func results() async throws -> [String] {
        ScriptXRoots.standard().scriptNames()
    }
}

struct RunScriptIntent: AppIntent {
    static let title: LocalizedStringResource = "Script ausführen"
    static let description = IntentDescription("Führt ein Scriptable-Script in ScriptX aus und liefert den Text aus Script.setShortcutOutput().")
    static let openAppWhenRun = false

    @Parameter(title: "Script", optionsProvider: ScriptNameOptions())
    var script: String

    @Parameter(title: "Eingabe", description: "Im Script: args.shortcutParameter")
    var input: String?

    @Parameter(title: "Eingabe als JSON lesen", description: "Das Script bekommt ein Objekt statt Text.", default: false)
    var inputIsJSON: Bool

    @Parameter(title: "Dateien", description: "Im Script: args.fileURLs", supportedTypeIdentifiers: ["public.item"])
    var files: [IntentFile]?

    @Parameter(title: "In der App ausführen", description: "Aus: config.runsInApp ist false, wie bei Scriptable im Hintergrund.", default: false)
    var inApp: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$script) mit \(\.$input) ausführen") {
            \.$inputIsJSON
            \.$files
            \.$inApp
        }
    }

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        var options = RunOptions(shortcutParameter: input)
        options.shortcutParameterIsJSON = inputIsJSON
        options.inBackground = !inApp
        options.fileURLs = try storeFiles()
        let result = await AppModel.shared.runScript(named: script, options: options)
        guard result.ok else { throw ScriptRunError(script: script, result: result) }
        return .result(value: result.shortcutOutput ?? "")
    }

    /// Dateien aus dem Kurzbefehl für das Script lesbar ablegen.
    private func storeFiles() throws -> [String] {
        guard let files, !files.isEmpty else { return [] }
        let dir = URL(fileURLWithPath: ScriptXRoots.standard().temp).appendingPathComponent("Kurzbefehl-" + UUID().uuidString)
        return try files.enumerated().map { i, file in
            // je Datei ein eigener Ordner, damit gleiche Namen sich nicht überschreiben
            let folder = dir.appendingPathComponent("\(i)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let name = (file.filename as NSString).lastPathComponent
            let url = folder.appendingPathComponent(name.isEmpty ? "Datei" : name)
            try file.data.write(to: url)
            return url.path
        }
    }
}

struct ScriptRunError: Error, CustomLocalizedStringResourceConvertible {
    let script: String
    let result: RunResult

    var localizedStringResource: LocalizedStringResource {
        let line = result.errorLine.map { " " + String(localized: "(Zeile \($0))") } ?? ""
        return "\(script): \(result.errorMessage ?? String(localized: "Unbekannter Fehler"))\(line)"
    }
}

struct ScriptXShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: RunScriptIntent(), phrases: ["Script mit \(.applicationName) ausführen"],
                    shortTitle: "Script ausführen", systemImageName: "play.fill")
    }
}
