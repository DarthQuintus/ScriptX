import Foundation
import os

/// Ein fremder MCP-Server, den Scripts mit `MCPClient` nutzen dürfen: ein Programm auf diesem Mac (stdio).
public struct MCPServerConfig: Identifiable, Equatable, Sendable {
    public var name: String
    /// Befehlszeile, z. B. `npx -y @modelcontextprotocol/server-github`
    public var command: String
    /// Namen der Umgebungsvariablen; ihre Werte (oft Schlüssel) liegen im Schlüsselbund.
    public var variables: [String]
    public var id: String { name }

    public init(name: String, command: String, variables: [String] = []) {
        self.name = name
        self.command = command
        self.variables = variables
    }

    init?(_ o: [String: Any]) {
        guard let name = o["name"] as? String, let command = o["command"] as? String else { return nil }
        self.init(name: name, command: command, variables: o["variables"] as? [String] ?? [])
    }

    var dictionary: [String: Any] { ["name": name, "command": command, "variables": variables] }

    /// Zerlegt die Befehlszeile wie eine Shell (Anführungszeichen, `\`), aber ohne Variablen, Platzhalter oder Verkettung:
    /// Gestartet wird genau ein Programm, nie eine Shell. nil = Anführungszeichen nicht geschlossen.
    static func split(_ line: String) -> [String]? {
        var words: [String] = []
        var word: String?
        var quote: Character?
        var escaped = false
        for c in line {
            if escaped {
                word = (word ?? "") + String(c)
                escaped = false
            } else if c == "\\" && quote != "'" {
                escaped = true
            } else if let q = quote {
                if c == q { quote = nil } else { word = (word ?? "") + String(c) }
            } else if c == "\"" || c == "'" {
                quote = c
                word = word ?? ""
            } else if c.isWhitespace {
                if let w = word { words.append(w) }
                word = nil
            } else {
                word = (word ?? "") + String(c)
            }
        }
        guard quote == nil, !escaped else { return nil }
        if let word { words.append(word) }
        return words
    }

    /// Orte, an denen ScriptX Programme sucht: Apps bekommen nicht den PATH aus dem Terminal.
    static let searchPath = ["/opt/homebrew/bin", "/usr/local/bin", "~/.local/bin", "~/.bun/bin", "~/.deno/bin", "~/.cargo/bin",
                             "/usr/bin", "/bin", "/usr/sbin", "/sbin"].map { NSString(string: $0).expandingTildeInPath }

    /// Voller Pfad des Programms; nil = nicht gefunden.
    static func locate(_ program: String) -> String? {
        let fm = FileManager.default
        let path = NSString(string: program).expandingTildeInPath
        if path.contains("/") { return path.hasPrefix("/") && fm.isExecutableFile(atPath: path) ? path : nil }
        return searchPath.map { $0 + "/" + path }.first { fm.isExecutableFile(atPath: $0) }
    }

    /// Der Server bekommt nur das Nötigste aus der Umgebung von ScriptX, dazu seine eigenen Variablen.
    static func environment(program: String, values: [String: String],
                            _ base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = base.filter { ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG"].contains($0.key) }
        env["HOME"] = env["HOME"] ?? NSHomeDirectory()
        env["USER"] = env["USER"] ?? NSUserName()
        env["PATH"] = ([(program as NSString).deletingLastPathComponent] + searchPath).reduce(into: [String]()) {
            if !$0.contains($1) { $0.append($1) }
        }.joined(separator: ":")
        return env.merging(values) { $1 }
    }

    /// Startbereiter Prozess.
    func process(values: [String: String], folder: String) throws -> Process {
        guard let words = Self.split(command), let program = words.first else {
            throw WireError("invalid_params", "Der Befehl des MCP-Servers „\(name)“ ist unvollständig.")
        }
        guard let path = Self.locate(program) else {
            throw WireError("host_error", "Programm „\(program)“ für den MCP-Server „\(name)“ nicht gefunden. Trage in den Einstellungen den vollen Pfad ein.")
        }
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = Array(words.dropFirst())
        p.environment = Self.environment(program: path, values: values)
        p.currentDirectoryURL = URL(fileURLWithPath: folder)
        return p
    }
}

/// Liste der MCP-Server für die Einstellungen der App.
public enum MCPServers {
    /// Eigener Dienst im Schlüsselbund: `Keychain.get` in einem Script kommt an diese Werte nicht heran.
    static let secrets: SecretStore = KeychainSecretStore(service: "ScriptX MCP")
    static var folder: String { NSHomeDirectory() + "/Library/Application Support/ScriptX/MCP-Server" }

    static func secretKey(_ server: String, _ variable: String) -> String { server + "/" + variable }

    public static var list: [MCPServerConfig] { ScriptXSettings.mcpServers }

