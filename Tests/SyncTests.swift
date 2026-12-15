import AnkiCore
import XCTest

/// Zwei Geräte gleichen über einen gemeinsamen Ordner ab, der hier für iCloud oder Google Drive steht.
@MainActor
class SyncTests: XCTestCase {
    /// Kern eines Geräts, `nil` heißt: der übliche. Siehe `SyncKernTests`.
    func core(for device: String) -> (any LearningCore)? { nil }
    private var cloud: URL!

    override func setUp() async throws {
        cloud = FileManager.default.temporaryDirectory.appending(path: "karto-cloud-\(UUID().uuidString)")
    }

    private func makeDevice(_ name: String) throws -> Library {
        if let own = core(for: name) { Cores.other = { own } }
        defer { Cores.other = nil }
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
        let outcome = try await run.merge(remote, &state, choice: choice, start: start)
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

    /// Ein großer Import: 10.000 Karten gehen einmal ganz hoch, danach nur noch die Änderungen.
    func testTenThousandCards() async throws {
        let mac = try makeDevice("aaaa"), phone = try makeDevice("bbbb")
        try add("Erste", to: mac)
        let deckID = try XCTUnwrap(mac.flatDecks.first { $0.path == "Biologie" }?.id)
        var id = Anki_Notetypes_NotetypeId(); id.ntid = try XCTUnwrap(mac.noteTypes.first).id
        let template = try mac.client.newNote(id)
        var batch = Anki_Notes_AddNotesRequest()
        batch.requests = (0..<9_999).map { i in
            var request = Anki_Notes_AddNoteRequest(); request.note = template; request.deckID = deckID
            request.note.fields = template.fields.enumerated().map { $0.offset == 0 ? "Frage \(i) mit etwas mehr Text, wie echte Karten ihn haben" : "Antwort \(i)" }
            return request
        }
        _ = try mac.client.addNotes(batch); mac.reload()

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
