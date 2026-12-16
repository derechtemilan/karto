import Foundation

/// Welche Seite bleibt, wenn Cloud und Gerät nicht zusammenpassen.
enum SyncChoice: Sendable { case cloud, device }

/// Merkt sich pro Speicherort, welchen Stand dieses Gerät zuletzt kannte.
struct SyncState: Codable, Sendable {
    var device = String(UUID().uuidString.lowercased().filter(\.isLetter).prefix(8)).padding(toLength: 8, withPad: "k", startingAt: 0)
    /// Stand in der Cloud, auf dem die Sammlung dieses Geräts zuletzt aufsetzte.
    var basis: String?
    /// Beginn des Syncs, der `basis` erzeugt oder bestätigt hat.
    var basisTime: Double = 0
    /// Bis zu diesem Zeitpunkt ist sicher alles in der Cloud angekommen.
    var confirmedTime: Double = 0
    /// Stand, der gerade als Server-Kopie auf dem Gerät liegt.
    var cached: String?
    /// Änderungszähler der Cloud nach dem letzten Sync. Alles ab hier kennt dieses Gerät noch nicht. Optional, damit alte Dateien lesbar bleiben.
    var usn: Int64?
    var last: Double?
    /// Ein Abgleich hat begonnen, sein Ergebnis ist aber noch nicht hochgeladen. Optional, damit alte Dateien lesbar bleiben.
    var pending: Bool?
    /// So viele Bilder und Töne liegen noch in der Cloud und kommen getrennt nach. Optional, damit alte Dateien lesbar bleiben.
    var waiting: Int?
    /// Prüfungstermine nach früheren Abgleichen, je Kennung. `examOrder` nennt die Kennungen, die älteste zuerst.
    var exams: [String: [Exam]]?
    var examOrder: [String]?
    var examStamp: String?
    /// Lernkern des letzten Abgleichs, siehe `LearningCore.name`. Fehlt er, war es Ankis.
    var core: String?
    /// Aufbau der Sammlung nach dem letzten Abgleich. Optional, damit alte Dateien lesbar bleiben.
    var schema: Int64?
    /// Aufbau nach einem Umbau an Notiztypen, der noch in die Cloud muss, siehe `SyncRun.safeChoice`.
    var rebuilt: Int64?
}
