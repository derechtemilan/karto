import Foundation
import KartoCore

/// Sync mit Kartos Kern: Er führt beide Dateien direkt zusammen, ohne Server.
struct KartoSyncLink: SyncLink {
    let engine: KartoEngine
    let place: CollectionPlace, copy: SyncCopy

    // Doppelte IDs trennt der Kern beim Zusammenführen selbst, und Änderungen erkennt er nicht nur an der Uhrzeit.
    func separate(since usn: Int64) {}
    /// Der Kern merkt sich dabei, was hier wirklich neu ist. Das gilt nur, solange die Sammlung offen bleibt.
    func remark(since: Double) throws { try engine.run("syncRemark", ["since": Int64(since)]) }
    func start() {}
    func settle() {}
    func stop() {}

    func merge(choice: SyncChoice?) throws -> SyncResult {
        struct Input: Encodable { let server: String, choice: String? }
        struct Output: Decodable { let action: String }
        do {
            let choice = choice.map { $0 == .cloud ? "cloud" : "device" }
            switch try engine.call("syncMerge", Input(server: copy.collection.path, choice: choice), as: Output.self).action {
            case "needsChoice": return .needsChoice
            case "upload", "download": return .replaced
            default: return .merged
            }
        } catch let error as KartoCoreError {
            let text: String? = switch error.code {
            case "corrupt": L("Der Stand in der Cloud ist beschädigt. Auf diesem Gerät wurde nichts verändert.")
            case "version", "tooNew": L("Der Stand in der Cloud stammt aus einer neueren Version.")
            case "mismatch": L("Die beiden Sammlungen passen nicht zusammen. Auf diesem Gerät wurde nichts verändert.")
            default: nil
            }
            throw text.map { KartoCoreError(code: error.code, message: $0) } ?? error
        }
    }

    func mergeMedia() throws {
        struct Output: Decodable { let waiting: [String] }
        _ = try engine.call("syncMedia", ["folder": place.media.path, "staged": copy.staged.path, "index": place.root.appending(path: "medien.db").path,
                                          "serverIndex": copy.mediaList.path], as: Output.self)
    }
}
