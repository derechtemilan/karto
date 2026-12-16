import AnkiCore
import XCTest

/// Zwei Geräte gleichen über einen gemeinsamen Ordner ab, der hier für iCloud oder Google Drive steht.
@MainActor
class SyncTests: XCTestCase {
    /// Kern eines Geräts, `nil` heißt: der übliche. Siehe `SyncKernTests`.
    func core(for device: String) -> (any AppCore)? { nil }
    private var cloud: URL!

    override func setUp() async throws {
        cloud = FileManager.default.temporaryDirectory.appending(path: "karto-cloud-\(UUID().uuidString)")
    }

    private func makeDevice(_ name: String) throws -> Library {
        if let own = core(for: name) { Cores.other = { own } }
        defer { Cores.other = KernWahl.usual }
        let library = try Library(root: FileManager.default.temporaryDirectory.appending(path: "karto-sync-\(name)-\(UUID().uuidString)"))
        // Feste Kürzel, damit klar ist, wer bei gleichzeitigem Hochladen gewinnt.
        var state = SyncState(); state.device = name
        try run(library, FolderStore(folder: cloud)).save(state)
        return library
    }

    private func run(_ library: Library, _ store: any CloudStore, media: Bool = true) -> SyncRun {
        SyncRun(core: library.core, store: store, place: library.place, media: media, provider: "ordner")
    }

    /// Wie `Sync.now`, nur ohne Einstellungen und Oberfläche.
    @discardableResult
    private func sync(_ library: Library, store: (any CloudStore)? = nil, choice: SyncChoice? = nil) async throws -> SyncRun.Outcome {
        let run = run(library, store ?? FolderStore(folder: cloud))
        var state = run.loadState()
        let remote = try await run.look()
        if run.verify(remote, &state) {
            try run.remark(state)
        }
        let start = Date.now.timeIntervalSince1970
        var outcome = try await run.merge(remote, &state, choice: choice, start: start)
        if case .needsChoice = outcome, let safe = run.safeChoice(remote, state) { outcome = try await run.merge(remote, &state, choice: safe, start: start) }
        library.reload()
        return outcome
    }

    private func add(_ front: String, to library: Library, deck: String = "Biologie") throws {
        if !library.flatDecks.contains(where: { $0.path == deck }) { library.createDeck(deck) }
        let deckID = try XCTUnwrap(library.flatDecks.first { $0.path == deck }?.id)
        try library.core.addPlainNotes([[front, "Rückseite"]], deck: deckID)
        library.reload()
    }

    private func fronts(_ library: Library) throws -> Set<String> {
        Set(try library.search("deck:*", sort: "noteCrt", reverse: false).compactMap { library.card($0).flatMap { library.note($0.noteID) }?.fields.first })
    }

    private func reviews(_ library: Library) throws -> Int {
        try library.core.graphs("deck:*", days: 365).answers.values.reduce(0) { $0 + $1.total }
    }

