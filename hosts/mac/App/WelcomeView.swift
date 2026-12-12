import AppKit
import ScriptXKit
import SwiftUI

/// Startbildschirm, wenn es keinen Scripts-Ordner gibt: Scriptable-Ordner empfehlen oder einen eigenen wählen.
struct WelcomeView: View {
    @EnvironmentObject var model: AppModel
    @State private var examples = true
    @State private var searched = false
    @State private var error: String?

    /// Ein eingestellter Ordner, den es nicht mehr gibt.
    private var lostFolder: String? { model.roots.isScriptableFolder ? nil : model.roots.icloud }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
                Text("Willkommen bei ScriptX").font(.largeTitle.weight(.semibold))
                Text(lostFolder.map { "Der eingestellte Ordner „\($0)“ ist nicht da. Wo liegen deine Scripts?" } ?? "Wo sollen deine Scripts liegen?")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)

                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("Mit iPhone und iPad zusammen", systemImage: "ipad.and.iphone").font(.headline)
                            Spacer()
                            Text("Empfohlen").font(.caption.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(Color.accentColor))
                        }
                        FolderHint()
                        Text("1. Installiere Scriptable auf dem iPhone oder iPad und öffne es einmal.\n2. Schalte dort und auf diesem Mac iCloud Drive ein (gleicher Apple Account).\n3. Warte kurz, bis der Ordner „Scriptable“ in iCloud Drive erscheint.")
                            .font(.callout)
                        HStack {
                            Button("Scriptable-Ordner suchen") {
                                searched = true
                                model.setFolder(nil)
                            }
                            .buttonStyle(.borderedProminent)
                            Link("Scriptable im App Store", destination: URL(string: "https://apps.apple.com/app/scriptable/id1405459188")!)
                            Spacer()
                        }
                        if searched && model.folderMissing && lostFolder == nil {
                            Label("Noch nicht gefunden.", systemImage: "icloud.slash").font(.callout).foregroundStyle(.orange)
                        }
                    }
                    .padding(8)
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Nur auf diesem Mac", systemImage: "laptopcomputer").font(.headline)
                        Text("Du brauchst Scriptable dafür nicht. Umstellen kannst du später in den Einstellungen.")
                            .font(.callout).foregroundStyle(.secondary)
                        Toggle("Beispiele dazulegen", isOn: $examples)
                        HStack {
                            Button("Ordner „ScriptX“ anlegen") { use(ScriptXRoots.ownFolder) }
                                .help(ScriptXRoots.ownFolder)
                            Button("Anderen Ordner wählen …") {
                                if let path = FolderPicker.choose() { use(path) }
                            }
                            Spacer()
                        }
                        if let error { Text(error).font(.callout).foregroundStyle(.red) }
                    }
                    .padding(8)
                }
            }
            .frame(maxWidth: 560)
            .padding(32)
            .frame(maxWidth: .infinity)
        }
    }

    private func use(_ path: String) {
        do {
            // Der Scriptable-Ordner gehört auch den anderen Geräten: dort keine Beispiele ablegen.
            let shared = ScriptXRoots.clean(path) == ScriptXRoots.clean(ScriptXRoots.scriptableICloudFolder)
            try model.useOwnFolder(path, examples: examples && !shared)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Hinweis: für iPhone und iPad den Scriptable-Ordner nehmen.
struct FolderHint: View {
    var body: some View {
        Text("Wenn du deine Scripts auch auf iPhone oder iPad nutzt, empfehlen wir den Scriptable-Ordner in iCloud Drive: Alle Geräte arbeiten dann mit denselben Scripts.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

@MainActor
enum FolderPicker {
    static func choose(message: String = String(localized: "In welchem Ordner liegen deine Scripts?")) -> String? {
        let p = NSOpenPanel()
        p.canChooseFiles = false
        p.canChooseDirectories = true
        p.canCreateDirectories = true
        p.prompt = String(localized: "Auswählen")
        p.message = message
        return p.runModal() == .OK ? p.url?.path : nil
    }
}

/// „Neues Script“: Name und Vorlage.
struct NewScriptSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var template = ScriptTemplate.empty
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Neues Script").font(.headline)
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit(create)
                .onChange(of: name) { error = nil }
            Picker("Vorlage", selection: $template) {
                ForEach(ScriptTemplate.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            if let error {
                Text(error).font(.callout).foregroundStyle(.red)
            } else {
                Text(model.roots.isScriptableFolder ? "Wird im Scriptable-Ordner in iCloud Drive gesichert und erscheint auch auf iPhone und iPad."
                     : "Wird in „\((model.roots.icloud as NSString).lastPathComponent)“ gesichert.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Abbrechen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Anlegen", action: create).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private func create() {
        do {
            try model.createScript(named: name, template: template)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
