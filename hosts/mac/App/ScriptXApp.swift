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
        MenuBarExtra("ScriptX", systemImage: "curlybraces", isInserted: $showMenuBar) {
            MenuBarMenu().environmentObject(model)
        }
        Settings {
            SettingsView().environmentObject(model)
        }
        .commands {
            CommandGroup(after: .windowArrangement) {
                Button("ScriptX-Fenster") { model.showMainWindow() }
                    .keyboardShortcut("0", modifiers: .command)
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

                if let s = model.selectedScript { ExternalEditorButtons(path: s.path) }

                Button("Im Finder zeigen") {
                    if let s = model.selectedScript { model.revealInFinder(s) }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(model.selectedScript == nil)

                Divider()

                Button("Liste neu laden") { model.reload() }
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
}
