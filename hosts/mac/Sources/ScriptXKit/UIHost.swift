import Foundation

/// Sendet ein Ereignis (web.request, ui.tableSelect …) an den Kern.
public typealias HostEventSink = @Sendable (_ event: String, _ data: [String: Any]) -> Void

/// Oberfläche eines Laufs: ui.* und web.*. Austauschbar, damit Tests ohne Fenster auskommen.
/// Jede Engine bekommt ihre eigene Instanz; `closeAll()` räumt am Ende des Laufs auf.
public protocol UIHost: AnyObject, Sendable {
    /// Asynchrone Aufrufe; `done` genau einmal aufrufen (beliebiger Thread).
    func call(_ name: String, _ params: [String: Any], done: @escaping @Sendable (Result<Any?, Error>) -> Void)
    /// Synchrone Aufrufe (ui.tableUpdate, web.allowRequest); dürfen nicht auf den Haupt-Thread warten.
    func callSync(_ name: String, _ params: [String: Any]) throws -> Any?
    /// Schließt alle Fenster des Laufs und beendet offene Aufrufe.
    func closeAll()
}

/// Erzeugt die Oberfläche für eine Engine.
public typealias UIHostFactory = @Sendable (_ emit: @escaping HostEventSink) -> UIHost

/// JSON-Werte (nur Foundation-Typen) über Thread-Grenzen reichen.
struct UncheckedBox<T>: @unchecked Sendable {
    let value: T
}
