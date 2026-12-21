import Foundation
import SwiftUI

struct AgentModel: Hashable, Identifiable {
    let id: String
    var name: String
    var efforts: [Effort] = []
}

enum Effort: String, CaseIterable, Identifiable, Codable {
    case low, medium, high, xhigh, max
    var id: String { rawValue }
    var name: String { ["low": L("Niedrig"), "medium": L("Mittel"), "high": L("Hoch"), "xhigh": L("Sehr hoch"), "max": L("Maximal")][rawValue]! }
}

/// Lokal installiertes Programm mit eigenem Login. Karto speichert keine Schlüssel.
struct Provider: Identifiable, Hashable {
    let id: String
    let name: String
    let logo: String
    let command: String
    /// Läuft sichtbar im Terminal, nie unbemerkt im Hintergrund.
    let install: String
    let login: String
    let logout: String
    var models: [AgentModel] = []
    var images = false

    static let claude = Provider(id: "claude", name: "Claude", logo: "claude", command: "claude", install: "curl -fsSL https://claude.ai/install.sh | bash", login: "claude auth login", logout: "claude auth logout",
                                 models: [.init(id: "sonnet", name: "Sonnet 5.5", efforts: Effort.allCases), .init(id: "opus", name: "Opus 5.5", efforts: Effort.allCases),
                                          .init(id: "fable", name: "Fable 5.2", efforts: Effort.allCases), .init(id: "haiku", name: "Haiku 5.5", efforts: Effort.allCases)], images: true)
    static let gemini = Provider(id: "gemini", name: "Gemini", logo: "gemini", command: "agy", install: "curl -fsSL https://antigravity.google/cli/install.sh | bash", login: "agy login", logout: "agy logout",
                                 models: [.init(id: "gemini-4-neon", name: "Gemini 4 Neon", efforts: [.low, .medium, .high, .xhigh])])
    static let grok = Provider(id: "grok", name: "Grok Build", logo: "grok", command: "grok", install: "curl -fsSL https://x.ai/cli/unified/install.sh | bash", login: "grok login", logout: "grok logout",
                               models: [.init(id: "grok-4.6", name: "Grok 4.6", efforts: [.low, .medium, .high]), .init(id: "grok-4.5", name: "Grok 4.5", efforts: [.low, .medium, .high])])
    static let codex = Provider(id: "codex", name: "Codex", logo: "openai", command: "codex", install: "brew install --cask codex", login: "codex login", logout: "codex logout",
                                models: [.init(id: "", name: L("Standardmodell"), efforts: Effort.allCases)], images: true)
    static let all = [claude, gemini, grok, codex]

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
            ? ["\(home)/.local/bin", "\(home)/.\(id)/bin", "\(home)/.\(id)/local", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin", "\(home)/.bun/bin"].map { "\($0)/\(command)" }
            : [(customPath as NSString).expandingTildeInPath]
        if customPath.isEmpty, id == "gemini", let found = Self.antigravityFromT3 { return paths.map { URL(filePath: $0) }.first { FileManager.default.isExecutableFile(atPath: $0.path) } ?? found }
        return paths.first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(filePath: $0) }
    }
}

