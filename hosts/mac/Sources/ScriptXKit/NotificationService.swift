import Foundation
import UserNotifications

/// Mitteilungen (sys.notify, sys.notifications, sys.notifyRemove); Form der Daten: docs/host-api.md.
public protocol NotificationService: AnyObject, Sendable {
    func call(_ name: String, _ params: [String: Any], done: @escaping @Sendable (Result<Any?, Error>) -> Void)
}

public enum NotificationServices {
    /// In der App die Mitteilungszentrale; die CLI hat kein App-Bündel und darf sie nicht benutzen.
    public static func standard() -> NotificationService {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app")
            ? MacNotificationService.shared : CommandLineNotificationService()
    }
}

/// Was beim Antippen einer Mitteilung zu tun ist.
public struct NotificationTap: Sendable, Equatable {
    /// Zu öffnende Adresse (openURL der Mitteilung bzw. der Taste); hat Vorrang vor `scriptName`.
    public let openURL: String?
    public let scriptName: String?
    /// Die Mitteilung selbst als JSON (→ args.notification).
    public let notificationJSON: String
}

/// Mitteilungszentrale von macOS.
public final class MacNotificationService: NSObject, NotificationService, UNUserNotificationCenterDelegate, @unchecked Sendable {
    public static let shared = MacNotificationService()

    private static let payloadKey = "scriptx"
    private var onTap: (@MainActor @Sendable (NotificationTap) -> Void)?
    private var center: UNUserNotificationCenter { .current() }

    /// Beim App-Start aufrufen (vor dem Ende des Starts), damit auch das Antippen ankommt, das die App gestartet hat.
    public func activate(onTap: @escaping @MainActor @Sendable (NotificationTap) -> Void) {
        self.onTap = onTap
        center.delegate = self
    }

    public func call(_ name: String, _ params: [String: Any], done: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        switch name {
        case "sys.notify": schedule(params, done)
        case "sys.notifications": list(params, done)
        case "sys.notifyRemove": remove(params, done)
        default: done(.failure(WireError("unknown_call", "Unbekannter Host-Aufruf: \(name)")))
        }
    }

    private func schedule(_ p: [String: Any], _ done: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        let id = (p["id"] as? String) ?? UUID().uuidString
        let category = Self.category(p)
        let content = Self.content(p)
        let request = UncheckedBox(value: UNNotificationRequest(identifier: id, content: content, trigger: Self.trigger(p)))
        let categoryBox = UncheckedBox(value: category)
        center.requestAuthorization(options: [.alert, .sound, .badge]) { [center] granted, error in
            guard granted else {
                let detail = error.map { " (\($0.localizedDescription))" } ?? ""
                done(.failure(WireError("host_error", "Mitteilungen sind für ScriptX nicht erlaubt – Systemeinstellungen › Mitteilungen › ScriptX\(detail).")))
                return
            }
            let add: @Sendable () -> Void = {
                center.add(request.value) { error in
                    if let error { done(.failure(WireError("host_error", raw: error.localizedDescription))) } else { done(.success(["id": id])) }
                }
            }
            guard let category = categoryBox.value else { add(); return }
            center.getNotificationCategories { existing in
                center.setNotificationCategories(existing.union([category]))
                add()
            }
        }
    }

    private func list(_ p: [String: Any], _ done: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        if p["state"] as? String == "delivered" {
            center.getDeliveredNotifications { list in
                done(.success(["notifications": list.map { Self.describe($0.request, delivered: $0.date) }]))
            }
        } else {
            center.getPendingNotificationRequests { list in
                done(.success(["notifications": list.map { Self.describe($0, delivered: nil) }]))
            }
        }
    }

    private func remove(_ p: [String: Any], _ done: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        let ids = p["ids"] as? [String]
        if p["state"] as? String == "delivered" {
            if let ids { center.removeDeliveredNotifications(withIdentifiers: ids) } else { center.removeAllDeliveredNotifications() }
        } else {
            if let ids { center.removePendingNotificationRequests(withIdentifiers: ids) } else { center.removeAllPendingNotificationRequests() }
        }
        done(.success(nil))
    }

    // MARK: Umwandlung (ohne Mitteilungszentrale, testbar)

