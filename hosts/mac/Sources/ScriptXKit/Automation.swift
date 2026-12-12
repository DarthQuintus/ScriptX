import Foundation

// Scripts ohne Widget automatisch laufen lassen (Abrundung 8): in der Menüleiste und nach Zeitplan oder Auslöser.
// Hier nur Daten und Rechnung (testbar); Anzeige und Zeitgeber leben in der App (MenuBarScripts, ScriptScheduler).

/// Menüleisten-Eintrag eines Scripts, wie ihn der Kern liefert (core/src/menubar.js, docs/host-api.md › Menüleiste).
public struct MenuBarContent: Codable, Equatable, Sendable {
    public var title: String
    public var symbol: String?
    /// Statt `title`: Datum (ms) im Stil `style` – nur, wenn der Eintrag aus einem Widget stammt.
    public var date: Double?
    public var style: String?
    public var items: [MenuBarItem]
    /// Gewünschter nächster Lauf (ms seit 1970), sonst nil.
    public var refreshAfter: Double?

    public init(title: String, symbol: String? = nil, items: [MenuBarItem] = [], refreshAfter: Double? = nil) {
        self.title = title
        self.symbol = symbol
        self.items = items
        self.refreshAfter = refreshAfter
    }

    /// Ohne Angabe des Scripts nach 5 Minuten neu, frühestens nach 30 Sekunden.
    public static let defaultInterval: TimeInterval = 5 * 60
    public static let minimumInterval: TimeInterval = 30

    public func nextRefresh(after now: Date) -> Date {
        guard let ms = refreshAfter else { return now.addingTimeInterval(Self.defaultInterval) }
        return max(Date(timeIntervalSince1970: ms / 1000), now.addingTimeInterval(Self.minimumInterval))
    }
}

public final class MenuBarItem: Codable, Equatable, @unchecked Sendable {
    public let title: String
    public let symbol: String?
    public let action: String?
    public let url: String?
    public let checked: Bool
    public let disabled: Bool
    public let separator: Bool
    public let date: Double?
    public let style: String?
    public let items: [MenuBarItem]?

    public init(title: String = "", symbol: String? = nil, action: String? = nil, url: String? = nil, checked: Bool = false,
                disabled: Bool = false, separator: Bool = false, items: [MenuBarItem]? = nil) {
        self.title = title
        self.symbol = symbol
        self.action = action
        self.url = url
        self.checked = checked
        self.disabled = disabled
        self.separator = separator
        self.date = nil
        self.style = nil
        self.items = items
    }

    public required init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        symbol = try c.decodeIfPresent(String.self, forKey: .symbol)
        action = try c.decodeIfPresent(String.self, forKey: .action)
        url = try c.decodeIfPresent(String.self, forKey: .url)
        checked = try c.decodeIfPresent(Bool.self, forKey: .checked) ?? false
        disabled = try c.decodeIfPresent(Bool.self, forKey: .disabled) ?? false
        separator = try c.decodeIfPresent(Bool.self, forKey: .separator) ?? false
        date = try c.decodeIfPresent(Double.self, forKey: .date)
        style = try c.decodeIfPresent(String.self, forKey: .style)
        items = try c.decodeIfPresent([MenuBarItem].self, forKey: .items)
    }

    public static func == (a: MenuBarItem, b: MenuBarItem) -> Bool {
        a.title == b.title && a.symbol == b.symbol && a.action == b.action && a.url == b.url && a.checked == b.checked
            && a.disabled == b.disabled && a.separator == b.separator && a.date == b.date && a.style == b.style && a.items == b.items
    }
}

extension MenuBarContent {
    /// Text eines Datums aus dem Widget (Stile wie in docs/widget-tree.md).
    public static func format(date ms: Double, style: String?, now: Date = Date(), locale: Locale = .current) -> String {
        let date = Date(timeIntervalSince1970: ms / 1000)
        switch style {
        case "time":
            return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale))
        case "relative", "offset", "timer":
            let f = RelativeDateTimeFormatter()
            f.locale = locale
            return f.localizedString(for: date, relativeTo: now)
        default:
            return date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
        }
    }

    /// Was oben in der Menüleiste steht (ohne Symbol).
    public func displayTitle(now: Date = Date()) -> String {
        if let date { return Self.format(date: date, style: style, now: now) }
        return title
    }
}

/// Anlass eines Laufs nach Zeitplan (→ args.trigger).
public enum ScheduleTrigger: String, Codable, Sendable {
    case interval, daily, launch, wake
}

/// Zeitplan eines Scripts: wiederholt (alle n Minuten oder täglich zu einer Uhrzeit) und/oder bei Ereignissen.
public struct ScriptSchedule: Codable, Equatable, Sendable {
    public enum Repeat: String, Codable, Sendable, CaseIterable { case never, interval, daily }

    public var repeats: Repeat = .never
    /// Abstand bei `.interval`, mindestens 1 Minute.
    public var intervalMinutes = 60
    /// Uhrzeit bei `.daily`.
    public var hour = 8
    public var minute = 0
    /// Wochentage bei `.daily` (1 = Sonntag … 7 = Samstag); leer = jeden Tag.
    public var weekdays: Set<Int> = []
    /// Beim Start von ScriptX.
    public var atLaunch = false
    /// Nach dem Aufwachen des Macs.
    public var afterWake = false

    public init() {}

    public var isActive: Bool { repeats != .never || atLaunch || afterWake }

    /// Nächster wiederkehrender Lauf nach `now`; `lastRun` = letzter Lauf nach Zeitplan (sonst der Start der Planung).
    public func nextRun(after now: Date, lastRun: Date, calendar: Calendar = .current) -> Date? {
        switch repeats {
        case .never:
            return nil
        case .interval:
            let step = TimeInterval(max(1, intervalMinutes) * 60)
            let next = lastRun.addingTimeInterval(step)
            // Verpasst (Mac schlief): einmal nachholen, nicht für jeden verpassten Abstand.
            return next > now ? next : now
        case .daily:
            var start = max(now, lastRun)
            // Höchstens 8 Tage suchen (alle Wochentage abgedeckt).
            for _ in 0..<8 {
                guard let candidate = calendar.nextDate(after: start, matching: DateComponents(hour: hour, minute: minute, second: 0),
                                                         matchingPolicy: .nextTime) else { return nil }
                if weekdays.isEmpty || weekdays.contains(calendar.component(.weekday, from: candidate)) { return candidate }
                start = candidate
            }
            return nil
        }
    }
}
