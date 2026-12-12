import AppKit
import ScriptXKit
import ScriptXWidgetKit
import SwiftUI

@main
struct ScriptXApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var model = AppModel.shared
    @AppStorage(AppSettings.editorKey) private var showEditor = true
    @AppStorage(AppSettings.menuBarKey) private var showMenuBar = true

    var body: some Scene {
        MenuBarExtra("ScriptX", image: "MenuBarIcon", isInserted: $showMenuBar) {
            MenuBarMenu().environmentObject(model)
        }
        Settings {
            SettingsView().environmentObject(model)
        }
        .commands {
            CommandGroup(replacing: .help) {
                Button("Was ist auf dem Mac anders?") { HelpWindow.show() }
                Link("Scriptable-Dokumentation", destination: URL(string: "https://docs.scriptable.app")!)
                Divider()
                Link("ScriptX auf GitHub", destination: URL(string: "https://github.com/DarthQuintus/ScriptX")!)
                Link("Datenschutz", destination: URL(string: "https://github.com/DarthQuintus/ScriptX/blob/main/docs/datenschutz.md")!)
            }
            CommandGroup(after: .appInfo) {
                Button("Nach Updates suchen …") { Updates.shared.checkAndShow() }
            }
            CommandGroup(after: .windowArrangement) {
                Button("ScriptX-Fenster") { model.showMainWindow() }
                    .keyboardShortcut("0", modifiers: .command)
            }
            CommandGroup(before: .sidebar) {
                Button("Alle Scripts") { show(.scripts) }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Galerie") { show(.gallery) }
                    .keyboardShortcut("2", modifiers: .command)
                Divider()
            }
            CommandGroup(replacing: .newItem) {
                Button("Neues Script …") { model.newScript() }
                    .keyboardShortcut("n", modifiers: .command)
                    .disabled(model.folderMissing)
                Button("Script importieren …") { ScriptSharing.importWithPanel() }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                    .disabled(model.folderMissing)
            }
            CommandGroup(replacing: .saveItem) {
                Button("Sichern") {
                    if let s = model.selectedScript { ScriptEditor.shared.save(s.path) }
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(model.selectedScript == nil)
            }
            CommandMenu("Script") {
                Button("Ausführen") {
                    if let s = model.selectedScript { model.run(s) }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(model.selectedScript == nil)

                Button("Konsole leeren") {
                    if let s = model.selectedScript { model.clearLog(for: s) }
                }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(model.selectedScript == nil)

                Divider()

                Toggle("Editor anzeigen", isOn: $showEditor)
                    .keyboardShortcut("e", modifiers: .command)
                    .disabled(model.selectedScript == nil)

                Button("Aussehen …") { model.lookScript = model.selectedScript }
                    .disabled(model.selectedScript == nil)

                Button("Automatisch ausführen …") { model.automationScript = model.selectedScript }
                    .disabled(model.selectedScript == nil)

                Button("Versionsverlauf …") { model.historyScript = model.selectedScript }
                    .keyboardShortcut("y", modifiers: [.command, .shift])
                    .disabled(model.selectedScript == nil)

                Button("Fehlerbericht kopieren …") { model.reportScript = model.selectedScript }
                    .disabled(model.selectedScript == nil)

                Button("Exportieren …") { if let s = model.selectedScript { ScriptSharing.exportWithPanel(s) } }
                    .disabled(model.selectedScript == nil)

                if let s = model.selectedScript { ExternalEditorButtons(path: s.path) }

                Button("Im Finder zeigen") {
                    if let s = model.selectedScript { model.revealInFinder(s) }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(model.selectedScript == nil)

                Button("In den Papierkorb legen …") { model.scriptToDelete = model.selectedScript }
                    .disabled(model.selectedScript == nil)

                Divider()

                Button("Scripts neu laden") { model.reload() }
                    .keyboardShortcut("l", modifiers: [.command, .shift])

                Divider()

                Menu("Widget-Vorschau") {
                    ForEach([WidgetFamilyName.small, .medium, .large, .extraLarge], id: \.self) { f in
                        Button(f.title) { if let s = model.selectedScript { model.previewWidget(s, family: f) } }
                    }
                }
                .disabled(model.selectedScript == nil)

                Button("Widgets auf dem Schreibtisch aktualisieren") { model.widgets.refreshNow() }
            }
        }
    }

    private func show(_ page: AppModel.Page) {
        model.page = page
        model.showMainWindow()
    }
}