    static func content(_ p: [String: Any]) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = (p["title"] as? String) ?? ""
        c.subtitle = (p["subtitle"] as? String) ?? ""
        c.body = (p["body"] as? String) ?? ""
        // macOS kennt die Scriptable-Töne nicht – jeder gesetzte Ton ist der Standardton
        if p["sound"] is String { c.sound = .default }
        if let badge = p["badge"] as? NSNumber { c.badge = badge }
        if let thread = p["threadId"] as? String, !thread.isEmpty { c.threadIdentifier = thread }
        if let category = category(p) { c.categoryIdentifier = category.identifier }
        // Die ganze Mitteilung mitgeben: für Notification.allPending() und fürs Antippen
        if let data = try? JSONSerialization.data(withJSONObject: p) {
            c.userInfo = [payloadKey: String(decoding: data, as: UTF8.self)]
        }
        return c
    }

    private static func actions(_ p: [String: Any]) -> [[String: Any]] { p["actions"] as? [[String: Any]] ?? [] }

    /// Tasten einer Mitteilung; gleiche Tasten ergeben dieselbe Kategorie.
    static func category(_ p: [String: Any]) -> UNNotificationCategory? {
        let list = actions(p)
        guard !list.isEmpty else { return nil }
        let buttons = list.enumerated().map { i, a in
            UNNotificationAction(identifier: "action\(i)", title: (a["title"] as? String) ?? "",
                                 options: (a["destructive"] as? Bool) == true ? [.destructive, .foreground] : [.foreground])
        }
        let id = "scriptx." + list.map { "\($0["title"] as? String ?? "")|\(($0["destructive"] as? Bool) == true)" }.joined(separator: "|")
        return UNNotificationCategory(identifier: id, actions: buttons, intentIdentifiers: [])
    }

    static func trigger(_ p: [String: Any], now: Date = Date()) -> UNNotificationTrigger? {
        guard let t = p["trigger"] as? [String: Any] else { return nil }
        if t["type"] as? String == "date" {
            guard let ms = (t["date"] as? NSNumber)?.doubleValue else { return nil }
            let date = Date(timeIntervalSince1970: ms / 1000)
            guard date > now else { return nil } // schon vorbei → sofort
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            return UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        }
        var parts = DateComponents()
        parts.weekday = (t["weekday"] as? NSNumber)?.intValue
        parts.hour = (t["hour"] as? NSNumber)?.intValue
        parts.minute = (t["minute"] as? NSNumber)?.intValue
        return UNCalendarNotificationTrigger(dateMatching: parts, repeats: (t["repeats"] as? Bool) ?? false)
    }

    static func payload(_ content: UNNotificationContent) -> [String: Any] {
        guard let json = content.userInfo[payloadKey] as? String else { return [:] }
        return (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
    }

    static func describe(_ request: UNNotificationRequest, delivered: Date?) -> [String: Any] {
        var p = payload(request.content)
        p["id"] = request.identifier
        p["title"] = request.content.title
        p["body"] = request.content.body
        let next = (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
        p["deliveryDate"] = delivered.map { $0.timeIntervalSince1970 * 1000 } ?? NSNull()
        p["nextTriggerDate"] = delivered == nil ? (next.map { $0.timeIntervalSince1970 * 1000 } ?? NSNull()) : NSNull()
        return p
    }

    /// Was beim Antippen (`actionIdentifier`) zu tun ist; nil = nur geschlossen.
    static func tap(_ content: UNNotificationContent, action: String) -> NotificationTap? {
        if action == UNNotificationDismissActionIdentifier { return nil }
        let p = payload(content)
        var url = p["openURL"] as? String
        if action.hasPrefix("action"), let i = Int(action.dropFirst(6)) {
            let list = actions(p)
            url = list.indices.contains(i) ? list[i]["url"] as? String : nil
        }
        let data = (try? JSONSerialization.data(withJSONObject: p)) ?? Data("{}".utf8)
        return NotificationTap(openURL: url, scriptName: p["scriptName"] as? String, notificationJSON: String(decoding: data, as: UTF8.self))
    }

    // MARK: UNUserNotificationCenterDelegate

    /// Auch zeigen, wenn ScriptX gerade vorn ist.
    public func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                       withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    public func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                       withCompletionHandler completionHandler: @escaping () -> Void) {
        if let tap = Self.tap(response.notification.request.content, action: response.actionIdentifier), let onTap {
            Task { @MainActor in onTap(tap) }
        }
        completionHandler()
    }
}

/// Mitteilungen aus der CLI: nur sofortige (über osascript), ohne Antippen, Tasten und Zeitplan.
public final class CommandLineNotificationService: NotificationService {
    public init() {}

    public func call(_ name: String, _ params: [String: Any], done: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        guard name == "sys.notify", !(params["trigger"] is [String: Any]) else {
            let what = name == "sys.notify" ? String(localized: "Geplante Mitteilungen", bundle: .module) : name
            done(.failure(WireError("unsupported", "\(what) nur in ScriptX.app", feature: "\(what) (nur in ScriptX.app)", platform: "mac (Kommandozeile)")))
            return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = Self.arguments(params)
        p.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        p.standardError = errors
        do {
            try p.run()
            let text = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            p.waitUntilExit()
            if p.terminationStatus == 0 { done(.success(["id": params["id"] ?? ""])) } else { done(.failure(WireError("host_error", "Mitteilung fehlgeschlagen: \(text)"))) }
        } catch {
            done(.failure(WireError("host_error", raw: error.localizedDescription)))
        }
    }

    /// Texte als Argumente übergeben, nicht in das AppleScript einsetzen.
    static func arguments(_ p: [String: Any]) -> [String] {
        let sound = p["sound"] is String ? " sound name \"default\"" : ""
        let script = "on run argv\ndisplay notification (item 1 of argv) with title (item 2 of argv) subtitle (item 3 of argv)\(sound)\nend run"
        return ["-e", script] + ["body", "title", "subtitle"].map { (p[$0] as? String) ?? "" }
    }
}
