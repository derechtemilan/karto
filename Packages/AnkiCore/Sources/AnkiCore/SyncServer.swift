import AnkiCoreFFI
import Foundation

/// Ankis Sync-Server für genau einen Nutzer, nur auf diesem Gerät erreichbar (127.0.0.1).
///
/// Karto legt die Kopie aus iCloud oder Google Drive in `folder/<user>` und gleicht die
/// Sammlung mit einem normalen Anki-Sync dagegen ab. So führt Ankis eigener Code zusammen,
/// ohne dass ein Server im Internet nötig ist.
public final class AnkiSyncServer: @unchecked Sendable {
    public let port: UInt16
    private let lock = NSLock()
    private var handle: OpaquePointer?

    public init(folder: URL, user: String, password: String) throws {
        var port: UInt16 = 0
        var error = AnkiCoreResult(status: ANKICORE_STATUS_OK, data: AnkiCoreBuffer(ptr: nil, len: 0, cap: 0))
        let handle = ankicore_sync_server_start(folder.path, user, password, &port, &error)
        defer { ankicore_buffer_free(error.data) }
        guard let handle else {
            let text = error.data.ptr.map { String(decoding: UnsafeBufferPointer(start: $0, count: error.data.len), as: UTF8.self) } ?? ""
            throw AnkiCoreError.internalError(text.isEmpty ? "Sync-Server startet nicht" : text)
        }
        self.handle = handle
        self.port = port
    }

    /// Adresse für `SyncLoginRequest.endpoint`.
    public var endpoint: String { "http://127.0.0.1:\(port)/" }

    /// Hält den Server an und wartet, bis er seine Sammlung geschlossen hat. Mehrfach aufrufbar.
    public func stop() {
        lock.lock()
        let handle = self.handle
        self.handle = nil
        lock.unlock()
        if let handle { ankicore_sync_server_stop(handle) }
    }

    deinit { stop() }
}
