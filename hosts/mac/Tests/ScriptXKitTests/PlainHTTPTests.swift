import Network
import XCTest
@testable import ScriptXKit

/// HTTP-Ausnahmen: Domains lesen, Antworten zerlegen, Weiterleitungen – und ein Abruf über curl an einen kleinen Server in diesem Prozess.
final class PlainHTTPTests: XCTestCase {
    func testNormalize() {
        XCTAssertEqual(PlainHTTP.normalize(" http://www.OpenInsider.com/screener?x=1 "), "openinsider.com")
        XCTAssertEqual(PlainHTTP.normalize("openinsider.com:80"), "openinsider.com")
        for bad in ["", "com", "*.com", "a b.com", "http://", ".com", "a..com"] { XCTAssertNil(PlainHTTP.normalize(bad), bad) }
    }

    func testOnlyListedDomainsAndOnlyHTTP() {
        let hosts = ["openinsider.com"]
        func ok(_ s: String) -> Bool { PlainHTTP.isAllowed(URL(string: s)!, hosts: hosts) }
        XCTAssertTrue(ok("http://openinsider.com/a"))
        XCTAssertTrue(ok("http://www.openinsider.com/a"))
        for s in ["https://openinsider.com/", "http://sub.openinsider.com/", "http://notopeninsider.com/", "http://openinsider.com.evil.net/",
                  "http://openinsider.com@evil.net/", "ftp://openinsider.com/"] { XCTAssertFalse(ok(s), s) }
        XCTAssertFalse(PlainHTTP.isAllowed(URL(string: "http://openinsider.com")!, hosts: []))
    }

    func testParseSkipsInterimAndJoinsHeaders() throws {
        let r = try XCTUnwrap(PlainHTTP.parse(Data("HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 404 Not Found\r\nX-A: 1\r\nx-a: 2\r\n\r\na\r\n\r\nb".utf8)))
        XCTAssertEqual(r.status, 404)
        XCTAssertEqual(r.headers, ["X-A": "1, 2"])
        XCTAssertEqual(String(decoding: r.body, as: UTF8.self), "a\r\n\r\nb")
        XCTAssertNil(PlainHTTP.parse(Data("Unsinn".utf8)))
    }

    func testRedirectDropsCredentialsAndBody() throws {
        var req = URLRequest(url: URL(string: "http://a.test/x")!)
        req.httpMethod = "POST"
        req.httpBody = Data("geheim".utf8)
        req.setValue("Bearer 1", forHTTPHeaderField: "Authorization")
        let other = try XCTUnwrap(PlainHTTP.redirect(req, status: 302, headers: ["location": "https://b.test/"]))
        XCTAssertEqual(other.httpMethod, "GET")
        XCTAssertNil(other.httpBody)
        XCTAssertNil(other.value(forHTTPHeaderField: "Authorization"))
        let same = try XCTUnwrap(PlainHTTP.redirect(req, status: 307, headers: ["Location": "/y"]))
        XCTAssertEqual(same.url?.absoluteString, "http://a.test/y")
        XCTAssertEqual(same.httpMethod, "POST")
        XCTAssertEqual(same.value(forHTTPHeaderField: "Authorization"), "Bearer 1")
        XCTAssertNil(PlainHTTP.redirect(req, status: 302, headers: ["Location": "file:///etc/passwd"]))
    }

    func testRejectsHeaderInjection() {
        for (k, v) in [("X", "a\noutput = \"/tmp/x\""), ("@/etc/passwd", "a"), ("X Y", "a")] {
            var req = URLRequest(url: URL(string: "http://127.0.0.1:1/")!)
            req.setValue(v, forHTTPHeaderField: k)
            guard req.allHTTPHeaderFields?.isEmpty == false else { continue }   // schon von URLRequest verworfen
            XCTAssertThrowsError(try PlainHTTP.load(req)) { XCTAssertEqual(($0 as? WireError)?.code, "invalid_params") }
        }
    }

