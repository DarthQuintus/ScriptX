import AppKit
import CoreTransferable
import ScriptXKit
import SwiftUI
import UniformTypeIdentifiers

/// Scripts teilen (Teilen-Menü, Exportieren) und importieren – mit Symbol und Farbe (ScriptPackage).
@MainActor
enum ScriptSharing {
    /// Datei zum Teilen in einem eigenen Ordner unter temp: „Name.js“ mit Zusatzzeile für ScriptX.
    static func exportFile(for script: ScriptInfo) throws -> URL {
        let icons = IconStore.shared
        let source = try ScriptEditor.shared.text(script.path) ?? String(contentsOfFile: script.path, encoding: .utf8)
        let text = ScriptPackage.export(source: source, tileColor: icons.chosenColor(for: script.name), symbolPNG: icons.pngData(for: script.name))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ScriptX-Teilen/" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(script.name + ".js")
        try Data(text.utf8).write(to: url)
        return url
    }

    /// Sichern unter … (z. B. für AirDrop später oder als Sicherung).
    static func exportWithPanel(_ script: ScriptInfo) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = script.name + ".js"
        panel.allowedContentTypes = [.javaScript]
        panel.message = String(localized: "Die Datei läuft in ScriptX und in Scriptable; Symbol und Farbe kommen mit.")
        guard panel.runModal() == .OK, let target = panel.url else { return }
        do {
            let file = try exportFile(for: script)
            if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
            try FileManager.default.copyItem(at: file, to: target)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    /// Script importieren … (Ablage-Menü)
    static func importWithPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.javaScript, .json, UTType(filenameExtension: "scriptable") ?? .data]
        panel.allowsMultipleSelection = true
        panel.message = String(localized: "Scripts wählen (.js oder .scriptable) – sie werden in den Scripts-Ordner kopiert.")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { importFile(url) }
    }

    /// Kopiert die Datei in den Scripts-Ordner (nie über ein vorhandenes Script) und übernimmt Symbol und Farbe.
    /// Stammt die Datei aus dem Internet, bekommt die Kopie das Quarantäne-Merkmal mit – ScriptX fragt dann vor dem ersten Start.
    static func importFile(_ url: URL) {
        let model = AppModel.shared
        guard !model.folderMissing else { return }
        do {
            let imported = try ScriptPackage.read(try Data(contentsOf: url), fileName: url.lastPathComponent)
            let folder = model.roots.icloud
            let name = ScriptPackage.freeName(imported.name, in: folder)
            let target = URL(fileURLWithPath: folder + "/" + name + ".js")
            try Data(imported.source.utf8).write(to: target, options: .withoutOverwriting)
            copyQuarantine(from: url, to: target)
            if let png = imported.symbolPNG { try? IconStore.shared.setPNG(png, for: name) }
            if let color = imported.tileColor { IconStore.shared.setColor(color, for: name) }
            model.openImported(path: target.path)
        } catch {
            let alert = NSAlert()
            alert.messageText = String(localized: "„\(url.lastPathComponent)“ ließ sich nicht importieren.")
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    private static func copyQuarantine(from source: URL, to target: URL) {
        let name = "com.apple.quarantine"
        let size = getxattr(source.path, name, nil, 0, 0, 0)
        guard size > 0 else { return }
        var value = [UInt8](repeating: 0, count: size)
        guard getxattr(source.path, name, &value, size, 0, 0) == size else { return }
        _ = setxattr(target.path, name, value, size, 0, 0)
    }
}

/// Für ShareLink: Die Datei entsteht erst, wenn ein Dienst gewählt wird.
struct SharedScript: Transferable {
    let script: ScriptInfo

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .javaScript) { shared in
            let url = try await MainActor.run { try ScriptSharing.exportFile(for: shared.script) }
            return SentTransferredFile(url)
        }
    }
}
