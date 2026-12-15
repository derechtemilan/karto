import AnkiCore
import Foundation
import SQLite3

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
    /// Prüfungstermine nach früheren Abgleichen, je Kennung. `examOrder` nennt die Kennungen, die älteste zuerst.
    var exams: [String: [Exam]]?
    var examOrder: [String]?
    var examStamp: String?
}

/// Ein Stand der Sammlung in der Cloud. Jeder Sync legt einen neuen an, überschrieben wird nie.
/// Der Name enthält Nummer, Gerät und das Gerät des Vorgängers, so lässt sich der Verlauf ohne weitere Datei verfolgen.
struct Snapshot: Hashable, Sendable {
    let gen: Int, device: String, parent: String
    var name: String { "sammlung-\(String(format: "%08d", gen))-\(device)-\(parent).karto" }

    init(gen: Int, device: String, parent: String) { self.gen = gen; self.device = device; self.parent = parent }
    init?(name: String) {
        guard let match = name.wholeMatch(of: /sammlung-(\d{8})-([a-z]+)-([a-z]+)\.karto/), let gen = Int(match.1) else { return nil }
        self.init(gen: gen, device: String(match.2), parent: String(match.3))
    }

    /// Bei zwei Ständen mit derselben Nummer gewinnt überall derselbe: das kleinere Gerätekürzel.
    static func newest(_ all: some Sequence<Snapshot>) -> Snapshot? {
        all.max { $0.gen != $1.gen ? $0.gen < $1.gen : $0.device > $1.device }
    }
}

/// Ein Sync-Durchlauf. Läuft abseits des Hauptthreads.
///
/// Ablauf: Den neuesten Stand aus der Cloud als Server-Kopie ablegen, Ankis Sync-Server darauf starten,
/// die Sammlung normal dagegen abgleichen, die geänderte Kopie als neuen Stand hochladen.
/// Bilder und Audio liegen einzeln in der Cloud, benannt nach ihrer Prüfsumme.
struct SyncRun: Sendable {
    let client: AnkiCoreBackendClient
    let store: any CloudStore
    let home: URL
    let mediaFolder: URL
    let media: Bool
    let provider: String

    static let user = "karto"
    static let keep = 10
    var folder: URL { home.appending(path: "Sync") }
    var serverRoot: URL { folder.appending(path: "server-\(provider)") }
    var serverFolder: URL { serverRoot.appending(path: Self.user) }
    var staged: URL { serverFolder.appending(path: "media") }
    var stateFile: URL { folder.appending(path: "zustand-\(provider).json") }
    var collection: URL { home.appending(path: "collection.anki2") }

    enum Outcome: Sendable { case done(changed: Bool, warning: String?), needsChoice }

    struct Remote: Sendable {
        var items: [String: CloudItem]
        var snapshots: Set<Snapshot>
        var head: Snapshot? { Snapshot.newest(snapshots) }
    }

    // MARK: Zustand

