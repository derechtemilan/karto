import Foundation

struct AgentModel: Hashable, Identifiable { let id: String; let name: String }

enum Effort: String, CaseIterable, Identifiable {
    case low, medium, high, xhigh, max
    var id: String { rawValue }
    var name: String { ["low": "Niedrig", "medium": "Mittel", "high": "Hoch", "xhigh": "Sehr hoch", "max": "Maximal"][rawValue]! }
}

/// Lokal installiertes Programm mit eigenem Login. Karto speichert keine Schlüssel.
struct Provider: Identifiable, Hashable {
    let id: String
    let name: String
    let glyph: Glyph
    let command: String
    var models: [AgentModel] = []
    var efforts: [Effort] = []
    /// Anmeldung im Terminal. Karto fragt nie selbst nach Zugangsdaten.
    var login = ""
    var supported = true
    var images = false

    static let claude = Provider(id: "claude", name: "Claude Code", glyph: .claude, command: "claude",
                                 models: [.init(id: "sonnet", name: "Sonnet"), .init(id: "opus", name: "Opus"), .init(id: "haiku", name: "Haiku"), .init(id: "fable", name: "Fable")],
                                 efforts: Effort.allCases, login: "claude auth login", images: true)
    static let grok = Provider(id: "grok", name: "Grok", glyph: .grok, command: "grok",
                               models: [.init(id: "grok-4.6", name: "Grok 4.6"), .init(id: "grok-4.5", name: "Grok 4.5")],
                               efforts: [.low, .medium, .high], login: "grok login")
    static let all = [claude, grok,
                      Provider(id: "codex", name: "Codex", glyph: .openai, command: "codex", supported: false),
                      Provider(id: "gemini", name: "Gemini", glyph: .gemini, command: "gemini", supported: false)]

    // MARK: Einstellungen

    var customPath: String {
        get { UserDefaults.standard.string(forKey: "agent.\(id).path") ?? "" }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: "agent.\(id).path") }
    }
    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "agent.\(id).enabled") as? Bool ?? true }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: "agent.\(id).enabled") }
    }

    var executable: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let paths = customPath.isEmpty
            ? ["\(home)/.local/bin", "\(home)/.\(id)/bin", "\(home)/.\(id)/local", "/opt/homebrew/bin", "/usr/local/bin"].map { "\($0)/\(command)" }
            : [(customPath as NSString).expandingTildeInPath]
        return paths.first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(filePath: $0) }
    }
}

struct ProviderStatus: Equatable {
    enum Login: Equatable { case yes(String), no, unknown }
    var path: String?
    var version = ""
    var login = Login.unknown
    var checked = Date.now

    var ready: Bool { path != nil && login != .no }
    func text(for provider: Provider) -> String {
        guard path != nil else { return "Nicht installiert" }
        guard provider.supported else { return "Noch nicht unterstützt" }
        return switch login { case .yes(let plan): plan.isEmpty ? "Angemeldet" : "Angemeldet, \(plan)"; case .no: "Nicht angemeldet"; case .unknown: "Anmeldung unklar" }
    }
}

enum AgentError: LocalizedError {
    case failed(String)
    var errorDescription: String? { switch self { case .failed(let text): text } }
}

struct AgentRequest {
    var system = "", prompt = "", model = "", effort = Effort.medium
    var images: [(mime: String, data: Data)] = []
}

struct AgentOutput { let changes: Changeset; let tokens: Int }

/// Startet ein Anbieter-Programm ohne Werkzeuge und ohne Zugriff auf Projekte.
final class AgentRunner: @unchecked Sendable {
    private var process: Process?
    private var stopped = false
    func cancel() { stopped = true; process?.terminate() }

