import Foundation

/// Sucht auf Wunsch (nie von selbst) nach einer neueren ScriptX-Version unter den GitHub-Releases.
public enum UpdateChecker {
    public static let repository = "DarthQuintus/ScriptX"
    public static var releasesPage: URL { URL(string: "https://github.com/\(repository)/releases/latest")! }

    public struct Release: Equatable, Sendable {
        /// ohne führendes „v“, z. B. „0.8.0“
        public let version: String
        /// Seite des Releases (Änderungen)
        public let page: URL
        /// ZIP zum Laden; fehlt es, die Seite des Releases
        public let download: URL
    }

    public enum Outcome: Equatable, Sendable {
        case upToDate(latest: String)
        case available(Release)
    }

    public struct CheckError: LocalizedError {
        public let message: String
        public var errorDescription: String? { message }
    }

    /// Neueste Version laden und mit `current` vergleichen.
    public static func check(current: String, session: URLSession = .shared) async throws -> Outcome {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ScriptX", forHTTPHeaderField: "User-Agent")
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw CheckError(message: String(localized: "GitHub ist nicht erreichbar: \(error.localizedDescription)", bundle: .module))
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status != 404 else { throw CheckError(message: String(localized: "Auf GitHub ist noch keine Version veröffentlicht.", bundle: .module)) }
        guard status == 200 else { throw CheckError(message: String(localized: "GitHub antwortet mit Fehler \(status). Später noch einmal versuchen.", bundle: .module)) }
        guard let release = parse(data) else { throw CheckError(message: String(localized: "Die Antwort von GitHub ist nicht lesbar.", bundle: .module)) }
        return isNewer(release.version, than: current) ? .available(release) : .upToDate(latest: release.version)
    }

    /// Antwort von /releases/latest lesen.
    static func parse(_ data: Data) -> Release? {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let page = (json["html_url"] as? String).flatMap(URL.init(string:)) else { return nil }
        let version = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
        let assets = json["assets"] as? [[String: Any]] ?? []
        let zip = assets.first { ($0["name"] as? String)?.lowercased().hasSuffix(".zip") == true }
        let download = (zip?["browser_download_url"] as? String).flatMap(URL.init(string:)) ?? page
        return Release(version: version, page: page, download: download)
    }

    /// Vergleicht Versionsnummern Teil für Teil (1.10 > 1.9, 1.0 = 1.0.0); Zusätze wie „-beta“ zählen nicht.
    static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            s.split(separator: "-").first.map { $0.split(separator: ".").map { Int($0) ?? 0 } } ?? []
        }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}
