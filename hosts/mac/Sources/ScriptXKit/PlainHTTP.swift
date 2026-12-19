import Foundation

/// Unverschlüsselte Abrufe (HTTP) für Domains, die der Nutzer unter Einstellungen › Sicherheit eingetragen hat.
/// macOS sperrt HTTP für die ganze App (App Transport Security, Info.plist), Ausnahmen gehen dort nur beim Bauen. Die Sperre zu öffnen
/// würde auch WebView, Bilder und die TLS-Anforderungen lockern. Deshalb bleibt sie zu, und nur diese Abrufe laufen über /usr/bin/curl.
enum PlainHTTP {
    /// Eingabe des Nutzers (Domain oder ganze Adresse) → Domain; nil = unbrauchbar.
    static func normalize(_ input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, var host = URL(string: text.contains("://") ? text : "http://" + text)?.host?.lowercased() else { return nil }
        if host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") } })
        else { return nil }
        return host
    }

    /// Genau diese Domain (mit oder ohne „www.“), keine anderen Unterdomains.
    static func isAllowed(_ url: URL, hosts: [String]) -> Bool {
        guard url.scheme?.lowercased() == "http", let host = url.host.flatMap(normalize) else { return false }
        return hosts.contains(host)
    }

    struct Response {
        var status: Int
        var headers: [String: String]
        var body: Data
    }

    /// Eine Anfrage ohne Weiterleitung. Blockiert bis zur Antwort – nie auf dem Haupt-Thread aufrufen.
    static func load(_ req: URLRequest) throws -> Response {
        guard let url = req.url, url.scheme?.lowercased() == "http" else { throw WireError("invalid_params", "Ungültige URL: \(req.url?.absoluteString ?? "")") }
        let seconds = max(1, Int(req.timeoutInterval.rounded(.up)))
        let method = req.httpMethod ?? "GET"
        var headers = req.allHTTPHeaderFields ?? [:]
        guard isToken(method), headers.allSatisfy({ isToken($0.key) && !$0.value.contains(where: \.isNewline) && !$0.value.contains("\0") })
        else { throw WireError("invalid_params", "Ungültige Methode oder Kopfzeile") }
        if !headers.keys.contains(where: { $0.lowercased() == "cookie" }) {
            let cookies = (HTTPCookieStorage.shared.cookies(for: url) ?? []).filter { !$0.isSecure }
            headers.merge(HTTPCookie.requestHeaderFields(with: cookies)) { own, _ in own }
        }

        // Die Einstellungen gehen über die Standardeingabe: In der Prozessliste stünden sonst Kopfzeilen mit Schlüsseln.
        var config = ["url = \(quoted(url.absoluteString))", "header = \"Expect:\""]
        config.append(method == "HEAD" ? "head" : "request = \(quoted(method))")
        for (k, v) in headers { config.append("header = \(quoted(v.isEmpty ? k + ";" : k + ": " + v))") }
        var bodyFile: URL?
        defer { if let bodyFile { try? FileManager.default.removeItem(at: bodyFile) } }
        if let body = req.httpBody {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("scriptx-http-" + UUID().uuidString)
            guard FileManager.default.createFile(atPath: file.path, contents: body, attributes: [.posixPermissions: 0o600])
            else { throw WireError("network", raw: url.absoluteString) }
            bodyFile = file
            config.append("data-binary = \(quoted("@" + file.path))")
        }

        let process = Process(), input = Pipe(), output = Pipe(), errors = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        // -q: keine ~/.curlrc. Abbruch wie bei URLSession, wenn so lange nichts mehr ankommt.
        process.arguments = ["-q", "-sS", "-i", "--globoff", "--compressed", "--proto", "=http", "--connect-timeout", "\(seconds)",
                             "--speed-limit", "1", "--speed-time", "\(seconds)", "-K", "-"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        do { try process.run() } catch { throw WireError("network", raw: "\(error.localizedDescription) (\(url.absoluteString))") }
        try? input.fileHandleForWriting.write(contentsOf: Data((config.joined(separator: "\n") + "\n").utf8))
        try? input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        if process.terminationStatus == 28 { throw WireError("network", raw: "Zeitüberschreitung: \(url.absoluteString)") }
        guard process.terminationStatus == 0, let response = parse(data) else {
            let text = message.replacingOccurrences(of: #"^curl: \(\d+\) "#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
            throw WireError("network", raw: "\(text.isEmpty ? "curl \(process.terminationStatus)" : text) (\(url.absoluteString))")
        }
        HTTPCookieStorage.shared.setCookies(HTTPCookie.cookies(withResponseHeaderFields: response.headers, for: url), for: url, mainDocumentURL: nil)
        return response
    }

    /// Kopf und Inhalt trennen; Zwischenantworten (1xx) überspringen.
    static func parse(_ data: Data) -> Response? {
        var rest = data[...]
        while let end = rest.range(of: Data("\r\n\r\n".utf8)) {
            let head = rest[rest.startIndex..<end.lowerBound]
            rest = rest[end.upperBound...]
            let text = String(data: head, encoding: .utf8) ?? String(data: head, encoding: .isoLatin1) ?? ""
            let lines = text.components(separatedBy: "\r\n")
            let first = lines[0].split(separator: " ")
            guard first.count >= 2, first[0].hasPrefix("HTTP/"), let status = Int(first[1]) else { return nil }
            if (100..<200).contains(status) { continue }
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { continue }
                let name = String(line[..<colon]), value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                let key = headers.keys.first { $0.caseInsensitiveCompare(name) == .orderedSame } ?? name
                headers[key] = headers[key].map { $0 + ", " + value } ?? value
            }
            return Response(status: status, headers: headers, body: Data(rest))
        }
        return nil
    }

    /// Nächste Anfrage einer Weiterleitung; nil = keine. Methode und Inhalt wie bei URLSession.
    static func redirect(_ req: URLRequest, status: Int, headers: [String: String]) -> URLRequest? {
        guard [301, 302, 303, 307, 308].contains(status), let old = req.url,
              let location = headers.first(where: { $0.key.lowercased() == "location" })?.value,
              let url = URL(string: location, relativeTo: old)?.absoluteURL, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        var next = req
        next.url = url
        let method = req.httpMethod ?? "GET"
        if (status == 303 && method != "HEAD") || (status < 303 && method == "POST") {
            next.httpMethod = "GET"
            next.httpBody = nil
            for name in ["Content-Type", "Content-Length"] { next.setValue(nil, forHTTPHeaderField: name) }
        }
        if url.host != old.host || url.port != old.port || url.scheme != old.scheme {   // Zugangsdaten nicht an andere weitergeben
            for name in ["Authorization", "Cookie"] { next.setValue(nil, forHTTPHeaderField: name) }
        }
        return next
    }

    private static func isToken(_ s: String) -> Bool {
        !s.isEmpty && s.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "!#$%&'*+-.^_`|~".unicodeScalars.contains($0)) }
    }

    private static func quoted(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
