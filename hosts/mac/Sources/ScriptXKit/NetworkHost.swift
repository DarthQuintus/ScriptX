import Foundation

/// net.request der Host-Schnittstelle über URLSession.
/// HTTP-Fehlerstatus sind normale Ergebnisse; Fehler „network“ nur, wenn keine Antwort kam.
final class NetworkHost: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private static let noRedirect = "scriptx-no-redirect"
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = .shared
        config.requestCachePolicy = .useProtocolCachePolicy
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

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
        let task = session.dataTask(with: req) { data, response, error in
            if let error {
                let ns = error as NSError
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
            completion(.success([
                "status": status,
                "headers": headers,
                "body": (data ?? Data()).base64EncodedString(),
                "url": response?.url?.absoluteString ?? raw,
            ] as [String: Any]))
        }
        if (p["followRedirects"] as? Bool) == false { task.taskDescription = Self.noRedirect }
        task.resume()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(task.taskDescription == Self.noRedirect ? nil : request)
    }
}