    static func environment(for executable: URL) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") && !$0.key.hasPrefix("ANTHROPIC") && !$0.key.hasPrefix("GROK") }
        environment["PATH"] = "\(executable.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        return environment
    }

    /// Kurzer Aufruf, zum Beispiel für die Version.
    static func output(_ executable: URL, _ arguments: [String]) async -> String {
        await Task.detached {
            let process = Process(), pipe = Pipe()
            process.executableURL = executable; process.arguments = arguments
            process.environment = environment(for: executable); process.currentDirectoryURL = FileManager.default.temporaryDirectory
            process.standardOutput = pipe; process.standardError = pipe; process.standardInput = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return "" }
            let timeout = Task.detached { try await Task.sleep(for: .seconds(15)); process.terminate() }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            timeout.cancel()
            return String(decoding: data, as: UTF8.self)
        }.value
    }

    static func status(of provider: Provider) async -> ProviderStatus {
        guard let executable = provider.executable else { return ProviderStatus() }
        var status = ProviderStatus(path: executable.path(percentEncoded: false))
        let version = await output(executable, ["--version"])
        status.version = version.firstMatch(of: /\d+\.\d+[.\d]*/).map { String($0.output) } ?? ""
        switch provider.id {
        case "claude":
            let text = await output(executable, ["auth", "status"])
            if let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any], let on = json["loggedIn"] as? Bool {
                status.login = on ? .yes((json["subscriptionType"] as? String ?? "").capitalized) : .no
            }
        case "grok":
            let text = await output(executable, ["models"])
            status.login = text.localizedCaseInsensitiveContains("not authenticated") ? .no : text.contains("grok-") ? .yes("") : .unknown
        default: break
        }
        return status
    }

    func run(_ provider: Provider, _ request: AgentRequest, progress: @escaping @MainActor (String) -> Void) async throws -> AgentOutput {
        guard let executable = provider.executable else { throw AgentError.failed("\(provider.name) ist nicht installiert") }
        let folder = FileManager.default.temporaryDirectory.appending(path: "karto-agent-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }

        let process = Process(), input = Pipe(), output = Pipe(), errors = Pipe()
        process.executableURL = executable
        process.currentDirectoryURL = folder
        var body = Data()
        switch provider.id {
        case "grok":
            let file = folder.appending(path: "auftrag.txt")
            try Data(request.prompt.utf8).write(to: file)
            process.arguments = ["--prompt-file", file.path, "--verbatim", "--output-format", "streaming-messages-json", "--include-partial-messages",
                                 "--json-schema", Changeset.schema, "--system-prompt-override", request.system, "--model", request.model, "--reasoning-effort", request.effort.rawValue,
                                 "--tools", "", "--disable-web-search", "--no-subagents", "--no-plan", "--max-turns", "2"]
        default:
            process.arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                                 "--json-schema", Changeset.schema, "--system-prompt", request.system, "--model", request.model, "--effort", request.effort.rawValue,
                                 "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--disable-slash-commands", "--no-session-persistence"]
            let content: [[String: Any]] = request.images.map { ["type": "image", "source": ["type": "base64", "media_type": $0.mime, "data": $0.data.base64EncodedString()]] }
                + [["type": "text", "text": request.prompt]]
            body = try JSONSerialization.data(withJSONObject: ["type": "user", "message": ["role": "user", "content": content]]) + Data("\n".utf8)
        }
        process.environment = Self.environment(for: executable)
        process.standardInput = input; process.standardOutput = output; process.standardError = errors
        self.process = process
        try process.run()
        let payload = body
        Task.detached { try? input.fileHandleForWriting.write(contentsOf: payload); try? input.fileHandleForWriting.close() }
        let errorText = Task.detached { String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) }

        var parser = StreamParser()
        for try await line in output.fileHandleForReading.bytes.lines {
            if parser.read(line) { let text = parser.partial; await progress(text) }
        }
        process.waitUntilExit()
        if stopped { throw CancellationError() }
        return try parser.finish(errors: await errorText.value, provider: provider)
    }
}

/// Liest das gemeinsame Zeilenformat von Claude Code und Grok.
struct StreamParser {
    private(set) var partial = ""
    private var result: [String: Any]?

    /// true, wenn neuer Text dazukam.
    mutating func read(_ line: String) -> Bool {
        guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return false }
        if json["type"] as? String == "result" { result = json; return false }
        guard let event = json["event"] as? [String: Any] else { return false }
        if event["type"] as? String == "message_start" { partial = ""; return false }
        guard let delta = event["delta"] as? [String: Any], let text = delta["partial_json"] as? String ?? delta["text"] as? String, !text.isEmpty else { return false }
        partial += text
        return true
    }

    func finish(errors: String, provider: Provider) throws -> AgentOutput {
        guard let result else { throw AgentError.failed(errors.isEmpty ? "Keine Antwort von \(provider.name)" : String(errors.prefix(300))) }
        let text = result["result"] as? String ?? ""
        if result["is_error"] as? Bool == true {
            let details = (result["errors"] as? [String])?.first ?? text
            if details.localizedCaseInsensitiveContains("not signed in") || details.localizedCaseInsensitiveContains("/login") {
                throw AgentError.failed("\(provider.name) ist nicht angemeldet. Im Terminal „\(provider.login)“ ausführen.")
            }
            throw AgentError.failed(details.isEmpty ? "\(provider.name) meldet einen Fehler" : String(details.prefix(300)))
        }
        let body: Data = if let structured = result["structured_output"] as? [String: Any] { try JSONSerialization.data(withJSONObject: structured) }
            else if text.contains("{") { Data(text.utf8) } else { Data(partial.utf8) }
        guard let changes = try? JSONDecoder().decode(Changeset.self, from: body) else { throw AgentError.failed("Die Antwort war nicht lesbar") }
        let usage = result["usage"] as? [String: Any] ?? [:]
        let tokens = ["input_tokens", "output_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"].reduce(0) { $0 + (usage[$1] as? Int ?? 0) }
        return AgentOutput(changes: changes, tokens: tokens)
    }
}