    /// Trägt einen Server ein oder ändert ihn. `values` enthält nur neue Werte; für die übrigen Variablen bleibt der alte.
    public static func save(_ config: MCPServerConfig, values: [String: String], replacing old: MCPServerConfig?) throws {
        try save(config, values: values, replacing: old, secrets: secrets)
    }

    static func save(_ config: MCPServerConfig, values: [String: String], replacing old: MCPServerConfig?, secrets: SecretStore) throws {
        try check(config)
        var servers = ScriptXSettings.mcpServers
        if old == nil, servers.contains(where: { $0.name.lowercased() == config.name.lowercased() }) {
            throw MCPServerError(String(localized: "Es gibt schon einen Server „\(config.name)“.", bundle: .module))
        }
        for variable in config.variables {
            if let value = values[variable] {
                try secrets.set(secretKey(config.name, variable), value)
            } else if old?.variables.contains(variable) != true {
                throw MCPServerError(String(localized: "Der Wert für „\(variable)“ fehlt.", bundle: .module))
            }
        }
        for variable in old?.variables ?? [] where !config.variables.contains(variable) {
            try secrets.remove(secretKey(config.name, variable))
        }
        if let i = servers.firstIndex(where: { $0.name == config.name }) { servers[i] = config } else { servers.append(config) }
        ScriptXSettings.mcpServers = servers.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public static func remove(_ config: MCPServerConfig) throws {
        for variable in config.variables { try secrets.remove(secretKey(config.name, variable)) }
        ScriptXSettings.mcpServers = ScriptXSettings.mcpServers.filter { $0.name != config.name }
    }

    static func check(_ config: MCPServerConfig) throws {
        guard config.name.range(of: "^[\\p{L}\\p{N}][\\p{L}\\p{N} ._-]{0,63}$", options: .regularExpression) != nil else {
            throw MCPServerError(String(localized: "Der Name darf nur Buchstaben, Ziffern, Leerzeichen, Punkt, _ und - enthalten.", bundle: .module))
        }
        guard let words = MCPServerConfig.split(config.command), !words.isEmpty else {
            throw MCPServerError(String(localized: "Der Befehl fehlt oder ein Anführungszeichen ist nicht geschlossen.", bundle: .module))
        }
        for variable in config.variables where variable.range(of: "^[A-Za-z_][A-Za-z0-9_]*$", options: .regularExpression) == nil {
            throw MCPServerError(String(localized: "„\(variable)“ ist kein gültiger Variablenname.", bundle: .module))
        }
    }

    /// Startet den Server kurz und liefert die Namen seiner Werkzeuge (Knopf „Prüfen“).
    public static func test(_ config: MCPServerConfig) async throws -> [String] {
        do {
            let connection = try await connect(config, secrets: secrets, folder: folder)
            defer { connection.close() }
            return try await connection.listTools().value.compactMap { $0["name"] as? String }
        } catch let e as WireError {
            throw MCPServerError(e.message)
        }
    }

    static func connect(_ config: MCPServerConfig, secrets: SecretStore, folder: String) async throws -> MCPConnection {
        var values: [String: String] = [:]
        for variable in config.variables {
            guard let value = try secrets.get(secretKey(config.name, variable)) else {
                throw WireError("host_error", "Für den MCP-Server „\(config.name)“ fehlt der Wert von „\(variable)“ (Einstellungen › KI).")
            }
            values[variable] = value
        }
        try Task.checkCancellation()
        func open(probe: Bool) async throws -> MCPConnection {
            let connection = MCPConnection(name: config.name, process: try config.process(values: values, folder: folder))
            do {
                try await connection.open(probe: probe)
            } catch {
                connection.close()
                throw error
            }
            return connection
        }
        let known = legacyCommands.withLock { $0.contains(config.command) }
        do {
            let connection: MCPConnection
            do {
                connection = try await open(probe: !known)
            } catch is MCPConnection.ProbeEnded {
                connection = try await open(probe: false)
            }
            if connection.isLegacy { legacyCommands.withLock { _ = $0.insert(config.command) } }
            return connection
        } catch {
            // Vielleicht spricht er inzwischen die neue Fassung: beim nächsten Mal wieder fragen.
            legacyCommands.withLock { _ = $0.remove(config.command) }
            throw error
        }
    }

    /// Server mit alter Protokollfassung, gemerkt bis zum Ende von ScriptX: Die Frage nach der neuen kostet bei manchen einige Sekunden.
    private static let legacyCommands = OSAllocatedUnfairLock(initialState: Set<String>())
}

/// Fehler für die Einstellungen der App.
public struct MCPServerError: LocalizedError, Sendable {
    let text: String
    init(_ text: String) { self.text = text }
    public var errorDescription: String? { text }
}
