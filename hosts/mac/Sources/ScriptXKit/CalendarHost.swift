import EventKit
import Foundation
#if canImport(AppKit)
import AppKit
#endif

/// cal.* – Kalender und Erinnerungen über EventKit.
final class CalendarHost: @unchecked Sendable {
    private static let shared = EKEventStore()
    private var store: EKEventStore { Self.shared }

    func call(_ name: String, _ p: [String: Any]) throws -> Any? {
        switch name {
        case "cal.calendars":
            let type: EKEntityType = p.text("type") == "reminder" ? .reminder : .event
            try access(type)
            let standard = type == .event ? store.defaultCalendarForNewEvents : store.defaultCalendarForNewReminders()
            return ["calendars": calendars(type), "defaultId": wire(standard?.calendarIdentifier)]
        case "cal.events":
            try access(.event)
            return ["calendars": calendars(.event), "events": try events(p)]
        case "cal.reminders":
            try access(.reminder)
            return ["calendars": calendars(.reminder), "reminders": reminders(p)]
        default:
            throw WireError("unsupported", "\(name) nicht unterstützt", feature: name, platform: HostDispatcher.platform)
        }
    }

    func callSync(_ name: String, _ p: [String: Any]) throws -> Any? {
        switch name {
        case "cal.saveCalendar": return try saveCalendar(p)
        case "cal.removeCalendar":
            let c = try calendar(p.text("id"))
            try access(c.allowedEntityTypes.contains(.reminder) ? .reminder : .event)
            try store.removeCalendar(c, commit: true)
            return nil
        case "cal.saveEvent": return try saveEvent(p)
        case "cal.removeEvent":
            try access(.event)
            try store.remove(try event(p.text("id") ?? "", occurrence: p.date("occurrence")), span: .thisEvent, commit: true)
            return nil
        case "cal.saveReminder": return try saveReminder(p)
        case "cal.removeReminder":
            try access(.reminder)
            try store.remove(try reminder(p.text("id") ?? ""), commit: true)
            return nil
        default:
            throw WireError("unsupported", "\(name) nicht unterstützt", feature: name, platform: HostDispatcher.platform)
        }
    }

    // MARK: Erlaubnis

    /// Fragt beim ersten Mal nach und wartet auf die Antwort (nie auf dem Haupt-Thread).
    private func access(_ type: EKEntityType) throws {
        switch EKEventStore.authorizationStatus(for: type) {
        case .fullAccess: return
        case .notDetermined:
            let granted: Bool = MacSystemServices.wait { done in
                let answer: @Sendable (Bool, Error?) -> Void = { ok, _ in done(ok) }
                if type == .event { store.requestFullAccessToEvents(completion: answer) } else { store.requestFullAccessToReminders(completion: answer) }
            }
            if granted { store.reset(); return }
        default: break
        }
        throw type == .event ? MacSystemServices.denied("deine Kalender", "Kalender") : MacSystemServices.denied("deine Erinnerungen", "Erinnerungen")
    }

    // MARK: Kalender

    private func calendars(_ type: EKEntityType) -> [[String: Any]] {
        store.calendars(for: type).map { wireCalendar($0, type) }
    }

    private func wireCalendar(_ c: EKCalendar, _ type: EKEntityType) -> [String: Any] {
        let all: [(EKCalendarEventAvailabilityMask, String)] = [(.busy, "busy"), (.free, "free"), (.tentative, "tentative"), (.unavailable, "unavailable")]
        return [
            "id": c.calendarIdentifier, "type": type == .event ? "event" : "reminder", "title": c.title, "color": Self.hex(c.cgColor),
            "isSubscribed": c.isSubscribed, "allowsContentModifications": c.allowsContentModifications,
            "availabilities": all.filter { c.supportedEventAvailabilities.contains($0.0) }.map(\.1),
        ]
    }

