import Foundation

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
/// Ablauf: Den neuesten Stand aus der Cloud als Kopie auf dem Gerät ablegen, der Lernkern führt die Sammlung damit zusammen,
/// die geänderte Kopie wird als neuer Stand hochgeladen. Wie zusammengeführt wird, weiß nur der Kern, siehe `SyncLink`.
/// Bilder und Audio liegen einzeln in der Cloud, benannt nach ihrer Prüfsumme.
struct SyncRun: Sendable {
    let core: any LearningCore
    let store: any CloudStore
    let place: CollectionPlace
    let media: Bool
    let provider: String

    static let keep = 10
    var folder: URL { place.root.appending(path: "Sync") }
    var copy: SyncCopy { SyncCopy(root: folder.appending(path: "server-\(provider)")) }
    var stateFile: URL { folder.appending(path: "zustand-\(provider).json") }
    var collection: URL { place.file }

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
        return state.pending == true && (state.cached != remote.head?.name || !FileManager.default.fileExists(atPath: copy.collection.path))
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
        try files.createDirectory(at: copy.folder, withIntermediateDirectories: true)
        let head = remote.head, link = try core.link(with: copy, place: place)
        if state.cached != head?.name || (head != nil && !files.fileExists(atPath: copy.collection.path)) {
            try clearServer()
            if let head { try await unpack(head) }
            state.cached = head?.name
            try save(state)
        }
        if let head, head.name != state.basis { try link.separate(since: isLost(remote, state) ? 0 : state.usn ?? 0) }
        try? files.removeItem(at: copy.staged)
        try files.createDirectory(at: copy.staged, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: copy.staged) }
        let before = stamp()

        var warning: String?
        if media { warning = try await prefetch(remote) }

        // Ab hier gelten Änderungen auf dem Gerät als übertragen. Bricht es vor dem Hochladen ab, holt der nächste Lauf das nach.
        let unfinished = state.pending == true
        state.pending = true
        try save(state)

        let mine = try stampExams(state), theirs = serverSettings()
        try link.start()
        do {
            switch try link.merge(choice: choice) {
            case .needsChoice: link.stop(); state.pending = unfinished; try save(state); return .needsChoice
            case .replaced: break
            case .merged:
                try await link.settle()
                let archive = try keepArchive([mine.archive, theirs.archive].compactMap { $0 }), exams = try keepExams(mine, theirs, state)
                if archive || exams { _ = try link.merge(choice: nil) }
            }
            if media {
                do { try await link.mergeMedia() }
                catch { warning = L("Bilder und Audio: \(error.localizedDescription)") }
            }
        } catch { link.stop(); throw error }
        link.stop()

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
        Self.settings { name in try? core.value(name) }
    }
    private func serverSettings() -> Settings {
        let db = try? SQLiteFile(copy.collection, readOnly: true)
        return Self.settings { name in (try? db?.text("select cast(val as text) from config where key = '\(name)'"))?.first?.first.flatMap { $0 }.map { Data($0.utf8) } }
    }
    private func write(_ name: String, _ value: Data) throws { try core.setValue(name, value, undoable: false) }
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
        let present = try core.tree(at: .now).filter { known.contains($0.id) }, current = localSettings().archive
        // Haben beide Geräte gleichzeitig ihr erstes Archiv angelegt, liegen alle Stapel unter einem davon. Das andere ist leer.
        guard let root = present.first(where: { !$0.children.isEmpty }) ?? present.first else { return false }
        let spare = present.filter { $0.id != root.id && $0.children.isEmpty && $0.total == 0 }
        guard current != root.id || !spare.isEmpty else { return false }
        if current != root.id { try write(Library.archiveKey, Data(String(root.id).utf8)) }
        if !spare.isEmpty {
            try core.removeDecks(spare.map(\.id))
            // Auf der anderen Seite heißt dieses Archiv wegen des doppelten Namens „Archiv+“. Hin und zurück umbenannt, geht der richtige Name noch einmal mit.
            for name in [root.name + " neu", root.name] { try core.renameDeck(root.id, to: name) }
        }
        return true
    }

    // MARK: Server-Kopie

    private func clearServer() throws {
        for name in ["collection.anki2", "collection.anki2-wal", "collection.anki2-shm", "media.db", "media.db-wal", "media.db-shm"] {
            try? FileManager.default.removeItem(at: copy.folder.appending(path: name))
        }
    }

    /// Erkennt, ob der Sync die Server-Kopie verändert hat.
    private struct Stamp: Equatable { var mod: Int64, usn: Int64, schema: Int64, media: Int64 }
    private func stamp() -> Stamp? {
        guard let col = try? SQLiteFile(copy.collection, readOnly: true),
              let row = try? col.rows("select mod, usn, scm from col").first, row.count == 3 else { return nil }
        let media = (try? SQLiteFile(copy.mediaList, readOnly: true).rows("select last_usn from meta").first?.first).flatMap { $0 } ?? 0
        return Stamp(mod: row[0] ?? 0, usn: row[1] ?? 0, schema: row[2] ?? 0, media: media)
    }

    /// Ein Stand ist eine Datei: Sammlung und Medienliste des Servers, zusammen gepackt.
    private func pack(as snapshot: Snapshot) async throws {
        var parts: [(String, Data)] = []
        for name in ["collection.anki2", "media.db"] {
            let url = copy.folder.appending(path: name)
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
            try body[offset..<offset + part.size].write(to: copy.folder.appending(path: part.name))
            offset += part.size
        }
    }

    // MARK: Medien

    private struct MediaEntry { let name: String; let blob: String }
    /// Dateien, die laut Server-Kopie existieren.
    private func mediaEntries() -> [MediaEntry] {
        guard let db = try? SQLiteFile(copy.mediaList, readOnly: true),
              let rows = try? db.text("select fname, hex(csum) from media where size > 0") else { return [] }
        return rows.compactMap { row in
            guard row.count == 2, let name = row[0], let sum = row[1], !sum.isEmpty else { return nil }
            return MediaEntry(name: name, blob: "m-" + sum.lowercased())
        }
    }

    /// Legt Dateien bereit, die dieses Gerät noch nicht hat, damit der Server sie ausliefern kann.
    private func prefetch(_ remote: Remote) async throws -> String? {
        let local = Set((try? FileManager.default.contentsOfDirectory(atPath: place.media.path)) ?? [])
        let missing = mediaEntries().filter { !local.contains($0.name) && !$0.name.contains("/") }
        let ready = missing.filter { remote.items[$0.blob] != nil }
        try await forEach(ready) { entry in try await store.download(entry.blob, to: copy.staged.appending(path: entry.name)) }
        let absent = missing.count - ready.count
        return absent > 0 ? L("\(absent) Dateien sind noch nicht in der Cloud angekommen") : nil
    }

    private func uploadMedia(_ remote: Remote) async throws {
        var seen = Set<String>()
        let todo = mediaEntries().filter { remote.items[$0.blob] == nil && seen.insert($0.blob).inserted }
        try await forEach(todo) { entry in
            let fresh = copy.staged.appending(path: entry.name)
            let source = FileManager.default.fileExists(atPath: fresh.path) ? fresh : place.media.appending(path: entry.name)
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
