#if os(macOS)
import Darwin
import Foundation
import Security

/// Nach einem Update läuft die Widget-Erweiterung der alten Version oft weiter. macOS lehnt dann jede Anzeige ab
/// („Bundle version did not match“), und alle Widgets bleiben leer oder stehen. Beendet, startet macOS sie bei Bedarf neu.
public enum StaleWidgetExtension {
    static let processName = "ScriptXWidget"

    /// Beendet Erweiterungen, deren Programm inzwischen ersetzt wurde; true, wenn eine beendet wurde. Nicht auf dem Haupt-Thread aufrufen.
    @discardableResult
    public static func terminate() -> Bool {
        terminate(named: processName)
    }

    static func terminate(named name: String) -> Bool {
        let stale = processes(named: name).filter(isReplaced)
        return stale.filter { kill($0, SIGTERM) == 0 }.count > 0
    }

    /// Eigene Prozesse mit genau diesem Programmnamen.
    static func processes(named name: String) -> [pid_t] {
        let size = Int32(MemoryLayout<pid_t>.stride)
        // Etwas Luft, falls gerade Prozesse dazukommen
        var pids = [pid_t](repeating: 0, count: Int(max(0, proc_listpids(UInt32(PROC_UID_ONLY), getuid(), nil, 0)) / size) + 64)
        let used = proc_listpids(UInt32(PROC_UID_ONLY), getuid(), &pids, Int32(pids.count) * size)
        guard used > 0 else { return [] }
        return pids.prefix(Int(used / size)).filter { pid in
            var buffer = [CChar](repeating: 0, count: 256)
            return pid > 0 && proc_name(pid, &buffer, UInt32(buffer.count)) > 0 && String(cString: buffer) == name
        }
    }

    /// Passt das laufende Programm nicht mehr zu dem auf der Platte? Bei jedem anderen Ergebnis false: im Zweifel nichts beenden.
    static func isReplaced(_ pid: pid_t) -> Bool {
        var code: SecCode?
        let attributes = [kSecGuestAttributePid: NSNumber(value: pid)] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code else { return false }
        return SecCodeCheckValidity(code, [], nil) == errSecCSStaticCodeChanged
    }
}
#endif
