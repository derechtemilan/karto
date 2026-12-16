import Foundation
import KartoCoreFFI

public struct KartoCoreError: LocalizedError, Decodable, Sendable {
    public let code: String, message: String
    public init(code: String, message: String) { self.code = code; self.message = message }
    public var errorDescription: String? { message }
}

/// Dünne Hülle um den Rust-Kern: Methodenname und JSON hinein, JSON heraus.
public final class KartoEngine: @unchecked Sendable {
    private let handle: OpaquePointer
    public init() { handle = karto_core_new() }
    deinit { karto_core_free(handle) }

    private struct Nothing: Codable {}

    public func call<Output: Decodable>(_ method: String, _ input: some Encodable, as type: Output.Type = Output.self) throws -> Output {
        let data = try JSONEncoder().encode(input)
        let result = data.withUnsafeBytes { karto_core_call(handle, method, $0.bindMemory(to: UInt8.self).baseAddress, data.count) }
        defer { karto_core_release(result) }
        let bytes = result.ptr.map { Data(bytesNoCopy: $0, count: result.len, deallocator: .none) } ?? Data()
        guard result.status == 0 else { throw (try? JSONDecoder().decode(KartoCoreError.self, from: bytes)) ?? KartoCoreError(code: "internal", message: "KartoCore: \(method)") }
        return try JSONDecoder().decode(type, from: bytes)
    }
    public func call<Output: Decodable>(_ method: String, as type: Output.Type = Output.self) throws -> Output { try call(method, Nothing(), as: type) }
    public func run(_ method: String, _ input: some Encodable) throws { _ = try call(method, input, as: Nothing.self) }
    public func run(_ method: String) throws { _ = try call(method, Nothing(), as: Nothing.self) }
    /// Anteil der laufenden Arbeit von 0 bis 1. Wartet nicht auf sie.
    public var progress: Double { Double(karto_core_progress(handle)) / 1000 }
    /// Bittet die laufende Arbeit aufzuhören. Sie endet dann mit dem Fehler `cancelled`.
    public func cancel() { karto_core_cancel(handle) }
    /// Antwort ungelesen, für Werte, die selbst JSON sind.
    public func raw(_ method: String, _ input: some Encodable) throws -> Data {
        let data = try JSONEncoder().encode(input)
        let result = data.withUnsafeBytes { karto_core_call(handle, method, $0.bindMemory(to: UInt8.self).baseAddress, data.count) }
        defer { karto_core_release(result) }
        let bytes = result.ptr.map { Data(bytes: $0, count: result.len) } ?? Data()
        guard result.status == 0 else { throw (try? JSONDecoder().decode(KartoCoreError.self, from: bytes)) ?? KartoCoreError(code: "internal", message: "KartoCore: \(method)") }
        return bytes
    }
}
