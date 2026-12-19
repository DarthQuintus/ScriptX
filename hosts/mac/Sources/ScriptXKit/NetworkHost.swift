import Foundation

/// net.request der Host-Schnittstelle über URLSession.
/// HTTP zu Domains aus Einstellungen › Sicherheit läuft über PlainHTTP, weil macOS es in URLSession sperrt.
/// HTTP-Fehlerstatus sind normale Ergebnisse; Fehler „network“ nur, wenn keine Antwort kam.
final class NetworkHost: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private static let noRedirect = "scriptx-no-redirect"
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = .shared
        config.requestCachePolicy = .useProtocolCachePolicy
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    /// Domains, die ScriptX unverschlüsselt abrufen darf; je Abruf neu gelesen, damit Änderungen sofort gelten.
    private let httpHosts: @Sendable () -> [String]

    init(httpHosts: @escaping @Sendable () -> [String] = { ScriptXSettings.httpExceptions }) { self.httpHosts = httpHosts }

    func request(_ p: [String: Any], completion: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        guard let raw = p["url"] as? String, let url = URL(string: raw), url.scheme != nil else {
            completion(.failure(WireError("invalid_params", "Ungültige URL: \(p["url"] ?? "")")))
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = (p["method"] as? String) ?? "GET"
        req.timeoutInterval = (p["timeout"] as? NSNumber)?.doubleValue ?? 60
        for (k, v) in (p["headers"] as? [String: Any]) ?? [:] {
            req.setValue("\(v)", forHTTPHeaderField: k)
        }
        if let body = p["body"] as? String {
            guard let data = Data(base64Encoded: body, options: .ignoreUnknownCharacters) else {
                completion(.failure(WireError("invalid_params", "Body ist kein gültiges Base64")))
                return
            }
            req.httpBody = data
        }
        start(req, follow: (p["followRedirects"] as? Bool) != false, hops: 0, completion: completion)
    }

    private func start(_ req: URLRequest, follow: Bool, hops: Int, completion: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        let raw = req.url?.absoluteString ?? ""
        let finish: @Sendable (Int, [String: String], Data, String) -> Void = { [self] status, headers, body, url in
            // URLSession folgt selbst; hier landen nur Antworten von PlainHTTP und Weiterleitungen dorthin.
            if follow, let next = PlainHTTP.redirect(req, status: status, headers: headers) {
                if hops < 20 { start(next, follow: follow, hops: hops + 1, completion: completion) }
                else { completion(.failure(WireError("network", "Zu viele Weiterleitungen (\(raw))"))) }
                return
            }
            completion(.success(["status": status, "headers": headers, "body": body.base64EncodedString(), "url": url] as [String: Any]))
        }
        if let url = req.url, PlainHTTP.isAllowed(url, hosts: httpHosts()) {
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let r = try PlainHTTP.load(req)
                    finish(r.status, r.headers, r.body, raw)
                } catch { completion(.failure(error)) }
            }
            return
        }
        let task = session.dataTask(with: req) { data, response, error in
            if let error {
                let ns = error as NSError
                if ns.code == NSURLErrorAppTransportSecurityRequiresSecureConnection {
                    let host = (ns.userInfo[NSURLErrorFailingURLErrorKey] as? URL ?? req.url)?.host ?? raw
                    completion(.failure(WireError("network", "Unverschlüsselte Abrufe (HTTP) von \(host) sind gesperrt. Ausnahme eintragen: Einstellungen › Sicherheit. (\(raw))")))
                    return
                }
                let text = ns.code == NSURLErrorTimedOut ? "Zeitüberschreitung: \(raw)" : "\(error.localizedDescription) (\(raw))"
                completion(.failure(WireError("network", raw: text)))
                return
            }
            var headers: [String: String] = [:]
            var status = 200
            if let http = response as? HTTPURLResponse {
                status = http.statusCode
                for (k, v) in http.allHeaderFields { headers["\(k)"] = "\(v)" }
            } else if let mime = response?.mimeType {
                headers["Content-Type"] = mime
            }
            finish(status, headers, data ?? Data(), response?.url?.absoluteString ?? raw)
        }
        if !follow { task.taskDescription = Self.noRedirect }
        task.resume()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        // Weiterleitung auf eine erlaubte HTTP-Domain: hier anhalten, start() übernimmt.
        let plain = request.url.map { PlainHTTP.isAllowed($0, hosts: httpHosts()) } ?? false
        completionHandler(task.taskDescription == Self.noRedirect || plain ? nil : request)
    }
}