    func testCardsProgressAndStatisticsTravel() async throws {
        let mac = try makeDevice("aaaa"), phone = try makeDevice("bbbb")
        try add("Zelle", to: mac); try add("Mitochondrium", to: mac)
        try await sync(mac)
        try await sync(phone)
        XCTAssertEqual(try fronts(phone), ["Zelle", "Mitochondrium"])

        // Auf dem iPhone lernen: Lernstand und Statistik kommen auf dem Mac an.
        let deck = try XCTUnwrap(phone.flatDecks.first { $0.path == "Biologie" })
        let session = ReviewSession(library: phone, deckID: deck.id)
        phone.session = session
        session.revealNow(); session.answer(.good)
        phone.session = nil
        XCTAssertEqual(try reviews(phone), 1)
        try await sync(phone)
        try add("Ribosom", to: mac)
        try await sync(mac)
        XCTAssertEqual(try reviews(mac), 1)
        try await sync(phone)
        XCTAssertEqual(try fronts(phone), ["Zelle", "Mitochondrium", "Ribosom"])

        // Ohne Änderungen entsteht kein neuer Stand.
        let before = try FileManager.default.contentsOfDirectory(atPath: cloud.path).filter { $0.hasPrefix("sammlung-") }.count
        guard case .done(let changed, _) = try await sync(phone) else { return XCTFail() }
        XCTAssertFalse(changed)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: cloud.path).filter { $0.hasPrefix("sammlung-") }.count, before)
    }

    /// Zwei Geräte laden gleichzeitig hoch. Der unterlegene Stand geht beim nächsten Sync trotzdem mit.
    func testSimultaneousUploadLosesNothing() async throws {
        let mac = try makeDevice("aaaa"), phone = try makeDevice("bbbb")
        try add("Start", to: mac)
        // Stand 1 vom Mac, Stand 2 nach dem ersten Laden aufs iPhone (der Server zählt dabei weiter).
        try await sync(mac); try await sync(phone)

        try add("Vom Mac", to: mac); try add("Vom iPhone", to: phone)
        let blind = Blind(inner: FolderStore(folder: cloud))
        blind.hidden = Set(try FileManager.default.contentsOfDirectory(atPath: cloud.path))
        try await sync(mac)
        // Das iPhone sieht den neuen Stand vom Mac noch nicht, wie bei verzögertem iCloud.
        blind.hidden = Set(try FileManager.default.contentsOfDirectory(atPath: cloud.path)).subtracting(blind.hidden)
        try await sync(phone, store: blind)
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: cloud.path)).filter { $0.hasPrefix("sammlung-00000003") }.count, 2)

        try await sync(phone)
        try await sync(mac)
        XCTAssertEqual(try fronts(mac), ["Start", "Vom Mac", "Vom iPhone"])
        XCTAssertEqual(try fronts(phone), ["Start", "Vom Mac", "Vom iPhone"])
    }

    /// Der Mac war länger aus. Alte Stände hat das iPhone schon weggeräumt, neue sind am Mac noch nicht zu sehen: Die Cloud wirkt leer.
    /// Der Mac darf sie dann nicht für neu halten, sonst passen beide Sammlungen nicht mehr zusammen.
    func testCloudThatLooksEmptyStartsNoNewCollection() async throws {
        let mac = try makeDevice("aaaa"), phone = try makeDevice("bbbb")
        try add("Start", to: mac)
        try await sync(mac); try await sync(phone); try await sync(mac)
        for i in 0...SyncRun.keep + 1 { try add("iPhone \(i)", to: phone); try await sync(phone) }
        try add("Vom Mac", to: mac)
        let blind = Blind(inner: FolderStore(folder: cloud))
        blind.hidden = Set(try FileManager.default.contentsOfDirectory(atPath: cloud.path).filter { $0.hasPrefix("sammlung-") })
        guard case .done = try await sync(mac, store: blind) else { return XCTFail("Auswahl nicht erwartet") }
        guard case .done = try await sync(phone) else { return XCTFail("Auswahl nicht erwartet") }
        guard case .done = try await sync(mac) else { return XCTFail("Auswahl nicht erwartet") }
        try await sync(phone)
        for device in [mac, phone] { XCTAssertEqual(try fronts(device), Set(["Start", "Vom Mac"] + (0...SyncRun.keep + 1).map { "iPhone \($0)" })) }
    }

    /// Gibt der neuesten Karte von `phone` die ID der zweiten Karte von `mac`, auf Wunsch auch ihrer Notiz. Beide Sammlungen sind geschlossen.
    private func giveSameIDs(from mac: Library, to phone: Library, onlyCards: Bool) throws {
        let there = try SQLiteFile(mac.root.appending(path: "collection.anki2"), readOnly: true).rows("select id, nid from cards order by id")[1].compactMap { $0 }
        let file = try SQLiteFile(phone.root.appending(path: "collection.anki2"), readOnly: false)
        let here = try XCTUnwrap(try file.rows("select id, nid from cards order by id").last).compactMap { $0 }
        try file.run("update revlog set cid = \(there[0]) where cid = \(here[0]); update cards set id = \(there[0]) where id = \(here[0])")
        if !onlyCards { try file.run("update cards set nid = \(there[1]) where nid = \(here[1]); update notes set id = \(there[1]) where id = \(here[1])") }
    }

    /// Zwei Geräte legen in derselben Millisekunde etwas an, Anki vergibt dann zweimal dieselbe ID. Beides bleibt, samt Lernstand.
    func testSameIDsOnTwoDevicesStaySeparate() async throws {
        for onlyCards in [false, true] {
            cloud = FileManager.default.temporaryDirectory.appending(path: "karto-cloud-\(UUID().uuidString)")
            let mac = try makeDevice("aaaa"), phone = try makeDevice("bbbb")
            try add("Start", to: mac)
            try await sync(mac); try await sync(phone)

            try add("Vom Mac", to: mac); try add("Danach", to: mac)
            try add("Vom iPhone", to: phone, deck: "Chemie")
            let deck = try XCTUnwrap(phone.flatDecks.first { $0.path == "Chemie" })
            let session = ReviewSession(library: phone, deckID: deck.id)
            phone.session = session; session.revealNow(); session.answer(.good); phone.session = nil

            mac.close(); phone.close()
            try giveSameIDs(from: mac, to: phone, onlyCards: onlyCards)
            mac.reopen(); phone.reopen()
            XCTAssertNil(phone.errorMessage)

            try await sync(mac); try await sync(phone); try await sync(mac)
            for device in [mac, phone] {
                XCTAssertEqual(try fronts(device), ["Start", "Vom Mac", "Danach", "Vom iPhone"])
                XCTAssertEqual(try reviews(device), 1)
                let learned = try device.search("-is:new", sort: "noteCrt", reverse: false)
                XCTAssertEqual(learned.compactMap { device.card($0).flatMap { device.note($0.noteID) }?.fields.first }, ["Vom iPhone"])
                XCTAssertEqual(try device.search("deck:Chemie", sort: "noteCrt", reverse: false), learned)
            }
            // Ankis Prüfung findet in beiden Dateien nichts, egal welcher Kern sie geschrieben hat.
            for device in [mac, phone] {
                device.close()
                let anki = try AnkiLearningCore(languages: ["de"]); try anki.open(device.place)
                XCTAssertEqual(try anki.client.checkDatabase().problems, []); try anki.close()
            }
        }
    }

    func testMediaTravelsOnce() async throws {
        let mac = try makeDevice("aaaa"), phone = try makeDevice("bbbb")
        try add("Bild", to: mac)
        let name = try XCTUnwrap(mac.addMedia(Data("bilddaten".utf8), name: "zelle.png"))
        try await sync(mac)
        let blobs = try FileManager.default.contentsOfDirectory(atPath: cloud.path).filter { $0.hasPrefix("m-") }
        XCTAssertEqual(blobs.count, 1)
        try await sync(phone)
        XCTAssertEqual(try Data(contentsOf: phone.mediaFolder.appending(path: name)), Data("bilddaten".utf8))
    }

    /// Viele neue Bilder: Die Karten kommen sofort, die Bilder danach. Ein Abbruch kostet nur die Dateien, die noch fehlten.
    func testCardsDoNotWaitForManyPictures() async throws {
        let mac = try makeDevice("aaaa"), phone = try makeDevice("bbbb")
        try add("Bilder", to: mac)
        for i in 0..<30 { XCTAssertNotNil(mac.addMedia(Data("bild \(i)".utf8), name: "bild\(i).png")) }
        try await sync(mac)
        func pictures() -> Int { ((try? FileManager.default.contentsOfDirectory(atPath: phone.mediaFolder.path)) ?? []).filter { $0.hasPrefix("bild") }.count }
        let store = Patchy(FolderStore(folder: cloud))
        func pass(_ patience: Int?) async throws -> SyncState {
            let run = SyncRun(core: phone.core, store: store, place: phone.place, media: true, provider: "ordner", patience: patience)
            var state = run.loadState()
            let remote = try await run.look(), start = Date.now.timeIntervalSince1970
            _ = run.verify(remote, &state)
            guard case .done(_, nil) = try await run.merge(remote, &state, choice: nil, start: start) else { XCTFail("Auswahl oder Warnung nicht erwartet"); return state }
            phone.reload()
            return run.loadState()
        }
        let first = try await pass(20)
        XCTAssertEqual(first.waiting, 30); XCTAssertEqual(try fronts(phone), ["Bilder"]); XCTAssertEqual(pictures(), 0); XCTAssertEqual(store.media, 0)

        // Nach zwölf Dateien reißt die Verbindung ab. Zwischendurch lernt man und gleicht noch einmal ab.
        let run = SyncRun(core: phone.core, store: store, place: phone.place, media: true, provider: "ordner")
        store.limit = 12
        do { try await run.fetchMedia(try await run.look()); XCTFail("Hätte abbrechen müssen") } catch {}
        store.limit = .max
        XCTAssertEqual(pictures(), 12, "Geladene Bilder sind gleich zu sehen")
        try add("Unterwegs", to: phone)
        let second = try await pass(5)
        XCTAssertEqual(second.waiting, 18); XCTAssertEqual(pictures(), 12)

        let counted = Seen()
        try await run.fetchMedia(try await run.look()) { done, all in counted.note(done, all) }
        XCTAssertEqual(store.media, 30, "Keine Datei wird zweimal geladen"); XCTAssertEqual(counted.last?.1, 18); XCTAssertEqual(counted.last?.0, 18)
        let third = try await pass(20)
        XCTAssertNil(third.waiting); XCTAssertEqual(pictures(), 30); XCTAssertEqual(store.media, 30)
        XCTAssertEqual(try Data(contentsOf: phone.mediaFolder.appending(path: "bild7.png")), Data("bild 7".utf8))

        // Der Mac bekommt die Karte von unterwegs, und seine Bilder bleiben.
        try await sync(mac); try await sync(phone); try await sync(mac)
        XCTAssertEqual(try fronts(mac), ["Bilder", "Unterwegs"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: mac.mediaFolder.path).filter { $0.hasPrefix("bild") }.count, 30); XCTAssertEqual(pictures(), 30)
    }

    /// Zuerst die Bilder der Karten, die heute dran sind, dann die übrigen, dann das Archiv, zuletzt was in keiner Karte vorkommt.
    func testPicturesOfDueCardsComeFirstAndTheArchiveLast() async throws {
        let mac = try makeDevice("aaaa"), phone = try makeDevice("bbbb")
        for name in ["a-frei.png", "b-archiv.png", "c-neu.png", "d & heute.png"] { XCTAssertNotNil(mac.addMedia(Data(name.utf8), name: name)) }
        try add("<img src=\"b-archiv.png\">", to: mac, deck: "Alt")
        try add("<img src='c-neu.png'>", to: mac, deck: "Neues")
        try add("<img src=\"d &amp; heute.png\">", to: mac, deck: "Heute")
        mac.archive(try XCTUnwrap(mac.flatDecks.first { $0.path == "Alt" }))
        let session = ReviewSession(library: mac, deckID: try XCTUnwrap(mac.flatDecks.first { $0.path == "Heute" }).id)
        mac.session = session; session.revealNow(); session.answer(.again); mac.session = nil
        XCTAssertNil(mac.errorMessage)
        try await sync(mac)

        let store = Patchy(FolderStore(folder: cloud))
        let run = SyncRun(core: phone.core, store: store, place: phone.place, media: true, provider: "ordner", patience: 0, lanes: 1)
        var state = run.loadState(), order: [String] = []
        let remote = try await run.look()
        _ = try await run.merge(remote, &state, choice: nil, start: Date.now.timeIntervalSince1970)
        for _ in 0..<4 {
            let before = Set(try FileManager.default.contentsOfDirectory(atPath: phone.mediaFolder.path))
            store.limit = store.media + 1
            do { try await run.fetchMedia(remote) } catch {}
            order += Set(try FileManager.default.contentsOfDirectory(atPath: phone.mediaFolder.path)).subtracting(before).sorted()
        }
        XCTAssertEqual(order, ["d & heute.png", "c-neu.png", "b-archiv.png", "a-frei.png"])
    }

    /// Ein großer Import: 10.000 Karten gehen einmal ganz hoch, danach nur noch die Änderungen.
    func testTenThousandCards() async throws {
        let mac = try makeDevice("aaaa"), phone = try makeDevice("bbbb")
        try add("Erste", to: mac)
        let deckID = try XCTUnwrap(mac.flatDecks.first { $0.path == "Biologie" }?.id)
        let type = try mac.core.noteType(XCTUnwrap(mac.noteTypes.first).id)
        mac.change { core in
            try core.addNotes((0..<9_999).map { i in
                NewNote(typeID: type.id, deckID: deckID, fields: type.fields.indices.map { $0 == 0 ? "Frage \(i) mit etwas mehr Text, wie echte Karten ihn haben" : "Antwort \(i)" })
            })
        }

        var clock = ContinuousClock.now
        try await sync(mac)
        let upload = ContinuousClock.now - clock
        clock = .now
        try await sync(phone)
        let download = ContinuousClock.now - clock
        XCTAssertEqual(try phone.search("deck:*", sort: "noteCrt", reverse: false).count, 10_000)

        try add("Danach", to: phone)
        try await sync(phone)
        clock = .now
        try await sync(mac)
        let small = ContinuousClock.now - clock
        XCTAssertEqual(try mac.search("deck:*", sort: "noteCrt", reverse: false).count, 10_001)
        let packed = try FileManager.default.contentsOfDirectory(at: cloud, includingPropertiesForKeys: [.fileSizeKey]).filter { $0.lastPathComponent.hasPrefix("sammlung-") }
            .compactMap { try $0.resourceValues(forKeys: [.fileSizeKey]).fileSize }.max() ?? 0
        print("ZEHNTAUSEND hoch \(upload), runter \(download), kleine Änderung \(small), Stand \(packed / 1024) KB")
        XCTAssertLessThan(small, .seconds(5))
    }

    /// Legt eine Kopie einer echten Sammlung in einen Ordner, aus dem die iPhone-App im Simulator lädt.
    func testSeedFolderForSimulator() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let target = env["KARTO_E2E_CLOUD"], let demo = env["KARTO_DEMO"] else { throw XCTSkip("Nur auf Wunsch") }
        let root = FileManager.default.temporaryDirectory.appending(path: "karto-e2e-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for name in ["collection.anki2", "collection.media"] { try FileManager.default.copyItem(at: URL(filePath: demo).appending(path: name), to: root.appending(path: name)) }
        let mac = try Library(root: root)
        cloud = URL(filePath: target)
        try await sync(mac)
        print("E2E", try FileManager.default.contentsOfDirectory(atPath: target).count, "Dateien")
    }

    /// Löscht einen unbenutzten Notiztyp, wie es `Sync.rebuild` tut.
    private func removeType(_ library: Library) throws {
        let run = run(library, FolderStore(folder: cloud)), before = try run.local().schema
        XCTAssertNotNil(library.change { try $0.removeNoteType(try XCTUnwrap(library.noteTypes.last { $0.count == 0 }).id) })
        let after = try run.local().schema; XCTAssertNotEqual(after, before)
        var state = run.loadState(); state.rebuilt = after; try run.save(state)
    }

    /// Ein gelöschter Notiztyp kommt ohne Rückfrage auf das andere Gerät, und nichts geht verloren.
    func testRebuildTravelsWithoutAsking() async throws {
        let mac = try makeDevice("aaaa"), phone = try makeDevice("bbbb")
        try add("Alt", to: mac); try await sync(mac); try await sync(phone); try await sync(mac)
        let types = mac.noteTypes.count
        try removeType(mac); try add("Danach", to: mac)
        guard case .done = try await sync(mac) else { return XCTFail("Mac fragt") }
        guard case .done = try await sync(phone) else { return XCTFail("iPhone fragt") }
        XCTAssertEqual(phone.noteTypes.count, types - 1); XCTAssertEqual(try fronts(phone), ["Alt", "Danach"])
        try add("Vom iPhone", to: phone); try await sync(phone); try await sync(mac)
        XCTAssertEqual(try fronts(mac), ["Alt", "Danach", "Vom iPhone"])
    }

    /// Wo beim Ersetzen etwas verloren ginge, entscheidet weiter der Nutzer.
    func testRebuildAsksWhenSomethingWouldBeLost() async throws {
        let mac = try makeDevice("aaaa"), phone = try makeDevice("bbbb")
        try add("Alt", to: mac); try await sync(mac); try await sync(phone); try await sync(mac)
        try removeType(mac)
        try add("Unterwegs", to: phone); try await sync(phone)
        guard case .needsChoice = try await sync(mac) else { return XCTFail("Karte vom iPhone überschrieben") }
        try await sync(mac, choice: .device)
        try add("Noch nicht übertragen", to: phone)
        guard case .needsChoice = try await sync(phone) else { return XCTFail("Karte auf dem iPhone verworfen") }
        XCTAssertTrue(try fronts(phone).contains("Noch nicht übertragen"))
    }

    func testDifferentCollectionsAskFirst() async throws {
        let mac = try makeDevice("aaaa"), phone = try makeDevice("bbbb")
        try add("Mac", to: mac); try add("iPhone", to: phone)
        try await sync(mac)
        guard case .needsChoice = try await sync(phone) else { return XCTFail("Ohne Rückfrage ersetzt") }
        XCTAssertEqual(try fronts(phone), ["iPhone"])
        try await sync(phone, choice: .cloud)
        XCTAssertEqual(try fronts(phone), ["Mac"])
        try add("Neu", to: phone)
        try await sync(phone); try await sync(mac)
        XCTAssertEqual(try fronts(mac), ["Mac", "Neu"])
    }
}

