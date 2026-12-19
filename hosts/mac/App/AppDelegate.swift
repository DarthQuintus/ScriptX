import AppKit
import ScriptXKit
import ScriptXWidgetKit
import ServiceManagement

/// Anbindung an das System: scriptx://-Adressen, Mitteilungen, Start bei Anmeldung, Dock-Symbol.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel { .shared }

    func applicationWillFinishLaunching(_ notification: Notification) {
        CallbackCenter.shared.isActive = true
        ScriptTrust.installAIPermission()
        ScriptTrust.installMCPPermission()
        Secrets.install()
        MacNotificationService.shared.activate { [weak self] tap in self?.model.handle(tap) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(windowClosed), name: NSWindow.willCloseNotification, object: nil)
        center.addObserver(self, selector: #selector(windowOpened), name: NSWindow.didBecomeKeyNotification, object: nil)
        // Fenster nur beim normalen Start – nicht bei Anmeldung, scriptx://-Adresse, Kurzbefehl oder angetippter Mitteilung.
        // (launchIsDefaultUserInfoKey taugt dafür nicht: Es ist auch bei wiederhergestelltem Zustand false.)
        let atLogin = Self.launchedAtLogin
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
            if !atLogin && !model.startedByRequest {
                model.showMainWindow()
                HelpWindow.showOnceIfNeeded()
            } else if AppSettings.showMenuBar && !NSApp.windows.contains(where: { Self.isRegular($0) && $0.isVisible }) {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        // Dateien (Finder „Öffnen mit“, aufs Dock-Symbol gezogen) importieren, Adressen wie scriptx:// ausführen.
        for url in urls {
            if url.isFileURL { model.start(); ScriptSharing.importFile(url) } else { model.handle(url) }
        }
    }

    /// ScriptX läuft ohne Fenster weiter (Widgets, Tastenkürzel, Kurzbefehle).
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { model.showMainWindow() }
        return true
    }

    /// Ungesicherte Änderungen im Editor: vor dem Beenden fragen.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let editor = ScriptEditor.shared
        let paths = editor.dirtyPaths
        guard !paths.isEmpty else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = String(localized: "Änderungen sichern?")
        let names = paths.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension }.joined(separator: ", ")
        alert.informativeText = String(localized: "Ungesichert: \(names)")
        alert.addButton(withTitle: String(localized: "Sichern"))
        alert.addButton(withTitle: String(localized: "Abbrechen"))
        alert.addButton(withTitle: String(localized: "Verwerfen")).hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            let failed = paths.filter { !editor.save($0) }
            guard let first = failed.first else { return .terminateNow }
            model.page = .editor
            model.selection = first // der Hinweisbalken dort zeigt, warum
            UserDefaults.standard.set(true, forKey: AppSettings.editorKey)
            model.showMainWindow()
            return .terminateCancel
        case .alertThirdButtonReturn: return .terminateNow
        default: return .terminateCancel
        }
    }

    // MARK: Dock-Symbol nur bei offenem Fenster

    @objc private func windowOpened(_ n: Notification) {
        guard let w = n.object as? NSWindow, Self.isRegular(w), w.isVisible else { return }
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
    }

    @objc private func windowClosed(_ n: Notification) {
        let closing = n.object as? NSWindow
        DispatchQueue.main.async {
            let open = NSApp.windows.contains { $0 !== closing && Self.isRegular($0) && ($0.isVisible || $0.isMiniaturized) }
            // Ohne Menüleisten-Symbol bleibt das Dock-Symbol, sonst käme man nicht mehr an ScriptX heran.
            if !open && AppSettings.showMenuBar { NSApp.setActivationPolicy(.accessory) }
        }
    }

    private static func isRegular(_ w: NSWindow) -> Bool {
        w.styleMask.contains(.titled) && !(w is NSPanel)
    }

    private static var launchedAtLogin: Bool {
        guard let e = NSAppleEventManager.shared().currentAppleEvent, e.eventID == AEEventID(kAEOpenApplication) else { return false }
        return e.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }
}

/// Einstellungen der App (UserDefaults).
enum AppSettings {
    static let menuBarKey = "showMenuBar"
    static let editorKey = "showEditor"
    static var showMenuBar: Bool { UserDefaults.standard.object(forKey: menuBarKey) as? Bool ?? true }
    /// Aussehen des Menüs am ScriptX-Symbol in der Menüleiste (`MenuBarStyle`).
    static let menuBarStyleKey = "menuBarStyle"

    /// Einstellungsfenster öffnen – auch aus dem Hauptfenster, das keine SwiftUI-Szene ist und daher kein
    /// `openSettings` bekommt. Der Eintrag „Einstellungen …“ im App-Menü kommt von der Settings-Szene.
    @MainActor static func openSettings() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        guard let item = NSApp.mainMenu?.items.first?.submenu?.items.first(where: { $0.keyEquivalent == "," && $0.keyEquivalentModifierMask == .command }),
              let action = item.action else { return }
        NSApp.sendAction(action, to: item.target, from: item)
    }

    /// Start bei Anmeldung (Systemeinstellungen › Allgemein › Anmeldeobjekte).
    static var loginItem: SMAppService.Status { SMAppService.mainApp.status }
    static func setLoginItem(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}
