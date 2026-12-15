import AnkiCore
import AppKit
import SQLite3

/// Eine Anki-Sammlung auf diesem Mac. Wird nur gelesen, gearbeitet wird immer mit einer Kopie.
struct AnkiProfile: Identifiable, Hashable {
    let name: String
    let folder: URL
    var id: String { folder.path }
    var collection: URL { folder.appending(path: "collection.anki2") }
    var media: URL { folder.appending(path: "collection.media") }

    static var all: [AnkiProfile] {
        let base = ProcessInfo.processInfo.environment["KARTO_ANKI"].map { URL(filePath: $0) } ?? URL.applicationSupportDirectory.appending(path: "Anki2")
        let folders = (try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? []
        return folders.map { AnkiProfile(name: $0.lastPathComponent, folder: $0) }.filter { FileManager.default.fileExists(atPath: $0.collection.path) }.sorted { $0.name < $1.name }
    }
    static let exists = !all.isEmpty

    /// Programme, die die Sammlung gerade offen haben.
    func openBy() async -> [pid_t] {
        await AgentRunner.call(URL(filePath: "/usr/sbin/lsof"), ["-t", collection.path]).text.split(separator: "\n").compactMap { pid_t($0.trimmingCharacters(in: .whitespaces)) }.filter { $0 != getpid() }
    }
}

struct AnkiContents: Sendable, Equatable { var cards = 0, decks = 0, reviews = 0, media = 0 }

struct AnkiOptions: Sendable, Equatable {
    enum Mode: Sendable { case merge, replace }
    var progress = true, statistics = true, settings = true
    var mode = Mode.merge
}

enum AnkiTransfer {
    struct Copy: Sendable {
        let root: URL
        var collection: URL { root.appending(path: "collection.anki2") }
        var media: URL { root.appending(path: "collection.media") }
        func remove() { try? FileManager.default.removeItem(at: root) }
    }

    /// Auf demselben Laufwerk ist die Kopie ein Klon und braucht kaum Platz.
    static func copy(_ profile: AnkiProfile, media: Bool) throws -> Copy {
        let copy = Copy(root: FileManager.default.temporaryDirectory.appending(path: "karto-anki-\(UUID().uuidString)"))
        try FileManager.default.createDirectory(at: copy.root, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: profile.collection, to: copy.collection)
        let log = URL(filePath: profile.collection.path + "-wal")
        if FileManager.default.fileExists(atPath: log.path) { try FileManager.default.copyItem(at: log, to: URL(filePath: copy.collection.path + "-wal")) }
        if media, FileManager.default.fileExists(atPath: profile.media.path) { try FileManager.default.copyItem(at: profile.media, to: copy.media) } else { try FileManager.default.createDirectory(at: copy.media, withIntermediateDirectories: true) }
        return copy
    }

    static func look(into profile: AnkiProfile) async throws -> AnkiContents {
        try await Task.detached {
            let copy = try copy(profile, media: false); defer { copy.remove() }
            var contents = try contents(of: copy)
            contents.media = (try? FileManager.default.contentsOfDirectory(atPath: profile.media.path).count) ?? 0
            return contents
        }.value
    }

    static func contents(of copy: Copy) throws -> AnkiContents {
        var contents = AnkiContents()
        try database(copy.collection) { db in
            contents.cards = count(db, "select count(*) from cards"); contents.reviews = count(db, "select count(*) from revlog"); contents.decks = count(db, "select count(*) from decks")
        }
        return contents
    }

    private static func database(_ url: URL, _ work: (OpaquePointer) throws -> Void) throws {
        var db: OpaquePointer?
        guard sqlite3_open(url.path, &db) == SQLITE_OK, let db else { throw AgentError.failed(L("Die Anki-Sammlung lässt sich nicht öffnen")) }
        defer { sqlite3_close(db) }
        // Anki sortiert Namen mit einer eigenen Regel, ohne die SQLite manche Tabellen nicht liest.
        sqlite3_create_collation(db, "unicase", SQLITE_UTF8, nil) { _, n1, a, n2, b in
            func text(_ p: UnsafeRawPointer?, _ n: Int32) -> String { p.map { String(decoding: UnsafeRawBufferPointer(start: $0, count: Int(n)), as: UTF8.self) } ?? "" }
            return Int32(text(a, n1).caseInsensitiveCompare(text(b, n2)).rawValue)
        }
        try work(db)
    }
    private static func count(_ db: OpaquePointer, _ query: String) -> Int {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int64(statement, 0)) : 0
    }

