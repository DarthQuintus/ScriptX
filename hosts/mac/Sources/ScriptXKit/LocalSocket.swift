import Foundation

/// Unix-Socket für Anfragen innerhalb des Macs: je Verbindung eine JSON-Zeile hin, eine zurück.
/// Nur der eigene Benutzer kommt herein (Ordner 0700, Datei 0600, Prüfung mit getpeereid).
enum LocalSocket {
    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    /// Größte Nachricht (Bilder kommen als Base64).
    static let maxMessage = 64 * 1024 * 1024

    static func address(_ path: String) throws -> sockaddr_un {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        guard bytes.count < capacity else { throw Failure(description: "Pfad zu lang für einen Socket: \(path)") }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return addr
    }

    static func makeSocket() throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure(description: "socket: \(String(cString: strerror(errno)))") }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        return fd
    }

    static func setTimeout(_ fd: Int32, seconds: Double) {
        var tv = timeval(tv_sec: Int(seconds), tv_usec: Int32((seconds - Double(Int(seconds))) * 1_000_000))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    }

    /// Liest bis zum Zeilenende (oder Verbindungsende).
    static func readLine(_ fd: Int32) throws -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let n = read(fd, &buffer, buffer.count)
            if n < 0 {
                if errno == EINTR { continue }
                throw Failure(description: errno == EAGAIN ? "Zeitüberschreitung" : "read: \(String(cString: strerror(errno)))")
            }
            if n == 0 { return data }
            if let end = buffer[0..<n].firstIndex(of: 0x0A) {
                data.append(contentsOf: buffer[0..<end])
                return data
            }
            data.append(contentsOf: buffer[0..<n])
            guard data.count <= maxMessage else { throw Failure(description: "Nachricht zu groß") }
        }
    }

    static func writeAll(_ fd: Int32, _ data: Data) throws {
        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            while offset < raw.count {
                let n = write(fd, base + offset, raw.count - offset)
                if n < 0 {
                    if errno == EINTR { continue }
                    throw Failure(description: "write: \(String(cString: strerror(errno)))")
                }
                offset += n
            }
        }
    }

    static func encodeLine(_ object: [String: Any]) throws -> Data {
        var data = try JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes])
        data.append(0x0A)
        return data
    }

    /// Eine Anfrage an den Socket unter `path`.
    static func request(_ path: String, _ message: [String: Any], timeout: Double) throws -> [String: Any] {
        var addr = try address(path)
        let fd = try makeSocket()
        defer { close(fd) }
        setTimeout(fd, seconds: timeout)
        let connected = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { throw ConnectFailure(code: errno) }
        try writeAll(fd, encodeLine(message))
        let line = try readLine(fd)
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else {
            throw Failure(description: "Keine gültige Antwort")
        }
        return object
    }

    /// Verbindung kam nicht zustande (z. B. ECONNREFUSED: niemand hört mehr zu).
    struct ConnectFailure: Error, CustomStringConvertible {
        let code: Int32
        var description: String { "connect: \(String(cString: strerror(code)))" }
    }
}

/// Hört auf einem Unix-Socket; jede Verbindung bekommt `handler` auf einer eigenen Queue.
final class LocalSocketServer: @unchecked Sendable {
    let path: String
    private let fd: Int32
    private let source: DispatchSourceRead
    private let handler: @Sendable ([String: Any]) -> [String: Any]
    private let workers = DispatchQueue(label: "scriptx.socket.connections", attributes: .concurrent)

    init(path: String, handler: @escaping @Sendable ([String: Any]) -> [String: Any]) throws {
        self.path = path
        self.handler = handler
        let dir = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var addr = try LocalSocket.address(path)
        unlink(path)
        let fd = try LocalSocket.makeSocket()
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 16) == 0 else {
            let message = String(cString: strerror(errno))
            close(fd)
            throw LocalSocket.Failure(description: "Socket \(path): \(message)")
        }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        self.fd = fd
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: DispatchQueue(label: "scriptx.socket.accept"))
        source.setEventHandler { [weak self] in self?.acceptAll() }
        source.setCancelHandler { close(fd) }
        source.resume()
    }

    private func acceptAll() {
        while true {
            let client = accept(fd, nil, nil)
            guard client >= 0 else { return }
            var uid: uid_t = 0, gid: gid_t = 0
            guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else {
                close(client)
                continue
            }
            var one: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            _ = fcntl(client, F_SETFL, fcntl(client, F_GETFL) & ~O_NONBLOCK)
            workers.async { [handler] in
                defer { close(client) }
                LocalSocket.setTimeout(client, seconds: 30)
                guard let line = try? LocalSocket.readLine(client),
                      let request = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return }
                let response = handler(request)
                // Die Antwort kann lange dauern (Werkzeug rechnet); geschrieben wird erst danach.
                if let data = try? LocalSocket.encodeLine(response) { try? LocalSocket.writeAll(client, data) }
            }
        }
    }

    func stop() {
        source.cancel()
        unlink(path)
    }
}
