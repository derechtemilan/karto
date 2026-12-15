import AnkiCore
import Foundation

/// Sync mit Ankis Kern: Auf der Kopie läuft Ankis eigener Sync-Server, die Sammlung gleicht sich normal dagegen ab.
final class AnkiSyncLink: SyncLink, @unchecked Sendable {
    private let client: AnkiCoreBackendClient
    private let place: CollectionPlace, copy: SyncCopy
    private var server: AnkiSyncServer?
    private var auth = Anki_Sync_SyncAuth()

    init(client: AnkiCoreBackendClient, place: CollectionPlace, copy: SyncCopy) { self.client = client; self.place = place; self.copy = copy }

    func start() throws {
        let password = UUID().uuidString
        let server = try AnkiSyncServer(folder: copy.root, user: SyncCopy.user, password: password)
        self.server = server
        var login = Anki_Sync_SyncLoginRequest()
        login.username = SyncCopy.user; login.password = password; login.endpoint = server.endpoint
        auth = try client.syncLogin(login)
        auth.endpoint = server.endpoint
    }
    func stop() { server?.stop(); server = nil }

    func merge(choice: SyncChoice?) throws -> SyncResult {
        var request = Anki_Sync_SyncCollectionRequest()
        request.auth = auth; request.syncMedia = false
        var full = Anki_Sync_FullUploadOrDownloadRequest(); full.auth = auth
        switch try client.syncCollection(request).required {
        case .fullDownload: full.upload = false
        case .fullUpload: full.upload = true
        case .fullSync:
            if try isEmpty() { full.upload = false }
            else if let choice { full.upload = choice == .device }
            else { return .needsChoice }
        default: return .merged
        }
        try client.fullUploadOrDownload(full)
        return .replaced
    }
    /// Anki vergleicht nur die Änderungszeit in Millisekunden. Fiele eine Änderung in dieselbe wie das Ende des Abgleichs,
    /// hielte Anki beide Seiten für gleich, und sie bliebe auf diesem Gerät liegen.
    func settle() async throws { try await Task.sleep(for: .milliseconds(2)) }

    func mergeMedia() async throws {
        try client.syncMedia(auth)
        let deadline = Date.now.addingTimeInterval(1800)
        while try client.mediaSyncStatus().active {
            guard Date.now < deadline else { try? client.abortMediaSync(); throw CancellationError() }
            try await Task.sleep(for: .milliseconds(150))
        }
    }

    func remark(since: Double) throws { try whileClosed { try Self.remark(place.file, since: since) } }
    private static func remark(_ collection: URL, since: Double) throws {
        let db = try SQLiteFile(collection, readOnly: false)
        let seconds = Int64(since) - 120
        try db.run("""
            begin;
            update cards set usn = -1 where mod > \(seconds);
            update notes set usn = -1 where mod > \(seconds);
            update revlog set usn = -1 where id > \(seconds * 1000);
            update decks set usn = -1 where mtime_secs > \(seconds);
            update deck_config set usn = -1 where mtime_secs > \(seconds);
            update notetypes set usn = -1 where mtime_secs > \(seconds);
            update config set usn = -1 where mtime_secs > \(seconds);
            update tags set usn = -1;
            update graves set usn = -1;
            update col set mod = \(Int64(Date.now.timeIntervalSince1970 * 1000)), usn = 0;
            commit;
            """)
    }

    /// Anki hält die Sammlung exklusiv offen, für Arbeit an der Datei muss sie kurz zu.
    private func whileClosed(_ work: () throws -> Void) throws {
        try client.closeCollection(.init())
        let result = Result { try work() }
        var request = Anki_Collection_OpenCollectionRequest()
        request.collectionPath = place.file.path; request.mediaFolderPath = place.media.path; request.mediaDbPath = place.mediaIndex.path
        try client.openCollection(request)
        try result.get()
    }

    private func isEmpty() throws -> Bool {
        var request = Anki_Search_SearchRequest(); request.search = "deck:*"
        return try client.searchCards(request).ids.isEmpty
    }

    // MARK: Doppelte IDs

    /// Anki vergibt als ID die aktuelle Millisekunde. Legen zwei Geräte im selben Moment etwas an, tragen zwei verschiedene
    /// Notizen oder Karten dieselbe ID, und der Abgleich hielte sie für eine einzige. Dann bekommt die von hier vorher eine neue.
    func separate(since usn: Int64) throws {
        guard try hasTwins(since: usn) else { return }
        // Das passiert nur, wenn es wirklich eine doppelte ID gibt.
        try whileClosed { try Self.renumber(place.file, against: copy.collection) }
    }

    /// Steht in der Cloud seit `usn` etwas unter einer ID, die auf dem Gerät eine andere Notiz oder Karte bezeichnet?
    private func hasTwins(since usn: Int64) throws -> Bool {
        let server = try SQLiteFile(copy.collection, readOnly: true)
        let notes = try server.text("select id, guid from notes where usn >= \(usn)"), cards = try server.rows("select id, nid from cards where usn >= \(usn)")
        if !notes.isEmpty {
            let local = Set(try client.searchNotes(.init()).ids)
            for row in notes {
                guard let id = row[0].flatMap({ Int64($0) }), local.contains(id) else { continue }
                var request = Anki_Notes_NoteId(); request.nid = id
                if try client.getNote(request).guid != row[1] { return true }
            }
        }
        if !cards.isEmpty {
            let local = Set(try client.searchCards(.init()).ids)
            for row in cards {
                guard let id = row[0], local.contains(id) else { continue }
                var request = Anki_Cards_CardId(); request.cid = id
                if try client.getCard(request).noteID != row[1] { return true }
            }
        }
        return false
    }

    /// Gibt noch nicht übertragenen Notizen und Karten eine freie ID, wenn ihre in `server` etwas anderes bezeichnet.
    /// Erst die Notizen: Danach gehören zwei Karten mit gleicher ID genau dann zusammen, wenn auch ihre Notiz dieselbe ist.
    /// Die Sammlung muss dafür geschlossen sein.
    static func renumber(_ collection: URL, against server: URL) throws {
        let db = try SQLiteFile(collection, readOnly: false)
        try db.run("attach '\(server.path.replacing("'", with: "''"))' as cloud; begin")
        func free(_ table: String, after id: Int64) throws -> Int64 {
            var next = id + 1
            while try !db.rows("""
                select 1 from main.\(table) where id = \(next) union all select 1 from cloud.\(table) where id = \(next)
                union all select 1 from main.graves where oid = \(next) union all select 1 from cloud.graves where oid = \(next)
                """).isEmpty { next += 1 }
            return next
        }
        var last: Int64 = 0
        for id in try db.rows("select a.id from main.notes a join cloud.notes b on b.id = a.id where a.usn = -1 and a.guid <> b.guid order by a.id").compactMap(\.first) {
            guard let id else { continue }
            last = try free("notes", after: max(id, last))
            try db.run("update main.notes set id = \(last) where id = \(id); update main.cards set nid = \(last), usn = -1 where nid = \(id)")
        }
        last = 0
        for id in try db.rows("select a.id from main.cards a join cloud.cards b on b.id = a.id where a.usn = -1 and a.nid <> b.nid order by a.id").compactMap(\.first) {
            guard let id else { continue }
            last = try free("cards", after: max(id, last))
            try db.run("update main.cards set id = \(last) where id = \(id); update main.revlog set cid = \(last), usn = -1 where cid = \(id)")
        }
        try db.run("commit")
    }
}
