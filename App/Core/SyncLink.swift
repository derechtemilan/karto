import Foundation

/// Die Sammlung aus der Cloud, wie sie zum Abgleich auf dem Gerät liegt.
struct SyncCopy: Sendable {
    let root: URL
    /// Ankis Sync-Server erwartet die Dateien in einem Ordner mit dem Namen des Nutzers.
    static let user = "karto"
    var folder: URL { root.appending(path: Self.user) }
    var collection: URL { folder.appending(path: "collection.anki2") }
    var mediaList: URL { folder.appending(path: "media.db") }
    /// Neue Dateien aus der Cloud, bevor der Kern sie übernimmt.
    var staged: URL { folder.appending(path: "media") }
}

/// Was ein Kern für den Sync können muss: die offene Sammlung mit der Kopie aus der Cloud zusammenführen.
/// Alles andere, also Cloud, Archiv und Prüfungstermine, erledigt `SyncRun` für beide Kerne gleich.
protocol SyncLink: Sendable {
    /// Trennt verschiedene Notizen oder Karten, die auf beiden Seiten dieselbe ID tragen. `usn`: ab hier ist die Kopie für das Gerät neu.
    func separate(since usn: Int64) throws
    /// Merkt alles, was nach `since` geändert wurde, wieder als nicht übertragen vor, und holt beim nächsten Abgleich alles aus der Kopie.
    /// Neuere Änderungen gewinnen dabei wie sonst auch. Der Abgleich soll gleich danach kommen.
    func remark(since: Double) throws
    func start() throws
    /// Darf mehrmals gerufen werden, auch nach weiteren Änderungen an der Sammlung.
    func merge(choice: SyncChoice?) throws -> SyncResult
    /// Danach gilt jede Änderung an der Sammlung sicher als neuer als der letzte Abgleich.
    func settle() async throws
    func mergeMedia() async throws
    /// Danach ist die Kopie geschlossen und darf gelesen werden. Mehrfach aufrufbar.
    func stop()
}

enum SyncResult: Sendable { case merged, replaced, needsChoice }