    func loadState() -> SyncState {
        (try? Data(contentsOf: stateFile)).flatMap { try? JSONDecoder().decode(SyncState.self, from: $0) } ?? SyncState()
    }
    func save(_ state: SyncState) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: stateFile, options: .atomic)
    }

    // MARK: Cloud lesen

    func look() async throws -> Remote {
        let items = try await store.list()
        return Remote(items: Dictionary(items.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a }),
                      snapshots: Set(items.compactMap { Snapshot(name: $0.name) }))
    }

    /// true, wenn der zuletzt von hier hochgeladene Stand nicht im Verlauf der Cloud liegt.
    /// Das passiert, wenn zwei Geräte gleichzeitig hochgeladen haben oder iCloud einen Stand spät zeigte.
    func isLost(_ remote: Remote, _ state: SyncState) -> Bool {
        guard let name = state.basis else { return false }
        guard let basis = Snapshot(name: name), var current = remote.head else { return true }
        while current.gen > basis.gen {
            guard let parent = remote.snapshots.first(where: { $0.gen == current.gen - 1 && $0.device == current.parent }) else { return true }
            current = parent
        }
        return current != basis
    }

    /// Prüft den zuletzt von hier hochgeladenen Stand. Liegt er im Verlauf, ist alles bis dahin sicher angekommen.
    /// true heißt: Er ist untergegangen und muss neu übertragen werden.
    func verify(_ remote: Remote, _ state: inout SyncState) -> Bool {
        if isLost(remote, state) { return true }
        if state.basis != nil { state.confirmedTime = state.basisTime }
        // Abgebrochen vor dem Hochladen, und inzwischen gilt ein anderer Stand: Die Server-Kopie mit den Änderungen wird gleich verworfen.
        return state.pending == true && (state.cached != remote.head?.name || !FileManager.default.fileExists(atPath: serverFolder.appending(path: "collection.anki2").path))
    }

    /// Markiert alles, was seit dem letzten sicheren Sync geändert wurde, wieder als nicht übertragen,
    /// und lässt sich beim nächsten Abgleich alles vom Server schicken. Neuere Änderungen gewinnen dabei wie sonst auch.
    /// Die Sammlung muss dafür geschlossen sein.
    static func remark(_ collection: URL, since: Double) throws {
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

    // MARK: Abgleich

    func merge(_ remote: Remote, _ state: inout SyncState, choice: SyncChoice?, start: Double) async throws -> Outcome {
        let files = FileManager.default
        try files.createDirectory(at: serverFolder, withIntermediateDirectories: true)
        let head = remote.head
        if state.cached != head?.name || (head != nil && !files.fileExists(atPath: serverFolder.appending(path: "collection.anki2").path)) {
            try clearServer()
            if let head { try await unpack(head) }
            state.cached = head?.name
            try save(state)
        }
        if let head, head.name != state.basis { try separate(since: isLost(remote, state) ? 0 : state.usn ?? 0) }
        try? files.removeItem(at: staged)
        try files.createDirectory(at: staged, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: staged) }
        let before = stamp()

        var warning: String?
        if media { warning = try await prefetch(remote) }

        // Ab hier gelten Änderungen auf dem Gerät als übertragen. Bricht es vor dem Hochladen ab, holt der nächste Lauf das nach.
        let unfinished = state.pending == true
        state.pending = true
        try save(state)

        let mine = try stampExams(state), theirs = serverSettings()
        let password = UUID().uuidString
        let server = try AnkiSyncServer(folder: serverRoot, user: Self.user, password: password)
        do {
            var login = Anki_Sync_SyncLoginRequest()
            login.username = Self.user; login.password = password; login.endpoint = server.endpoint
            var auth = try client.syncLogin(login)
            auth.endpoint = server.endpoint
            var request = Anki_Sync_SyncCollectionRequest()
            request.auth = auth; request.syncMedia = false
            let answer = try client.syncCollection(request)
            var upload: Bool?
            switch answer.required {
            case .fullDownload: upload = false
            case .fullUpload: upload = true
            case .fullSync:
                if try isEmpty() { upload = false }
                else if let choice { upload = choice == .device }
                else { server.stop(); state.pending = unfinished; try save(state); return .needsChoice }
            default: break
            }
            if let upload {
                var full = Anki_Sync_FullUploadOrDownloadRequest()
                full.auth = auth; full.upload = upload
                try client.fullUploadOrDownload(full)
            }
            if upload == nil {
                let archive = try keepArchive([mine.archive, theirs.archive].compactMap { $0 }), exams = try keepExams(mine, theirs, state)
                if archive || exams { _ = try client.syncCollection(request) }
            }
            if media {
                do { try client.syncMedia(auth); try await waitForMedia() }
                catch { warning = L("Bilder und Audio: \(error.localizedDescription)") }
            }
        } catch { server.stop(); throw error }
        server.stop()

        let changed = unfinished || stamp() != before
        if changed {
            if media { try await uploadMedia(remote) }
            let next = Snapshot(gen: (head?.gen ?? 0) + 1, device: state.device, parent: head?.device ?? "x")
            try await pack(as: next)
            state.basis = next.name; state.basisTime = start; state.cached = next.name
        } else {
            state.basis = head?.name; state.basisTime = start; state.confirmedTime = start
        }
        noteExams(&state)
        state.pending = nil
        state.usn = stamp()?.usn
        state.last = Date.now.timeIntervalSince1970
        try save(state)
        await tidy(remote, newest: Snapshot(name: state.basis ?? "") ?? head)
        return .done(changed: changed, warning: warning)
    }

    // MARK: Doppelte IDs

    /// Anki vergibt als ID die aktuelle Millisekunde. Legen zwei Geräte im selben Moment etwas an, tragen zwei verschiedene
    /// Notizen oder Karten dieselbe ID, und der Abgleich hielte sie für eine einzige. Dann bekommt die von hier vorher eine neue.
    private func separate(since usn: Int64) throws {
        guard try hasTwins(since: usn) else { return }
        // Anki hält die Sammlung exklusiv offen, deshalb kurz schließen. Das passiert nur, wenn es wirklich eine doppelte ID gibt.
        try client.closeCollection(.init())
        let result = Result { try Self.renumber(collection, against: serverFolder.appending(path: "collection.anki2")) }
        var request = Anki_Collection_OpenCollectionRequest()
        request.collectionPath = collection.path
        request.mediaFolderPath = mediaFolder.path
        request.mediaDbPath = home.appending(path: "collection.media.db2").path
        try client.openCollection(request)
        try result.get()
    }

    /// Steht in der Cloud seit `usn` etwas unter einer ID, die auf dem Gerät eine andere Notiz oder Karte bezeichnet?
    private func hasTwins(since usn: Int64) throws -> Bool {
        let server = try SQLiteFile(serverFolder.appending(path: "collection.anki2"), readOnly: true)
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

    // MARK: Einstellungen

    /// Anki überträgt Einstellungen nur als Ganzes, das zuletzt geänderte Gerät gewinnt. Archiv und Prüfungstermine liegen dort,
    /// und ohne Nachhelfen verschwände ein Termin, sobald das andere Gerät danach noch eine Karte beantwortet. Karto merkt sich darum
    /// beide Seiten vor dem Abgleich und führt sie danach zusammen.
    private struct Settings {
        var archive: Int64?
        var book = ExamBook()
        /// Kennung des Stands der Termine. Daran ist zu sehen, ob ein Gerät eine Änderung schon kannte, als es seine Einstellungen hochlud.
        var stamp = ""
    }
    private static let stampKey = "kartoExamsStand"
    private static let stampsKept = 20

    private static func settings(_ read: (String) -> Data?) -> Settings {
        Settings(archive: read(Library.archiveKey).flatMap { Int64(String(decoding: $0, as: UTF8.self)) },
                 book: read(Library.examKey).flatMap { try? JSONDecoder().decode(ExamBook.self, from: $0) } ?? ExamBook(),
                 stamp: read(stampKey).flatMap { try? JSONDecoder().decode(String.self, from: $0) } ?? "")
    }
    private func localSettings() -> Settings {
        Self.settings { name in var key = Anki_Generic_String(); key.val = name; return try? client.getConfigJson(key).json }
    }
    private func serverSettings() -> Settings {
        let db = try? SQLiteFile(serverFolder.appending(path: "collection.anki2"), readOnly: true)
        return Self.settings { name in (try? db?.text("select cast(val as text) from config where key = '\(name)'"))?.first?.first.flatMap { $0 }.map { Data($0.utf8) } }
    }
    private func write(_ name: String, _ value: Data) throws {
        var request = Anki_Config_SetConfigJsonRequest(); request.key = name; request.valueJson = value
        try client.setConfigJsonNoUndo(request)
    }
    private func setStamp(_ stamp: String) throws { try write(Self.stampKey, JSONEncoder().encode(stamp)) }

    /// Termine, die seit dem letzten Abgleich hier geändert wurden, bekommen eine neue Kennung.
    private func stampExams(_ state: SyncState) throws -> Settings {
        var mine = localSettings()
        if !Self.same(mine.book.exams, state.exams?[mine.stamp] ?? []) { mine.stamp = UUID().uuidString; try setStamp(mine.stamp) }
        return mine
    }
    private static func same(_ a: [Exam], _ b: [Exam]) -> Bool { a.sorted { $0.deck < $1.deck } == b.sorted { $0.deck < $1.deck } }

    /// true heißt: Etwas wurde gerichtet und muss noch einmal übertragen werden.
    private func keepExams(_ mine: Settings, _ theirs: Settings, _ state: SyncState) throws -> Bool {
        let now = localSettings()
        // Stand, von dem das andere Gerät ausging. Kennt es die letzte Änderung von hier noch nicht, fehlt ihm ein Termin nur, gelöscht hat es ihn nicht.
        let base = state.exams?[theirs.stamp] ?? state.examStamp.flatMap { state.exams?[$0] } ?? []
        func find(_ id: Int64, _ exams: [Exam]) -> Exam? { exams.first { $0.deck == id } }
        let merged = Set((base + mine.book.exams + theirs.book.exams).map(\.deck)).sorted().compactMap { id -> Exam? in
            let old = find(id, base), here = find(id, mine.book.exams), there = find(id, theirs.book.exams)
            return here == old ? there : there == old ? here : find(id, now.book.exams)
        }
        let stamp = Self.same(merged, theirs.book.exams) ? theirs.stamp : Self.same(merged, mine.book.exams) ? mine.stamp : UUID().uuidString
        guard !Self.same(merged, now.book.exams) || stamp != now.stamp else { return false }
        var book = now.book
        book.exams = merged
        // Heute gesetzte Limits beider Seiten bleiben bekannt, sonst hielte Karto sie für selbst eingestellte.
        for other in [mine.book, theirs.book] where other.day == book.day { book.limits.merge(other.limits) { kept, _ in kept } }
        if book.limits.isEmpty, let other = [mine.book, theirs.book].max(by: { $0.day < $1.day }), other.day > book.day { book.day = other.day; book.limits = other.limits }
        book.round = book.round ?? mine.book.round ?? theirs.book.round
        try write(Library.examKey, JSONEncoder().encode(book))
        try setStamp(stamp)
        return true
    }
    /// Merkt sich die Termine nach dem Abgleich unter ihrer Kennung.
    private func noteExams(_ state: inout SyncState) {
        let now = localSettings()
        var order = (state.examOrder ?? []).filter { $0 != now.stamp } + [now.stamp], known = state.exams ?? [:]
        known[now.stamp] = now.book.exams
        while order.count > Self.stampsKept { known[order.removeFirst()] = nil }
        state.exams = known; state.examOrder = order; state.examStamp = now.stamp
    }

    /// Hält fest, welcher Stapel das Archiv ist. Sonst stünden seine Karten wieder überall an.
    private func keepArchive(_ known: [Int64]) throws -> Bool {
        guard !known.isEmpty else { return false }
        let present = try client.deckTree(.init()).children.filter { known.contains($0.deckID) }, current = localSettings().archive
        // Haben beide Geräte gleichzeitig ihr erstes Archiv angelegt, liegen alle Stapel unter einem davon. Das andere ist leer.
        guard let root = present.first(where: { !$0.children.isEmpty }) ?? present.first else { return false }
        let spare = present.filter { $0.deckID != root.deckID && $0.children.isEmpty && $0.totalIncludingChildren == 0 }
        guard current != root.deckID || !spare.isEmpty else { return false }
        if current != root.deckID { try write(Library.archiveKey, Data(String(root.deckID).utf8)) }
        if !spare.isEmpty {
            var r = Anki_Decks_DeckIds(); r.dids = spare.map(\.deckID); _ = try client.removeDecks(r)
            // Auf der anderen Seite heißt dieses Archiv wegen des doppelten Namens „Archiv+“. Hin und zurück umbenannt, geht der richtige Name noch einmal mit.
            for name in [root.name + " neu", root.name] { var r = Anki_Decks_RenameDeckRequest(); r.deckID = root.deckID; r.newName = name; _ = try client.renameDeck(r) }
        }
        return true
    }

    private func isEmpty() throws -> Bool {
        var request = Anki_Search_SearchRequest(); request.search = "deck:*"
        return try client.searchCards(request).ids.isEmpty
    }

    private func waitForMedia() async throws {
        let deadline = Date.now.addingTimeInterval(1800)
        while try client.mediaSyncStatus().active {
            guard Date.now < deadline else { try? client.abortMediaSync(); throw CancellationError() }
            try await Task.sleep(for: .milliseconds(150))
        }
    }

    // MARK: Server-Kopie

    private func clearServer() throws {
        for name in ["collection.anki2", "collection.anki2-wal", "collection.anki2-shm", "media.db", "media.db-wal", "media.db-shm"] {
            try? FileManager.default.removeItem(at: serverFolder.appending(path: name))
        }
    }

    /// Erkennt, ob der Sync die Server-Kopie verändert hat.
    private struct Stamp: Equatable { var mod: Int64, usn: Int64, schema: Int64, media: Int64 }
    private func stamp() -> Stamp? {
        guard let col = try? SQLiteFile(serverFolder.appending(path: "collection.anki2"), readOnly: true),
              let row = try? col.rows("select mod, usn, scm from col").first, row.count == 3 else { return nil }
        let media = (try? SQLiteFile(serverFolder.appending(path: "media.db"), readOnly: true).rows("select last_usn from meta").first?.first).flatMap { $0 } ?? 0
        return Stamp(mod: row[0] ?? 0, usn: row[1] ?? 0, schema: row[2] ?? 0, media: media)
    }

    /// Ein Stand ist eine Datei: Sammlung und Medienliste des Servers, zusammen gepackt.
    private func pack(as snapshot: Snapshot) async throws {
        var parts: [(String, Data)] = []
        for name in ["collection.anki2", "media.db"] {
            let url = serverFolder.appending(path: name)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            try? SQLiteFile(url, readOnly: false).run("pragma wal_checkpoint(truncate)")
            parts.append((name, try Data(contentsOf: url)))
        }
        let header = try JSONEncoder().encode(parts.map { Part(name: $0.0, size: $0.1.count) })
        var body = Data("KARTO1\n".utf8)
        var length = UInt32(header.count).bigEndian
        body.append(Data(bytes: &length, count: 4)); body.append(header)
        for part in parts { body.append(part.1) }
        let packed = try (body as NSData).compressed(using: .zlib) as Data
        let file = folder.appending(path: ".\(snapshot.name)")
        try packed.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        try await store.upload(file, as: snapshot.name)
    }
    private struct Part: Codable { let name: String; let size: Int }

    private func unpack(_ snapshot: Snapshot) async throws {
        let file = folder.appending(path: ".\(snapshot.name)")
        try await store.download(snapshot.name, to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let body = try (Data(contentsOf: file) as NSData).decompressed(using: .zlib) as Data
        let magic = Data("KARTO1\n".utf8)
        guard body.starts(with: magic), body.count >= magic.count + 4 else { throw CocoaError(.fileReadCorruptFile) }
        var offset = magic.count
        let length = Int(body[offset..<offset + 4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
        offset += 4
        let parts = try JSONDecoder().decode([Part].self, from: body[offset..<offset + length])
        offset += length
        for part in parts where ["collection.anki2", "media.db"].contains(part.name) {
            guard offset + part.size <= body.count else { throw CocoaError(.fileReadCorruptFile) }
            try body[offset..<offset + part.size].write(to: serverFolder.appending(path: part.name))
            offset += part.size
        }
    }

    // MARK: Medien

    private struct MediaEntry { let name: String; let blob: String }
    /// Dateien, die laut Server-Kopie existieren.
    private func mediaEntries() -> [MediaEntry] {
        guard let db = try? SQLiteFile(serverFolder.appending(path: "media.db"), readOnly: true),
              let rows = try? db.text("select fname, hex(csum) from media where size > 0") else { return [] }
        return rows.compactMap { row in
            guard row.count == 2, let name = row[0], let sum = row[1], !sum.isEmpty else { return nil }
            return MediaEntry(name: name, blob: "m-" + sum.lowercased())
        }
    }

    /// Legt Dateien bereit, die dieses Gerät noch nicht hat, damit der Server sie ausliefern kann.
    private func prefetch(_ remote: Remote) async throws -> String? {
        let local = Set((try? FileManager.default.contentsOfDirectory(atPath: mediaFolder.path)) ?? [])
        let missing = mediaEntries().filter { !local.contains($0.name) && !$0.name.contains("/") }
        let ready = missing.filter { remote.items[$0.blob] != nil }
        try await forEach(ready) { entry in try await store.download(entry.blob, to: staged.appending(path: entry.name)) }
        let absent = missing.count - ready.count
        return absent > 0 ? L("\(absent) Dateien sind noch nicht in der Cloud angekommen") : nil
    }

    private func uploadMedia(_ remote: Remote) async throws {
        var seen = Set<String>()
        let todo = mediaEntries().filter { remote.items[$0.blob] == nil && seen.insert($0.blob).inserted }
        try await forEach(todo) { entry in
            let fresh = staged.appending(path: entry.name)
            let source = FileManager.default.fileExists(atPath: fresh.path) ? fresh : mediaFolder.appending(path: entry.name)
            guard FileManager.default.fileExists(atPath: source.path) else { return }
            try await store.upload(source, as: entry.blob)
        }
    }

    /// Bis zu sechs Übertragungen gleichzeitig.
    private func forEach<T: Sendable>(_ items: [T], _ work: @escaping @Sendable (T) async throws -> Void) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            var iterator = items.makeIterator()
            for _ in 0..<6 { if let item = iterator.next() { group.addTask { try await work(item) } } }
            while try await group.next() != nil {
                if let item = iterator.next() { group.addTask { try await work(item) } }
            }
        }
    }

    // MARK: Aufräumen

    /// Alte Stände und nicht mehr benutzte Dateien entfernen. Fehler hier stören den Sync nicht.
    private func tidy(_ remote: Remote, newest: Snapshot?) async {
        guard let newest else { return }
        for old in remote.snapshots where old.gen <= newest.gen - Self.keep { try? await store.delete(old.name) }
        guard media else { return }
        let used = Set(mediaEntries().map(\.blob))
        guard !used.isEmpty else { return }
        let week = Date.now.addingTimeInterval(-7 * 86400)
        for item in remote.items.values where item.name.hasPrefix("m-") && !used.contains(item.name) && item.modified < week {
            try? await store.delete(item.name)
        }
    }
}

// MARK: SQLite

/// Kleiner Zugriff auf Ankis Dateien, wenn der Kern sie gerade nicht offen hat.
final class SQLiteFile {
    private var db: OpaquePointer?

    init(_ url: URL, readOnly: Bool) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { throw CocoaError(.fileNoSuchFile) }
        let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE
        guard sqlite3_open_v2(url.path, &db, flags, nil) == SQLITE_OK else { defer { sqlite3_close(db) }; throw failure() }
        sqlite3_busy_timeout(db, 3000)
        // Anki sortiert Namen mit eigener Regel. Für diese Abfragen genügt Groß- und Kleinschreibung zu ignorieren.
        sqlite3_create_collation_v2(db, "unicase", SQLITE_UTF8, nil, { _, l1, p1, l2, p2 in
            let a = String(decoding: UnsafeRawBufferPointer(start: p1, count: Int(l1)), as: UTF8.self).lowercased()
            let b = String(decoding: UnsafeRawBufferPointer(start: p2, count: Int(l2)), as: UTF8.self).lowercased()
            return a < b ? -1 : a > b ? 1 : 0
        }, nil)
    }
    deinit { sqlite3_close(db) }

    func run(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            let error = failure()
            sqlite3_exec(db, "rollback", nil, nil, nil)
            throw error
        }
    }

    func rows(_ sql: String) throws -> [[Int64?]] {
        try query(sql) { statement, i in sqlite3_column_type(statement, i) == SQLITE_NULL ? nil : sqlite3_column_int64(statement, i) }
    }
    func text(_ sql: String) throws -> [[String?]] {
        try query(sql) { statement, i in sqlite3_column_text(statement, i).map { String(cString: $0) } }
    }

    private func query<T>(_ sql: String, _ value: (OpaquePointer?, Int32) -> T) throws -> [[T]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw failure() }
        defer { sqlite3_finalize(statement) }
        var result: [[T]] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            result.append((0..<sqlite3_column_count(statement)).map { value(statement, $0) })
        }
        return result
    }

    private func failure() -> Error {
        NSError(domain: "SQLite", code: Int(sqlite3_errcode(db)), userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
    }
}