/// Ein Ordner, in dem manche Dateien noch nicht zu sehen sind.
private final class Blind: CloudStore, @unchecked Sendable {
    let inner: FolderStore
    var hidden = Set<String>()
    init(inner: FolderStore) { self.inner = inner }
    func list() async throws -> [CloudItem] { try await inner.list().filter { !hidden.contains($0.name) } }
    func download(_ name: String, to file: URL) async throws { try await inner.download(name, to: file) }
    func upload(_ file: URL, as name: String) async throws { try await inner.upload(file, as: name) }
    func delete(_ name: String) async throws { try await inner.delete(name) }
}

/// Ein Speicher, der nach einer Zahl von Bildern keine mehr liefert.
private final class Patchy: CloudStore, @unchecked Sendable {
    private let inner: FolderStore, lock = NSLock()
    private var loaded = 0
    var limit = Int.max
    var media: Int { lock.withLock { loaded } }
    init(_ inner: FolderStore) { self.inner = inner }
    func list() async throws -> [CloudItem] { try await inner.list() }
    func download(_ name: String, to file: URL) async throws {
        if name.hasPrefix("m-") { try lock.withLock { if loaded >= limit { throw URLError(.networkConnectionLost) }; loaded += 1 } }
        try await inner.download(name, to: file)
    }
    func upload(_ file: URL, as name: String) async throws { try await inner.upload(file, as: name) }
    func delete(_ name: String) async throws { try await inner.delete(name) }
}
private final class Seen: @unchecked Sendable {
    private let lock = NSLock()
    private var top: (Int, Int)?
    var last: (Int, Int)? { lock.withLock { top } }
    func note(_ done: Int, _ all: Int) { lock.withLock { if done >= top?.0 ?? 0 { top = (done, all) } } }
}