extension Provider {
    /// T3 Code bringt Antigravity schon mit. Dann muss es niemand ein zweites Mal installieren.
    fileprivate static var antigravityFromT3: URL? {
        let tools = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".t3/tools/antigravity-acp/darwin-arm64/versions")
        let versions = (try? FileManager.default.contentsOfDirectory(at: tools, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func date(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        return versions.sorted { date($0) > date($1) }.map { $0.appending(path: "antigravity") }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}

/// Originallogo des Anbieters.
struct ProviderLogo: View {
    let provider: Provider
    var size: CGFloat = 18
    var body: some View {
        Image("Logos/\(provider.logo)", bundle: .karto).resizable().scaledToFit().frame(width: size, height: size).foregroundStyle(.primary).accessibilityHidden(true)
    }
}

struct ProviderStatus: Equatable {
    enum Login: Equatable { case yes(String), no, unknown }
    var path: String?
    var version = ""
    var login = Login.unknown
    var models: [AgentModel] = []
    var checked = Date.now

    var ready: Bool { path != nil && login != .no }
    var text: String {
        guard path != nil else { return L("Nicht installiert") }
        return switch login { case .yes(let plan): plan.isEmpty ? L("Angemeldet") : L("Angemeldet mit \(plan)"); case .no: L("Nicht angemeldet"); case .unknown: L("Anmeldung unklar") }
    }
}

/// Verbrauch, wie ihn der Anbieter meldet. Nichts davon ist geschätzt.
struct Usage: Codable, Equatable {
    struct Window: Codable, Equatable, Identifiable { var name: String; var used: Double; var resets: Date?; var group = ""; var id: String { group + name }
        /// Gilt das Fenster nur für ein Modell, steht es dabei. Oberbegriffe wie „Gemini Models“ bleiben weg.
        var title: String { group.isEmpty || group.lowercased().hasSuffix("models") ? name : L("\(name), nur \(group)") }
        var resetText: String? {
            guard let resets, resets > .now else { return nil }
            return L("Neu ab \(resets.formatted(Calendar.current.isDateInToday(resets) ? .dateTime.hour().minute() : .dateTime.weekday(.abbreviated).hour().minute()))")
        }
    }
    var windows: [Window] = []
    var date = Date.now

    static func title(_ key: String) -> String {
        switch key {
        case "five_hour", "5h": L("5 Stunden")
        case "seven_day", "weekly": L("Woche")
        case "seven_day_opus": L("Woche, nur Opus")
        case "seven_day_sonnet": L("Woche, nur Sonnet")
        default: key.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
    /// Fenster, die für ein Modell gelten.
    func windows(for model: AgentModel) -> [Window] {
        windows.filter { $0.group.isEmpty || $0.group.lowercased().split(separator: " ").contains { $0.count > 2 && $0 != "models" && model.name.lowercased().contains($0) } }
    }
}

enum AgentError: LocalizedError {
    case failed(String)
    var errorDescription: String? { switch self { case .failed(let text): text } }
}

struct AgentRequest {
    var system = "", prompt = "", model = "", effort = Effort.medium
    var images: [(mime: String, data: Data)] = []
    var schema = Changeset.schema
}

struct AgentOutput { let changes: Changeset; let tokens: Int; var usage: Usage?; var model = "" }

/// Startet ein Anbieter-Programm ohne Zugriff auf Projekte und, wo möglich, ohne Werkzeuge.
final class AgentRunner: @unchecked Sendable {
    private var process: Process?
    private var stopped = false
    func cancel() { stopped = true; process?.terminate() }

    static func environment(for executable: URL) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") && !$0.key.hasPrefix("ANTHROPIC") && !$0.key.hasPrefix("GROK") && !$0.key.hasPrefix("CODEX") }
        environment["PATH"] = "\(executable.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        return environment
    }

    /// Kurzer Aufruf, zum Beispiel für die Version.
    static func call(_ executable: URL, _ arguments: [String]) async -> (text: String, code: Int32) {
        await Task.detached {
            let process = Process(), pipe = Pipe()
            process.executableURL = executable; process.arguments = arguments
            process.environment = environment(for: executable); process.currentDirectoryURL = FileManager.default.temporaryDirectory
            process.standardOutput = pipe; process.standardError = pipe; process.standardInput = FileHandle.nullDevice
            let exit = process.exit
            guard (try? process.run()) != nil else { return ("", -1) }
            let timeout = Task.detached { try await Task.sleep(for: .seconds(20)); process.terminate() }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let code = await exit.value; timeout.cancel()
            return (String(decoding: data, as: UTF8.self), code)
        }.value
    }

    static func status(of provider: Provider) async -> ProviderStatus {
        guard let executable = provider.executable else { return ProviderStatus() }
        var status = ProviderStatus(path: executable.path(percentEncoded: false))
        status.version = await call(executable, ["--version"]).text.firstMatch(of: /\d+\.\d+[.\d]*/).map { String($0.output) } ?? ""
        switch provider.id {
        case "claude":
            let text = await call(executable, ["auth", "status"]).text
            if let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any], let on = json["loggedIn"] as? Bool {
                status.login = on ? .yes((json["subscriptionType"] as? String ?? "").capitalized) : .no
            }
        case "gemini":
            status.login = await call(executable, ["login", "--status"]).code == 0 ? .yes("Google, Antigravity") : .no
            if status.login != .no { status.models = antigravityModels(await call(executable, ["models"]).text) }
        case "grok":
            let text = await call(executable, ["models"]).text
            status.login = text.localizedCaseInsensitiveContains("not authenticated") ? .no : text.contains("grok-") ? .yes("") : .unknown
            status.models = Self.grokModels(text)
        default:
            status.login = await call(executable, ["login", "status"]).code == 0 ? .yes("ChatGPT") : .no
            status.models = codexModels()
        }
        return status
    }

    /// Aus „grok-4.7-build-fast“ wird „Grok 4.7 Build Fast“.
    static func grokModels(_ text: String) -> [AgentModel] {
        text.matches(of: /(?m)^\s*[*-] (grok-[\w.-]+)/).map { match in
            AgentModel(id: String(match.1), name: match.1.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " "), efforts: [.low, .medium, .high])
        }
    }
    /// Jede Zeile ist ein Modell mit festem Denkaufwand. Karto fasst sie je Modell zusammen.
    static func antigravityModels(_ text: String) -> [AgentModel] {
        var result: [AgentModel] = []
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t").map(String.init)
            guard parts.count == 2, let dash = parts[0].lastIndex(of: "-"), let effort = Effort(rawValue: String(parts[0][parts[0].index(after: dash)...])) else { continue }
            let id = String(parts[0][..<dash]), name = parts[1].replacingOccurrences(of: #" \(.*\)$"#, with: "", options: .regularExpression)
            if let i = result.firstIndex(where: { $0.id == id }) { result[i].efforts.append(effort) } else { result.append(.init(id: id, name: name, efforts: [effort])) }
        }
        return result.map { model in var model = model; model.efforts = Effort.allCases.filter(model.efforts.contains); return model }
    }
    /// Codex merkt sich die verfügbaren Modelle selbst.
    private static func codexModels() -> [AgentModel] {
        let file = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/models_cache.json")
        guard let data = try? Data(contentsOf: file), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let list = json["models"] as? [[String: Any]] else { return [] }
        return Provider.codex.models + list.filter { $0["visibility"] as? String == "list" }.compactMap { item in
            (item["slug"] as? String).map { slug in
                AgentModel(id: slug, name: item["display_name"] as? String ?? slug, efforts: (item["supported_reasoning_levels"] as? [[String: Any]] ?? []).compactMap { ($0["effort"] as? String).flatMap(Effort.init(rawValue:)) })
            }
        }
    }

    /// Claude und Antigravity nennen den Verbrauch auf Anfrage, ohne dafür ein Modell zu benutzen. Grok Build und Codex verraten ihn nicht.
    static func usage(of provider: Provider) async -> Usage? {
        guard let executable = provider.executable else { return nil }
        switch provider.id {
        case "claude":
            let text = await call(executable, ["-p", "/usage", "--output-format", "json", "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--no-session-persistence"]).text
            let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
            return claudeUsage(json?["result"] as? String ?? "")
        case "gemini": return antigravityUsage(Data(await call(executable, ["usage", "--json"]).text.utf8))
        default: return nil
        }
    }
    /// Liest Zeilen wie „Current week (all models): 46% used · resets Dec 16 at 11pm (Europe/Berlin)“.
    static func claudeUsage(_ text: String, now: Date = .now) -> Usage? {
        let windows = text.matches(of: /(?m)^Current (session|week)(?: \(([^)]+)\))?: (\d+(?:\.\d+)?)% used(.*)$/).map { match -> Usage.Window in
            let scope = match.2.map { $0.replacingOccurrences(of: " only", with: "") } ?? "", used = Double(match.3) ?? 0
            return .init(name: match.1 == "session" ? L("5 Stunden") : L("Woche"), used: used / 100, resets: resetDate(String(match.4), now: now), group: scope == "all models" ? "" : scope)
        }
        return windows.isEmpty ? nil : Usage(windows: windows)
    }
    /// Das Jahr fehlt in der Angabe. Es gilt das nächste, in dem der Zeitpunkt noch nicht lange vorbei ist.
    private static func resetDate(_ text: String, now: Date) -> Date? {
        guard let match = text.firstMatch(of: /resets ([A-Z][a-z]{2} \d{1,2}) at (\d{1,2})(?::(\d{2}))?(am|pm)(?: \(([^)]+)\))?/) else { return nil }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX"); format.timeZone = match.5.flatMap { TimeZone(identifier: String($0)) } ?? .current
        format.dateFormat = "yyyy MMM d h:mma"
        let year = Calendar(identifier: .gregorian).component(.year, from: now)
        return [year, year + 1].lazy.compactMap { format.date(from: "\($0) \(match.1) \(match.2):\(match.3 ?? "00")\(match.4.uppercased())") }.first { $0 > now.addingTimeInterval(-86_400) }
    }
    static func antigravityUsage(_ data: Data) -> Usage? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let command = json["command"] as? [String: Any],
              let groups = (command["data"] as? [String: Any])?["groups"] as? [[String: Any]] else { return nil }
        let dates = ISO8601DateFormatter()
        return Usage(windows: groups.flatMap { group in
            (group["buckets"] as? [[String: Any]] ?? []).compactMap { bucket -> Usage.Window? in
                guard let left = bucket["remaining_fraction"] as? Double else { return nil }
                return .init(name: Usage.title(bucket["window"] as? String ?? ""), used: 1 - left, resets: (bucket["reset_time"] as? String).flatMap(dates.date), group: group["name"] as? String ?? "")
            }.sorted { $0.name < $1.name }
        })
    }

    func run(_ provider: Provider, _ request: AgentRequest, progress: @escaping @MainActor (String) -> Void) async throws -> AgentOutput {
        guard let executable = provider.executable else { throw AgentError.failed(L("\(provider.name) ist nicht installiert")) }
        let folder = FileManager.default.temporaryDirectory.appending(path: "karto-agent-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        func write(_ name: String, _ data: Data) throws -> String { let file = folder.appending(path: name); try data.write(to: file); return file.path }

        let process = Process(), input = Pipe(), output = Pipe(), errors = Pipe()
        process.executableURL = executable
        process.currentDirectoryURL = folder
        var body = Data()
        let joined = "<anweisung>\n\(request.system)\nBenutze keine Werkzeuge.\n</anweisung>\n\n\(request.prompt)"
        switch provider.id {
        case "gemini":
            guard joined.utf8.count < 800_000 else { throw AgentError.failed(L("Der Auftrag ist zu lang für Gemini")) }
            process.arguments = ["-p", joined, "--output-format", "stream-json", "--json-schema", request.schema, "--model", "\(request.model)-\(request.effort.rawValue)",
                                 "--disable-slash-commands", "--sandbox", "--settings", #"{"toolPermission":"strict"}"#]
        case "grok":
            process.arguments = ["--prompt-file", try write("auftrag.txt", Data(request.prompt.utf8)), "--verbatim", "--output-format", "streaming-messages-json", "--include-partial-messages",
                                 "--json-schema", request.schema, "--system-prompt-override", request.system, "--model", request.model, "--reasoning-effort", request.effort.rawValue,
                                 "--tools", "", "--disable-web-search", "--no-subagents", "--no-plan", "--max-turns", "2"]
        case "codex":
            var arguments = ["exec", "--json", "--output-schema", try write("schema.json", Data(request.schema.utf8)), "--sandbox", "read-only", "--skip-git-repo-check", "--ephemeral", "--ignore-user-config",
                             "-c", "model_reasoning_effort=\"\(request.effort.rawValue)\""]
            if !request.model.isEmpty { arguments += ["-m", request.model] }
            for (i, image) in request.images.enumerated() { arguments += ["-i", try write("bild\(i).jpg", image.data)] }
            process.arguments = arguments + ["-"]
            body = Data(joined.utf8)
        default:
            process.arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                                 "--json-schema", request.schema, "--system-prompt", request.system, "--model", request.model, "--effort", request.effort.rawValue,
                                 "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--disable-slash-commands", "--no-session-persistence"]
            let content: [[String: Any]] = request.images.map { ["type": "image", "source": ["type": "base64", "media_type": $0.mime, "data": $0.data.base64EncodedString()]] }
                + [["type": "text", "text": request.prompt]]
            body = try JSONSerialization.data(withJSONObject: ["type": "user", "message": ["role": "user", "content": content]]) + Data("\n".utf8)
        }
        process.environment = Self.environment(for: executable)
        process.standardInput = input; process.standardOutput = output; process.standardError = errors
        self.process = process
        let exit = process.exit
        try process.run()
        let payload = body
        Task.detached { try? input.fileHandleForWriting.write(contentsOf: payload); try? input.fileHandleForWriting.close() }
        let errorText = Task.detached { String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) }

        var parser = StreamParser()
        for try await line in output.fileHandleForReading.bytes.lines {
            if parser.read(line) { let text = parser.partial; await progress(text) }
        }
        _ = await exit.value
        if stopped { throw CancellationError() }
        return try parser.finish(errors: await errorText.value, provider: provider)
    }
}

