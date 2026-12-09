import AppKit
import ScriptXKit
import ScriptXWidgetKit
import SwiftUI

@main
struct ScriptXApp: App {
    @StateObject private var model = AppModel()

    init() {
        // Auch ohne .app-Hülle (swift run) als normale App mit Dock-Symbol und Menü starten.
        NSApplication.shared.setActivationPolicy(.regular)
        DispatchQueue.main.async { NSApplication.shared.activate(ignoringOtherApps: true) }
    }

    var body: some Scene {
        WindowGroup("ScriptX") {
            ContentView()
                .environmentObject(model)
                .environmentObject(model.widgets)
                .frame(minWidth: 760, minHeight: 460)
                .onAppear {
                    model.reload()
                    model.widgets.start()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    model.reload()
                }
        }
        .commands {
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

                Button("Im Editor öffnen") {
                    if let s = model.selectedScript { model.openInEditor(s) }
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(model.selectedScript == nil)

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