    static func hex(_ color: CGColor?) -> String {
        guard let color, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = color.converted(to: space, intent: .defaultIntent, options: nil)?.components, c.count >= 3 else { return "#8E8E93" }
        return "#" + c.prefix(3).map { String(format: "%02X", Int((max(0, min(1, $0)) * 255).rounded())) }.joined()
    }

    static func color(_ hex: String) -> CGColor? {
        guard let v = UInt32(hex.replacingOccurrences(of: "#", with: "").prefix(6), radix: 16) else { return nil }
        return CGColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }

    private func calendar(_ id: String?) throws -> EKCalendar {
        guard let id, let c = store.calendar(withIdentifier: id) else { throw WireError("not_found", "Diesen Kalender gibt es nicht mehr.") }
        return c
    }

    /// nil = alle; unbekannte Kennungen fallen weg.
    private func calendars(_ ids: [String]?) -> [EKCalendar]? { ids.map { $0.compactMap { store.calendar(withIdentifier: $0) } } }

    private func saveCalendar(_ p: [String: Any]) throws -> Any? {
        let type: EKEntityType = p.text("type") == "reminder" ? .reminder : .event
        try access(type)
        let c: EKCalendar
        if let id = p.text("id") {
            c = try calendar(id)
        } else {
            c = EKCalendar(for: type, eventStore: store)
            let standard = type == .event ? store.defaultCalendarForNewEvents : store.defaultCalendarForNewReminders()
            guard let source = standard?.source ?? store.sources.first(where: { $0.sourceType == .calDAV || $0.sourceType == .local }) else {
                throw WireError("host_error", "Kein Konto für neue Kalender gefunden.")
            }
            c.source = source
        }
        if let t = p.text("title") { c.title = t }
        if let h = p.text("color"), let color = Self.color(h) { c.cgColor = color }
        try store.saveCalendar(c, commit: true)
        return wireCalendar(c, type)
    }

    // MARK: Termine

