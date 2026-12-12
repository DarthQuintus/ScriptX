import Contacts
import Foundation

/// contacts.* – Kontakte. Das Notizfeld gibt macOS nur mit einer Sonderberechtigung von Apple heraus, es fehlt darum.
final class ContactsHost: @unchecked Sendable {
    /// Erst bei der ersten Benutzung: Schon das Anlegen nimmt Verbindung zum Adressbuch auf.
    private static let shared = CNContactStore()
    private var store: CNContactStore { Self.shared }

    /// Scriptable-Feld → Schlüssel in Contacts (nur Texte).
    private static let texts: [(String, ReferenceWritableKeyPath<CNMutableContact, String>, KeyPath<CNContact, String>, String)] = [
        ("namePrefix", \.namePrefix, \.namePrefix, CNContactNamePrefixKey), ("givenName", \.givenName, \.givenName, CNContactGivenNameKey),
        ("middleName", \.middleName, \.middleName, CNContactMiddleNameKey), ("familyName", \.familyName, \.familyName, CNContactFamilyNameKey),
        ("nickname", \.nickname, \.nickname, CNContactNicknameKey), ("organizationName", \.organizationName, \.organizationName, CNContactOrganizationNameKey),
        ("departmentName", \.departmentName, \.departmentName, CNContactDepartmentNameKey), ("jobTitle", \.jobTitle, \.jobTitle, CNContactJobTitleKey),
    ]
    private static let available = texts.map(\.0) + ["birthday", "image", "emailAddresses", "phoneNumbers", "postalAddresses", "socialProfiles", "urlAddresses", "dates"]
    private static let keys = (texts.map(\.3) + [CNContactBirthdayKey, CNContactThumbnailImageDataKey, CNContactEmailAddressesKey, CNContactPhoneNumbersKey,
                                                 CNContactPostalAddressesKey, CNContactSocialProfilesKey, CNContactUrlAddressesKey, CNContactDatesKey,
                                                 CNContactImageDataKey]) as [CNKeyDescriptor]

    func call(_ name: String, _ p: [String: Any]) throws -> Any? {
        try access()
        switch name {
        case "contacts.containers":
            let list = try store.containers(matching: nil)
            return ["containers": list.map { ["id": $0.identifier, "name": $0.name] }, "defaultId": store.defaultContainerIdentifier()]
        case "contacts.groups":
            let groups = try p.texts("containerIds").map { ids in
                try ids.flatMap { try store.groups(matching: CNGroup.predicateForGroupsInContainer(withIdentifier: $0)) }
            } ?? store.groups(matching: nil)
            return ["groups": groups.map { ["id": $0.identifier, "name": $0.name] }]
        case "contacts.list":
            return ["contacts": try list(p).map(Self.wireContact)]
        case "contacts.persist":
            return ["ids": try persist(p.objects("changes"))]
        default:
            throw WireError("unsupported", "\(name) nicht unterstützt", feature: name, platform: HostDispatcher.platform)
        }
    }

