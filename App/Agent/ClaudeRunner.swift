import Foundation

/// Vorschlag des Agenten. Wird erst nach Freigabe angewendet.
struct Changeset: Codable, Equatable {
    struct Create: Codable, Equatable { var deck: String; var notetype: String; var fields: [String]; var tags: [String] }
    struct Update: Codable, Equatable { var note_id: String; var fields: [String]; var tags: [String] }
    struct Move: Codable, Equatable { var note_id: String; var deck: String }
    var message: String
    var create: [Create]
    var update: [Update]
    var move: [Move]
    var delete: [String]
    var count: Int { create.count + update.count + move.count + delete.count }

    static let schema: String = {
        let strings = #"{"type":"array","items":{"type":"string"}}"#
        func object(_ properties: [(String, String)]) -> String {
            let body = properties.map { "\"\($0.0)\":\($0.1)" }.joined(separator: ",")
            let keys = properties.map { "\"\($0.0)\"" }.joined(separator: ",")
            return "{\"type\":\"object\",\"additionalProperties\":false,\"properties\":{\(body)},\"required\":[\(keys)]}"
        }
        let text = #"{"type":"string"}"#
        func list(_ item: String) -> String { "{\"type\":\"array\",\"items\":\(item)}" }
        return object([
            ("message", text),
            ("create", list(object([("deck", text), ("notetype", text), ("fields", strings), ("tags", strings)]))),
            ("update", list(object([("note_id", text), ("fields", strings), ("tags", strings)]))),
            ("move", list(object([("note_id", text), ("deck", text)]))),
            ("delete", strings),
        ])
    }()
}

enum AgentError: LocalizedError {
    case missing, failed(String)
    var errorDescription: String? {
        switch self {
        case .missing: "Claude Code ist nicht installiert"
        case .failed(let text): text
        }
    }
}

/// Startet die lokal installierte Claude Code CLI ohne Werkzeuge und ohne Projektzugriff.
final class ClaudeRunner: @unchecked Sendable {
    struct Output { let changes: Changeset; let tokens: Int }

    static var executable: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.claude/local/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(filePath: $0) }
    }

    private var process: Process?
    func cancel() { process?.terminate() }

    func run(system: String, prompt: String, model: String) async throws -> Output {
        guard let executable = Self.executable else { throw AgentError.missing }
        let folder = FileManager.default.temporaryDirectory.appending(path: "karto-agent")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let process = Process(), input = Pipe(), output = Pipe(), errors = Pipe()
        process.executableURL = executable
        process.currentDirectoryURL = folder
        process.arguments = ["-p", "--output-format", "json", "--json-schema", Changeset.schema, "--system-prompt", system, "--model", model,
                             "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--disable-slash-commands", "--no-session-persistence"]
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") && !$0.key.hasPrefix("ANTHROPIC") }
        environment["PATH"] = "\(executable.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        process.environment = environment
        process.standardInput = input; process.standardOutput = output; process.standardError = errors
        self.process = process
        try process.run()
        async let err = Task.detached { errors.fileHandleForReading.readDataToEndOfFile() }.value
        async let out = Task.detached { output.fileHandleForReading.readDataToEndOfFile() }.value
        Task.detached { try? input.fileHandleForWriting.write(contentsOf: Data(prompt.utf8)); try? input.fileHandleForWriting.close() }
        let (data, errorData) = await (out, err)
        process.waitUntilExit()
        if process.terminationReason == .uncaughtSignal || process.terminationStatus == 143 { throw CancellationError() }
        return try Self.parse(data, fallback: String(decoding: errorData, as: UTF8.self))
    }

    static func parse(_ data: Data, fallback: String) throws -> Output {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AgentError.failed(fallback.isEmpty ? "Keine Antwort von Claude Code" : String(fallback.prefix(400)))
        }
        let text = json["result"] as? String ?? ""
        if json["is_error"] as? Bool == true { throw AgentError.failed(text.isEmpty ? "Claude Code meldet einen Fehler" : text) }
        let body: Data = if let structured = json["structured_output"] { try JSONSerialization.data(withJSONObject: structured) } else { Data(text.utf8) }
        guard let changes = try? JSONDecoder().decode(Changeset.self, from: body) else { throw AgentError.failed("Antwort war nicht lesbar") }
        let usage = json["usage"] as? [String: Any] ?? [:]
        let tokens = ["input_tokens", "output_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"].reduce(0) { $0 + (usage[$1] as? Int ?? 0) }
        return Output(changes: changes, tokens: tokens)
    }
}