private extension Process {
    /// Meldet das Ende zuverlässig. waitUntilExit verpasst es, wenn der startende Thread inzwischen etwas anderes tut. Vor run() abrufen.
    var exit: Task<Int32, Never> {
        let stream = AsyncStream<Int32> { next in terminationHandler = { next.yield($0.terminationStatus); next.finish() } }
        return Task.detached { for await code in stream { return code }; return -1 }
    }
}

/// Liest die Zeilenformate aller Anbieter.
struct StreamParser {
    private(set) var partial = ""
    private(set) var usage: Usage?
    private(set) var model = ""
    private var result: [String: Any]?
    private var structured: [String: Any]?
    private var text = ""
    private var failure = ""
    private var tokens = 0

    /// true, wenn neuer Text dazukam.
    mutating func read(_ line: String) -> Bool {
        guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return false }
        let type = json["type"] as? String ?? json["event"] as? String ?? ""
        switch type {
        // Claude Code und Grok
        case "system": if let name = json["model"] as? String { model = name }; return false
        case "rate_limit_event":
            if let windows = (json["rate_limit_info"] as? [String: Any])?["unifiedWindows"] as? [String: [String: Any]] {
                usage = Usage(windows: windows.compactMap { key, value in
                    (value["utilization"] as? Double).map { .init(name: Usage.title(key), used: $0, resets: (value["resetsAt"] as? Double).map(Date.init(timeIntervalSince1970:))) }
                }.sorted { $0.name < $1.name })
            }
            return false
        case "stream_event":
            guard let event = json["event"] as? [String: Any] else { return false }
            if event["type"] as? String == "message_start" { partial = ""; return false }
            guard let delta = event["delta"] as? [String: Any], let text = delta["partial_json"] as? String ?? delta["text"] as? String, !text.isEmpty else { return false }
            partial += text; return true
        case "result":
            // Antigravity verpackt das Ergebnis eine Ebene tiefer.
            let body = json["result"] as? [String: Any] ?? json
            result = body; structured = body["structured_output"] as? [String: Any]
            text = body["result"] as? String ?? body["response"] as? String ?? ""
            if body["is_error"] as? Bool == true || body["status"] as? String == "ERROR" { failure = (body["errors"] as? [String])?.first ?? body["error"] as? String ?? (text.isEmpty ? L("Unbekannter Fehler") : text) }
            tokens = Self.count(body["usage"])
            return false
        // Antigravity
        case "step_update":
            guard let step = json["step_update"] as? [String: Any], step["step_type"] as? String == "agent_response", let delta = step["text_delta"] as? String, !delta.isEmpty else { return false }
            partial += delta; return true
        // Codex
        case "item.completed", "item.updated":
            guard let item = json["item"] as? [String: Any], item["type"] as? String == "agent_message", let message = item["text"] as? String else { return false }
            partial = message; text = message; result = result ?? [:]; return true
        case "turn.completed": tokens = Self.count(json["usage"]); result = result ?? [:]; return false
        case "turn.failed", "error": failure = (json["error"] as? [String: Any])?["message"] as? String ?? json["message"] as? String ?? L("Unbekannter Fehler"); result = result ?? [:]; return false
        default: return false
        }
    }
    private static func count(_ usage: Any?) -> Int {
        let usage = usage as? [String: Any] ?? [:]
        if let total = usage["total_tokens"] as? Int { return total }
        return ["input_tokens", "output_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"].reduce(0) { $0 + (usage[$1] as? Int ?? 0) }
    }

    func finish(errors: String, provider: Provider) throws -> AgentOutput {
        guard result != nil else { throw AgentError.failed(errors.isEmpty ? L("Keine Antwort von \(provider.name)") : String(errors.prefix(300))) }
        if !failure.isEmpty {
            let lower = failure.lowercased()
            if ["not signed in", "/login", "not logged in", "unauthorized", "not authenticated"].contains(where: lower.contains) { throw AgentError.failed(L("\(provider.name) ist nicht angemeldet. Das geht in den Einstellungen unter Agent.")) }
            if ["credits balance", "resource_exhausted", "quota", "usage limit", "rate limit"].contains(where: lower.contains) { throw AgentError.failed(L("Das Limit bei \(provider.name) ist gerade aufgebraucht.")) }
            throw AgentError.failed(String(failure.prefix(300)))
        }
        let body: Data = if let structured { try JSONSerialization.data(withJSONObject: structured) } else if text.contains("{") { Data(text.utf8) } else { Data(partial.utf8) }
        guard let changes = try? JSONDecoder().decode(Changeset.self, from: body) else { throw AgentError.failed(L("Die Antwort war nicht lesbar")) }
        return AgentOutput(changes: changes, tokens: tokens, usage: usage, model: model)
    }
}