    private func access() throws {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized: return
        case .notDetermined:
            let ok: Bool = MacSystemServices.wait { done in
                let answer: @Sendable (Bool, Error?) -> Void = { granted, _ in done(granted) }
                store.requestAccess(for: .contacts, completionHandler: answer)
            }
            if ok { return }
        default: break
        }
        throw MacSystemServices.denied("deine Kontakte", "Kontakte")
    }

    // MARK: Lesen

    private func list(_ p: [String: Any]) throws -> [CNContact] {
        var predicates: [NSPredicate] = []
        if let ids = p.texts("containerIds") { predicates = ids.map { CNContact.predicateForContactsInContainer(withIdentifier: $0) } }
        else if let ids = p.texts("groupIds") { predicates = ids.map { CNContact.predicateForContactsInGroup(withIdentifier: $0) } }
        else {
            var all: [CNContact] = []
            try store.enumerateContacts(with: CNContactFetchRequest(keysToFetch: Self.keys)) { c, _ in all.append(c) }
            return all
        }
        var seen = Set<String>()
        return try predicates.flatMap { try store.unifiedContacts(matching: $0, keysToFetch: Self.keys) }.filter { seen.insert($0.identifier).inserted }
    }

    static func wireContact(_ c: CNContact) -> [String: Any] {
        var o: [String: Any] = ["id": c.identifier, "available": available]
        for (name, _, path, _) in texts { o[name] = c[keyPath: path] }
        if let b = c.birthday, let d = date(b) { o["birthday"] = wireDate(d) }
        if let i = c.thumbnailImageData { o["image"] = i.base64EncodedString() }
        o["emailAddresses"] = c.emailAddresses.map { entry($0, ["value": $0.value as String]) }
        o["phoneNumbers"] = c.phoneNumbers.map { entry($0, ["value": $0.value.stringValue]) }
        o["urlAddresses"] = c.urlAddresses.map { entry($0, ["value": $0.value as String]) }
        o["postalAddresses"] = c.postalAddresses.map { l in
            let a = l.value
            return entry(l, ["street": a.street, "city": a.city, "state": a.state, "postalCode": a.postalCode, "country": a.country])
        }
        o["socialProfiles"] = c.socialProfiles.map { l in
            let s = l.value
            return entry(l, ["service": s.service, "url": s.urlString, "userIdentifier": wire(s.userIdentifier), "username": s.username])
        }
        o["dates"] = c.dates.map { l in entry(l, ["date": wireDate(date(l.value as DateComponents))]) }
        return o
    }

    private static func entry<T>(_ l: CNLabeledValue<T>, _ extra: [String: Any]) -> [String: Any] {
        var o = extra
        o["identifier"] = l.identifier
        o["label"] = l.label ?? ""
        o["localizedLabel"] = l.label.map { CNLabeledValue<T>.localizedString(forLabel: $0) } ?? ""
        return o
    }

    /// Geburtstage ohne Jahr stehen – wie bei Apple üblich – im Jahr 1604.
    private static func date(_ c: DateComponents) -> Date? {
        var c = c
        c.calendar = nil
        c.timeZone = nil
        if c.year == nil || c.year == NSDateComponentUndefined { c.year = 1604 }
        return Calendar(identifier: .gregorian).date(from: c)
    }

    private static func components(_ d: Date) -> DateComponents {
        var c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: d)
        if c.year == 1604 { c.year = nil }
        return c
    }

    // MARK: Schreiben

    /// Alles in einem Auftrag: Contacts speichert alle Änderungen oder keine.
    private func persist(_ changes: [[String: Any]]) throws -> [String: String] {
        let request = CNSaveRequest()
        var contacts: [String: CNMutableContact] = [:]
        var groups: [String: CNMutableGroup] = [:]
        var ids: [String: String] = [:]

        func contact(_ p: [String: Any]) throws -> CNMutableContact {
            let id = p.text("id") ?? ""
            if let c = contacts[id] { return c }
            guard let found = try store.unifiedContacts(matching: CNContact.predicateForContacts(withIdentifiers: [id]), keysToFetch: Self.keys).first,
                  let c = found.mutableCopy() as? CNMutableContact else { throw WireError("not_found", "Diesen Kontakt gibt es nicht (mehr).") }
            contacts[id] = c
            return c
        }
        func group(_ p: [String: Any]) throws -> CNMutableGroup {
            let id = p.text("id") ?? ""
            if let g = groups[id] { return g }
            guard let g = try store.groups(matching: CNGroup.predicateForGroups(withIdentifiers: [id])).first?.mutableCopy() as? CNMutableGroup else {
                throw WireError("not_found", "Diese Gruppe gibt es nicht (mehr).")
            }
            groups[id] = g
            return g
        }

        for change in changes {
            let c = change["contact"] as? [String: Any] ?? [:]
            let g = change["group"] as? [String: Any] ?? [:]
            let container = change.text("containerId")
            switch change.text("type") {
            case "addContact":
                let new = CNMutableContact()
                Self.apply(c, to: new)
                request.add(new, toContainerWithIdentifier: container)
                contacts[c.text("id") ?? ""] = new
                ids[c.text("id") ?? ""] = new.identifier
            case "updateContact":
                let old = try contact(c)
                Self.apply(c, to: old)
                if ids[c.text("id") ?? ""] == nil { request.update(old) } // neue stehen schon im Auftrag
            case "deleteContact": request.delete(try contact(c))
            case "addGroup":
                let new = CNMutableGroup()
                new.name = g.text("name") ?? ""
                request.add(new, toContainerWithIdentifier: container)
                groups[g.text("id") ?? ""] = new
                ids[g.text("id") ?? ""] = new.identifier
            case "updateGroup":
                let old = try group(g)
                old.name = g.text("name") ?? ""
                if ids[g.text("id") ?? ""] == nil { request.update(old) }
            case "deleteGroup": request.delete(try group(g))
            case "addMember": request.addMember(try contact(c), to: try group(g))
            case "removeMember": request.removeMember(try contact(c), from: try group(g))
            default: throw WireError("invalid_params", "Unbekannte Änderung: \(change.text("type") ?? "")")
            }
        }
        try store.execute(request)
        return ids
    }

    static func apply(_ p: [String: Any], to c: CNMutableContact) {
        for (name, path, _, _) in texts { if let v = p.text(name) { c[keyPath: path] = v } }
        c.birthday = p.date("birthday").map(components)
        if let image = p.text("image") { c.imageData = Data(base64Encoded: image) } else if p["image"] is NSNull { c.imageData = nil }
        func label(_ e: [String: Any]) -> String? { e.text("label").flatMap { $0.isEmpty ? nil : $0 } }
        c.emailAddresses = p.objects("emailAddresses").map { CNLabeledValue(label: label($0), value: ($0.text("value") ?? "") as NSString) }
        c.urlAddresses = p.objects("urlAddresses").map { CNLabeledValue(label: label($0), value: ($0.text("value") ?? "") as NSString) }
        c.phoneNumbers = p.objects("phoneNumbers").map { CNLabeledValue(label: label($0), value: CNPhoneNumber(stringValue: $0.text("value") ?? "")) }
        c.postalAddresses = p.objects("postalAddresses").map { e in
            let a = CNMutablePostalAddress()
            a.street = e.text("street") ?? ""
            a.city = e.text("city") ?? ""
            a.state = e.text("state") ?? ""
            a.postalCode = e.text("postalCode") ?? ""
            a.country = e.text("country") ?? ""
            return CNLabeledValue(label: label(e), value: a)
        }
        c.socialProfiles = p.objects("socialProfiles").map { e in
            CNLabeledValue(label: label(e), value: CNSocialProfile(urlString: e.text("url"), username: e.text("username"),
                                                                  userIdentifier: e.text("userIdentifier"), service: e.text("service")))
        }
        c.dates = p.objects("dates").compactMap { e in
            e.date("date").map { CNLabeledValue(label: label(e), value: components($0) as NSDateComponents) }
        }
    }
}