    func testRequestOverCurl() throws {
        let server = try EchoServer()
        defer { server.stop() }
        let net = NetworkHost(httpHosts: { ["127.0.0.1"] })
        let r = try send(net, ["url": "http://127.0.0.1:\(server.port)/echo?a=1&b=%20", "method": "POST",
                               "headers": ["X-Test": "a \"b\" \\ c"], "body": Data("äöü".utf8).base64EncodedString()]).get()
        XCTAssertEqual(r["status"] as? Int, 200)
        let text = String(decoding: Data(base64Encoded: r["body"] as? String ?? "") ?? Data(), as: UTF8.self)
        XCTAssertTrue(text.hasPrefix("POST /echo?a=1&b=%20 HTTP/1.1"), text)
        XCTAssertTrue(text.contains("X-Test: a \"b\" \\ c\r\n"), text)
        XCTAssertTrue(text.lowercased().contains("user-agent: curl"), "muss über curl laufen: " + text)
        XCTAssertTrue(text.hasSuffix("äöü"), text)

        let followed = try send(net, ["url": "http://127.0.0.1:\(server.port)/redirect"]).get()
        XCTAssertEqual(followed["status"] as? Int, 200)
        XCTAssertEqual(followed["url"] as? String, "http://127.0.0.1:\(server.port)/echo")
        let stopped = try send(net, ["url": "http://127.0.0.1:\(server.port)/redirect", "followRedirects": false]).get()
        XCTAssertEqual(stopped["status"] as? Int, 302)
        XCTAssertThrowsError(try send(net, ["url": "http://127.0.0.1:\(server.port)/loop"]).get())

        let head = try send(net, ["url": "http://127.0.0.1:\(server.port)/echo", "method": "HEAD"]).get()
        XCTAssertEqual(head["body"] as? String, "")
    }

    func testTimeout() throws {
        let server = try EchoServer()
        defer { server.stop() }
        let started = Date()
        XCTAssertThrowsError(try send(NetworkHost(httpHosts: { ["127.0.0.1"] }), ["url": "http://127.0.0.1:\(server.port)/hang", "timeout": 2]).get())
        XCTAssertLessThan(Date().timeIntervalSince(started), 8)
    }

    private func send(_ net: NetworkHost, _ p: [String: Any]) -> Result<[String: Any], Error> {
        let done = expectation(description: "Antwort")
        nonisolated(unsafe) var out: Result<[String: Any], Error> = .success([:])
        net.request(p) { r in
            out = r.map { $0 as? [String: Any] ?? [:] }
            done.fulfill()
        }
        wait(for: [done], timeout: 20)
        return out
    }
}

/// Antwortet mit der Anfrage selbst; /redirect leitet nach /echo, /loop auf sich selbst, /hang antwortet nie.
private final class EchoServer: @unchecked Sendable {
    private let listener: NWListener
    var port: UInt16 { listener.port?.rawValue ?? 0 }

    init() throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: params)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { c in
            c.start(queue: .global())
            Self.read(c, Data())
        }
        listener.start(queue: .global())
        guard ready.wait(timeout: .now() + 5) == .success else { throw WireError("network", raw: "Testserver startet nicht") }
    }

    func stop() { listener.cancel() }

    private static func read(_ c: NWConnection, _ old: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, end, _ in
            let all = old + (data ?? Data())
            let text = String(decoding: all, as: UTF8.self)
            guard let split = text.range(of: "\r\n\r\n") else { if !end { read(c, all) }; return }
            let length = text.range(of: #"(?i)content-length: (\d+)"#, options: .regularExpression)
                .flatMap { Int(text[$0].split(separator: " ")[1]) } ?? 0
            if text[split.upperBound...].utf8.count < length { read(c, all); return }
            let path = text.split(separator: " ")[1]
            var reply: Data
            switch path {
            case "/hang": return
            case "/redirect": reply = Data("HTTP/1.1 302 Found\r\nLocation: /echo\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
            case "/loop": reply = Data("HTTP/1.1 302 Found\r\nLocation: /loop\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
            default:
                reply = Data("HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: \(all.count)\r\nConnection: close\r\n\r\n".utf8)
                if !text.hasPrefix("HEAD") { reply += all }
            }
            c.send(content: reply, completion: .contentProcessed { _ in c.cancel() })
        }
    }
}