    private func events(_ p: [String: Any]) throws -> [[String: Any]] {
        guard let start = p.date("start"), let end = p.date("end") else { throw WireError("invalid_params", "Beginn und Ende fehlen.") }
        guard start < end else { return [] }
        let cals = calendars(p.texts("calendarIds"))
        if let cals, cals.isEmpty { return [] }
        // EventKit sucht höchstens vier Jahre am Stück ab.
        var found: [EKEvent] = []
        var from = start
        while from < end {
            let to = min(end, from.addingTimeInterval(3 * 365 * 86400))
            found += store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: cals))
            from = to
        }
        var seen = Set<String>()
        return found.filter { seen.insert("\($0.calendarItemIdentifier) \($0.startDate.timeIntervalSince1970)").inserted }
            .sorted { $0.startDate < $1.startDate }.map(wireEvent)
    }

    private func wireEvent(_ e: EKEvent) -> [String: Any] {
        let availability: [EKEventAvailability: String] = [.busy: "busy", .free: "free", .tentative: "tentative", .unavailable: "unavailable"]
        return [
            "id": wire(e.eventIdentifier), "title": e.title ?? "", "location": e.location ?? "", "notes": e.notes ?? "",
            "start": wireDate(e.startDate), "end": wireDate(e.endDate), "isAllDay": e.isAllDay,
            "availability": wire(availability[e.availability]), "timeZone": wire(e.timeZone?.identifier),
            "calendarId": wire(e.calendar?.calendarIdentifier), "occurrence": wire(occurrence(e)),
            "attendees": (e.attendees ?? []).map(Self.wireAttendee),
        ]
    }

    /// Kennzeichnet einen einzelnen Termin einer Serie.
    private func occurrence(_ e: EKEvent) -> Any? { e.hasRecurrenceRules || e.isDetached ? wireDate(e.occurrenceDate) : nil }

    private static func wireAttendee(_ a: EKParticipant) -> [String: Any] {
        let status: [EKParticipantStatus: String] = [.unknown: "unknown", .pending: "pending", .accepted: "accepted", .declined: "declined",
                                                     .tentative: "tentative", .delegated: "delegated", .completed: "completed", .inProcess: "inProcess"]
        let type: [EKParticipantType: String] = [.unknown: "unknown", .person: "person", .room: "room", .resource: "resource", .group: "group"]
        let role: [EKParticipantRole: String] = [.unknown: "unknown", .required: "required", .optional: "optional", .chair: "chair", .nonParticipant: "nonParticipant"]
        return ["isCurrentUser": a.isCurrentUser, "name": wire(a.name), "status": status[a.participantStatus] ?? "unknown",
                "type": type[a.participantType] ?? "unknown", "role": role[a.participantRole] ?? "unknown"]
    }

    /// Bei Serien genau den gemeinten Termin – nie ersatzweise den ersten der Serie.
    private func event(_ id: String, occurrence: Date?) throws -> EKEvent {
        if let o = occurrence {
            let near = store.events(matching: store.predicateForEvents(withStart: o.addingTimeInterval(-86400), end: o.addingTimeInterval(2 * 86400), calendars: nil))
            if let e = near.first(where: { $0.eventIdentifier == id && abs($0.occurrenceDate.timeIntervalSince(o)) < 1 }) { return e }
            if let e = store.event(withIdentifier: id), !e.hasRecurrenceRules { return e }
        } else if let e = store.event(withIdentifier: id) {
            return e
        }
        throw WireError("not_found", "Diesen Termin gibt es nicht mehr.")
    }

    private func saveEvent(_ p: [String: Any]) throws -> Any? {
        try access(.event)
        guard let start = p.date("start"), let end = p.date("end") else { throw WireError("invalid_params", "Beginn und Ende fehlen.") }
        guard end >= start else { throw WireError("invalid_params", "Das Ende des Termins liegt vor dem Beginn.") }
        let e = try p.text("id").map { try event($0, occurrence: p.date("occurrence")) } ?? EKEvent(eventStore: store)
        e.title = p.text("title") ?? ""
        e.location = p.text("location").flatMap { $0.isEmpty ? nil : $0 }
        e.notes = p.text("notes").flatMap { $0.isEmpty ? nil : $0 }
        e.isAllDay = p.flag("isAllDay")
        e.startDate = start
        e.endDate = end
        if let z = p.text("timeZone").flatMap(TimeZone.init(identifier:)) { e.timeZone = z }
        if let c = try calendarFor(p, current: e.calendar, standard: store.defaultCalendarForNewEvents) { e.calendar = c }
        let availability: [String: EKEventAvailability] = ["busy": .busy, "free": .free, "tentative": .tentative, "unavailable": .unavailable]
        if let a = p.text("availability").flatMap({ availability[$0] }), e.availability != .notSupported { e.availability = a }
        let changed = applyRecurrence(p, to: e)
        try store.save(e, span: changed ? .futureEvents : .thisEvent, commit: true)
        return ["id": wire(e.eventIdentifier), "occurrence": wire(occurrence(e))]
    }

    private func calendarFor(_ p: [String: Any], current: EKCalendar?, standard: EKCalendar?) throws -> EKCalendar? {
        if let id = p.text("calendarId") { return id == current?.calendarIdentifier ? nil : try calendar(id) }
        if current != nil { return nil }
        guard let standard else { throw WireError("host_error", "Kein Standardkalender eingestellt.") }
        return standard
    }

    // MARK: Erinnerungen

    private func reminders(_ p: [String: Any]) -> [[String: Any]] {
        let cals = calendars(p.texts("calendarIds"))
        if let cals, cals.isEmpty { return [] }
        let predicate: NSPredicate
        switch p.text("status") {
        case "completed": predicate = store.predicateForCompletedReminders(withCompletionDateStarting: nil, ending: nil, calendars: cals)
        case "incomplete": predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: cals)
        default: predicate = store.predicateForReminders(in: cals)
        }
        let box: UncheckedBox<[EKReminder]?> = MacSystemServices.wait { done in
            store.fetchReminders(matching: predicate) { done(UncheckedBox(value: $0)) }
        }
        return (box.value ?? []).map(wireReminder)
    }

    private func wireReminder(_ r: EKReminder) -> [String: Any] {
        let due = r.dueDateComponents
        return [
            "id": r.calendarItemIdentifier, "title": r.title ?? "", "notes": r.notes ?? "", "isCompleted": r.isCompleted, "priority": r.priority,
            "due": wireDate(due.flatMap { Calendar.current.date(from: $0) }), "dueIncludesTime": due.map { $0.hour != nil } ?? true,
            "completionDate": wireDate(r.completionDate), "creationDate": wireDate(r.creationDate),
            "calendarId": wire(r.calendar?.calendarIdentifier),
        ]
    }

    private func reminder(_ id: String) throws -> EKReminder {
        guard let r = store.calendarItem(withIdentifier: id) as? EKReminder else { throw WireError("not_found", "Diese Erinnerung gibt es nicht mehr.") }
        return r
    }

    private func saveReminder(_ p: [String: Any]) throws -> Any? {
        try access(.reminder)
        let r = try p.text("id").map(reminder) ?? EKReminder(eventStore: store)
        r.title = p.text("title") ?? ""
        r.notes = p.text("notes").flatMap { $0.isEmpty ? nil : $0 }
        r.priority = p.int("priority") ?? 0
        // Nur setzen, wenn es sich ändert – sonst verlöre eine erledigte Erinnerung ihr Erledigt-Datum.
        if r.isCompleted != p.flag("isCompleted") { r.isCompleted = p.flag("isCompleted") }
        r.dueDateComponents = p.date("due").map {
            Calendar.current.dateComponents(p.flag("dueIncludesTime") ? [.year, .month, .day, .hour, .minute, .second] : [.year, .month, .day], from: $0)
        }
        if let c = try calendarFor(p, current: r.calendar, standard: store.defaultCalendarForNewReminders()) { r.calendar = c }
        _ = applyRecurrence(p, to: r)
        try store.save(r, commit: true)
        return ["id": r.calendarItemIdentifier, "completionDate": wireDate(r.completionDate), "creationDate": wireDate(r.creationDate)]
    }

    // MARK: Wiederholungen

    private func applyRecurrence(_ p: [String: Any], to item: EKCalendarItem) -> Bool {
        guard let r = p["recurrence"] as? [String: Any] else { return false }
        if r.flag("clear") { item.recurrenceRules = nil }
        for rule in r.objects("add").compactMap(Self.rule) { item.addRecurrenceRule(rule) }
        return true
    }

    static func rule(_ r: [String: Any]) -> EKRecurrenceRule? {
        let frequencies: [String: EKRecurrenceFrequency] = ["daily": .daily, "weekly": .weekly, "monthly": .monthly, "yearly": .yearly]
        guard let f = r.text("frequency").flatMap({ frequencies[$0] }) else { return nil }
        func numbers(_ key: String, _ allowed: ClosedRange<Int>) -> [NSNumber]? {
            let list = ((r[key] as? [NSNumber]) ?? []).filter { allowed.contains($0.intValue) && $0.intValue != 0 }
            return list.isEmpty ? nil : list
        }
        let days = numbers("daysOfTheWeek", 1...7)?.compactMap { EKWeekday(rawValue: $0.intValue) }.map { EKRecurrenceDayOfWeek($0) }
        let end = r.date("endDate").map { EKRecurrenceEnd(end: $0) } ?? r.int("count").map { EKRecurrenceEnd(occurrenceCount: max(1, $0)) }
        return EKRecurrenceRule(recurrenceWith: f, interval: max(1, r.int("interval") ?? 1), daysOfTheWeek: days,
                                daysOfTheMonth: numbers("daysOfTheMonth", -31...31), monthsOfTheYear: numbers("monthsOfTheYear", 1...12),
                                weeksOfTheYear: numbers("weeksOfTheYear", -53...53), daysOfTheYear: numbers("daysOfTheYear", -366...366),
                                setPositions: numbers("setPositions", -366...366), end: end)
    }
}
