import Foundation

/// Kalender, Erinnerungen, Kontakte, Standort, Sprache und Fotos (cal.*, contacts.*, sys.location …); Form der Daten: docs/host-api.md.
/// Je Engine eine Instanz. macOS fragt erst, wenn ein Script die Funktion wirklich benutzt.
public protocol SystemServices: AnyObject, Sendable {
    /// Welche der Fähigkeiten calendar, contacts, location, speech, photosRead es gibt.
    var capabilities: [String] { get }
    func callSync(_ name: String, _ params: [String: Any]) throws -> Any?
    func call(_ name: String, _ params: [String: Any], done: @escaping @Sendable (Result<Any?, Error>) -> Void)
    /// Der Lauf ist zu Ende: Vorlesen und Diktat beenden.
    func endRun()
}

public final class MacSystemServices: SystemServices, @unchecked Sendable {
    private let calendar = CalendarHost()
    private let contacts = ContactsHost()
    private let speech = SpeechHost()

    public init() {}

    /// Ohne Begründung in der Info.plist beendet macOS den Prozess beim ersten Zugriff – die CLI kann darum nur vorlesen.
    static func mayUse(_ key: String) -> Bool { Bundle.main.object(forInfoDictionaryKey: key) != nil }

    public var capabilities: [String] { Self.capabilities(Self.mayUse) }

    static func capabilities(_ mayUse: (String) -> Bool) -> [String] {
        var caps = ["speech"]
        if mayUse("NSCalendarsFullAccessUsageDescription") && mayUse("NSRemindersFullAccessUsageDescription") { caps.append("calendar") }
        if mayUse("NSContactsUsageDescription") { caps.append("contacts") }
        if mayUse("NSLocationUsageDescription") { caps.append("location") }
        if mayUse("NSPhotoLibraryUsageDescription") { caps.append("photosRead") }
        return caps
    }

    static func isCall(_ name: String) -> Bool {
        name.hasPrefix("cal.") || name.hasPrefix("contacts.")
            || ["sys.location", "sys.geocode", "sys.speak", "sys.dictate", "sys.photosLatest", "sys.photosRemove"].contains(name)
    }

    private func require(_ capability: String, _ name: String) throws {
        guard capabilities.contains(capability) else {
            throw WireError("unsupported", "\(name) gibt es nur in der App ScriptX, nicht im Terminal.", feature: name, platform: HostDispatcher.platform)
        }
    }

    public func callSync(_ name: String, _ p: [String: Any]) throws -> Any? {
        try require("calendar", name)
        return try calendar.callSync(name, p)
    }

    public func call(_ name: String, _ p: [String: Any], done: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        do {
            switch name {
            case _ where name.hasPrefix("cal."):
                try require("calendar", name)
                done(.success(try calendar.call(name, p)))
            case _ where name.hasPrefix("contacts."):
                try require("contacts", name)
                done(.success(try contacts.call(name, p)))
            case "sys.location":
                try require("location", name)
                LocationRequest.start(accuracy: p.text("accuracy"), done: done)
            case "sys.geocode":
                LocationRequest.geocode(p, done: done)
            case "sys.speak":
                speech.speak(p.text("text") ?? "", done: done)
            case "sys.dictate":
                guard Self.mayUse("NSSpeechRecognitionUsageDescription"), Self.mayUse("NSMicrophoneUsageDescription") else {
                    try require("dictation", name)
                    return
                }
                speech.dictate(locale: p.text("locale"), done: done)
            case "sys.photosLatest", "sys.photosRemove":
                try require("photosRead", name)
                PhotosHost.call(name, kind: p.text("kind") ?? "photo", count: p.int("count") ?? 1, done: done)
            default:
                throw WireError("unsupported", "\(name) nicht unterstützt", feature: name, platform: HostDispatcher.platform)
            }
        } catch {
            done(.failure(error))
        }
    }

    public func endRun() { speech.cancel() }

    static func denied(_ what: String.LocalizationValue, _ pane: String.LocalizationValue) -> WireError {
        let what = String(localized: what, bundle: .module), pane = String(localized: pane, bundle: .module)
        return WireError("cancelled", "ScriptX hat keinen Zugriff auf \(what) (Systemeinstellungen › Datenschutz & Sicherheit › \(pane)).")
    }

    /// Wartet auf eine asynchrone Antwort des Systems. Nie auf dem Haupt-Thread aufrufen.
    static func wait<T>(_ start: (@escaping @Sendable (T) -> Void) -> Void) -> T {
        let box = WaitBox<T>()
        let sem = DispatchSemaphore(value: 0)
        start { box.value = $0; sem.signal() }
        sem.wait()
        return box.value!
    }
}

private final class WaitBox<T>: @unchecked Sendable { var value: T? }

/// Zugriff auf JSON-Parameter; JSON-null zählt als „fehlt“.
extension Dictionary where Key == String, Value == Any {
    func text(_ key: String) -> String? { self[key] as? String }
    func number(_ key: String) -> Double? { (self[key] as? NSNumber)?.doubleValue }
    func int(_ key: String) -> Int? { (self[key] as? NSNumber)?.intValue }
    func flag(_ key: String) -> Bool { (self[key] as? NSNumber)?.boolValue ?? false }
    func texts(_ key: String) -> [String]? { self[key] as? [String] }
    func objects(_ key: String) -> [[String: Any]] { (self[key] as? [[String: Any]]) ?? [] }
    /// ms seit 1970
    func date(_ key: String) -> Date? { number(key).map { Date(timeIntervalSince1970: $0 / 1000) } }
}

/// ms seit 1970 oder JSON-null
func wireDate(_ d: Date?) -> Any { d.map { ($0.timeIntervalSince1970 * 1000).rounded() } ?? NSNull() }
func wire(_ v: Any?) -> Any { v ?? NSNull() }
