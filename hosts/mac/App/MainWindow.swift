import AppKit
import SwiftUI

/// Das Hauptfenster. Bewusst ein NSWindow und keine SwiftUI-Szene: Eine Szene öffnet sich bei jedem Start, und nach einem
/// Start ohne Fenster (Anmeldung, Adresse, Kurzbefehl) ließe sie sich nicht von außerhalb einer View öffnen.
@MainActor
final class MainWindow {
    static let shared = MainWindow()
    private var window: NSWindow?

    func show() {
        NSApp.setActivationPolicy(.regular)
        let w = window ?? make()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    private func make() -> NSWindow {
        let model = AppModel.shared
        let content = NSHostingController(rootView: ContentView()
            .environmentObject(model)
            .environmentObject(model.widgets)
            .frame(minWidth: 760, minHeight: 460)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.reload() })
        content.sceneBridgingOptions = [.toolbars, .title]
        let w = NSWindow(contentViewController: content)
        w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        w.toolbarStyle = .unified
        w.title = "ScriptX"
        w.isReleasedWhenClosed = false
        w.setContentSize(NSSize(width: 1040, height: 740))
        w.center()
        w.setFrameAutosaveName("main")
        return w
    }
}