    struct Prepared: Sendable { let copy: Copy; let package: URL; let preferences: Anki_Config_Preferences; let fsrs: Bool }

    /// Bereitet die Kopie nach den Wünschen vor und packt sie als Anki-Paket.
    static func prepare(_ profile: AnkiProfile, _ options: AnkiOptions) async throws -> Prepared {
        try await Task.detached {
            let copy = try copy(profile, media: true)
            do {
                if !options.statistics { try database(copy.collection) { db in
                    guard sqlite3_exec(db, "delete from revlog", nil, nil, nil) == SQLITE_OK else { throw AgentError.failed(L("Die Statistik ließ sich nicht weglassen")) }
                } }
                let source = try AnkiCoreBackendClient(preferredLangs: Language.anki)
                var open = Anki_Collection_OpenCollectionRequest()
                open.collectionPath = copy.collection.path; open.mediaFolderPath = copy.media.path; open.mediaDbPath = copy.root.appending(path: "media.db2").path
                try source.openCollection(open)
                if !options.progress {
                    var search = Anki_Search_SearchRequest(); search.search = ""; search.order.none = .init()
                    var reset = Anki_Scheduler_ScheduleCardsAsNewRequest()
                    reset.cardIds = try source.searchCards(search).ids; reset.log = false; reset.restorePosition = true; reset.resetCounts = true
                    if !reset.cardIds.isEmpty { _ = try source.scheduleCardsAsNew(reset) }
                }
                let preferences = try source.getPreferences()
                var deck = Anki_Decks_DeckId(); deck.did = 1
                let fsrs = try source.getDeckConfigsForUpdate(deck).fsrs
                let package = copy.root.appending(path: "anki.apkg")
                if !(options.mode == .replace && options.settings) {
                    var export = Anki_ImportExport_ExportAnkiPackageRequest()
                    export.outPath = package.path; export.limit.wholeCollection = .init()
                    export.options.withScheduling = options.progress || options.statistics; export.options.withDeckConfigs = options.settings; export.options.withMedia = true
                    _ = try source.exportAnkiPackage(export)
                }
                try source.closeCollection(.init())
                return Prepared(copy: copy, package: package, preferences: preferences, fsrs: fsrs)
            } catch { copy.remove(); throw error }
        }.value
    }
}

extension Library {
    /// Übernimmt Anki. Vorher wird die eigene Sammlung gesichert, das Original bleibt unberührt.
    func take(_ profile: AnkiProfile, _ options: AnkiOptions) async throws {
        defer { busy = nil }
        busy = L("Anki wird gelesen")
        try backup()
        let prepared = try await AnkiTransfer.prepare(profile, options)
        defer { prepared.copy.remove() }
        session?.end()
        busy = L("Karten werden übernommen")
        let own = root.appending(path: "collection.anki2")
        if options.mode == .replace {
            try client.closeCollection(.init())
            let stamp = Date.now.formatted(.iso8601.year().month().day().dateSeparator(.dash).time(includingFractionalSeconds: false).timeSeparator(.omitted)).replacingOccurrences(of: ":", with: "")
            try FileManager.default.moveItem(at: own, to: backupFolder.appending(path: "vor-anki-\(stamp).anki2"))
            for end in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: own.path + end) }
            if options.settings {
                try FileManager.default.copyItem(at: prepared.copy.collection, to: own)
                let source = prepared.copy.media, target = mediaFolder
                try await Task.detached {
                    for name in try FileManager.default.contentsOfDirectory(atPath: source.path) {
                        let goal = target.appending(path: name)
                        try? FileManager.default.removeItem(at: goal)
                        try FileManager.default.copyItem(at: source.appending(path: name), to: goal)
                    }
                }.value
            }
            reopen()
        }
        if !(options.mode == .replace && options.settings) {
            var request = Anki_ImportExport_ImportAnkiPackageRequest()
            request.packagePath = prepared.package.path
            request.options.withScheduling = options.progress || options.statistics; request.options.withDeckConfigs = options.settings
            _ = try await client.runAsync { [request] in try $0.importAnkiPackage(request) }
            if options.settings {
                var preferences = try client.getPreferences()
                preferences.scheduling.rollover = prepared.preferences.scheduling.rollover; preferences.scheduling.learnAheadSecs = prepared.preferences.scheduling.learnAheadSecs
                _ = try client.setPreferences(preferences)
                try set(.fsrs, to: String(prepared.fsrs))
            }
        }
        reload()
    }
}
