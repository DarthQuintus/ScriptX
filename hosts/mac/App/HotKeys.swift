import AppKit
import Carbon.HIToolbox
import ScriptXKit

/// Ein Tastenkürzel (gilt systemweit).
struct HotKey: Codable, Equatable {
    var keyCode: UInt32
    var carbonModifiers: UInt32
    var label: String

    /// nil, wenn die Taste allein (ohne ⌘, ⌥ oder ⌃) gedrückt wurde – das würde sie überall sonst blockieren. Ausnahme: F-Tasten.
    init?(event: NSEvent) {
        let flags = event.modifierFlags
        let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12,
                            kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
        let fIndex = functionKeys.firstIndex(of: Int(event.keyCode))
        guard fIndex != nil || !flags.intersection([.command, .option, .control]).isEmpty else { return nil }
        var mods: UInt32 = 0
        var text = ""
        if flags.contains(.control) { mods |= UInt32(controlKey); text += "⌃" }
        if flags.contains(.option) { mods |= UInt32(optionKey); text += "⌥" }
        if flags.contains(.shift) { mods |= UInt32(shiftKey); text += "⇧" }
        if flags.contains(.command) { mods |= UInt32(cmdKey); text += "⌘" }
        let names = [kVK_Space: "Leertaste", kVK_Return: "↩", kVK_Tab: "⇥", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
        keyCode = UInt32(event.keyCode)
        carbonModifiers = mods
        label = text + (fIndex.map { "F\($0 + 1)" } ?? names[Int(event.keyCode)]
            ?? event.characters(byApplyingModifiers: [])?.uppercased() ?? String(localized: "Taste \(event.keyCode)"))
    }
}

/// Systemweite Tastenkürzel für Scripts (Carbon RegisterEventHotKey: braucht keine Bedienungshilfen-Freigabe).
@MainActor
final class HotKeyCenter: ObservableObject {
    static let shared = HotKeyCenter()
    private static let key = "hotKeys"
    private static let signature: OSType = 0x5343_5258 // "SCRX"

    /// Script-Name → Kürzel
    @Published private(set) var keys: [String: HotKey] = [:]
    /// Kürzel, die sich nicht anmelden ließen (schon vergeben).
    @Published private(set) var failed: Set<String> = []

    private var refs: [EventHotKeyRef] = []
    private var names: [UInt32: String] = [:]
    private var handlerInstalled = false

    func start() {
        if let data = UserDefaults.standard.data(forKey: Self.key), let saved = try? JSONDecoder().decode([String: HotKey].self, from: data) {
            keys = saved
        }
        register()
    }

    func set(_ hotKey: HotKey?, for script: String) {
        if let hotKey { for (other, k) in keys where k.keyCode == hotKey.keyCode && k.carbonModifiers == hotKey.carbonModifiers { keys[other] = nil } }
        keys[script] = hotKey
        UserDefaults.standard.set(try? JSONEncoder().encode(keys), forKey: Self.key)
        register()
    }

    /// Alle Kürzel abmelden, z. B. während ein neues aufgenommen wird.
    func suspend() {
        for r in refs { UnregisterEventHotKey(r) }
        refs = []
        names = [:]
    }

    func register() {
        suspend()
        installHandler()
        failed = []
        var id: UInt32 = 0
        for (script, k) in keys {
            id += 1
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(k.keyCode, k.carbonModifiers, EventHotKeyID(signature: Self.signature, id: id),
                                             GetEventDispatcherTarget(), 0, &ref)
            if status == noErr, let ref {
                refs.append(ref)
                names[id] = script
            } else {
                failed.insert(script)
            }
        }
    }

    private func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let number = id.id
            MainActor.assumeIsolated { HotKeyCenter.shared.pressed(number) }
            return noErr
        }, 1, &spec, nil, nil)
    }

    private func pressed(_ id: UInt32) {
        guard let script = names[id] else { return }
        Task { _ = await AppModel.shared.runScript(named: script, origin: .user) }
    }
}
