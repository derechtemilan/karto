import XCTest

/// Abgebrochenes Hochladen, Archiv und Termine: Danach darf auf keinem Gerät etwas fehlen.
@MainActor
class SyncSettingsTests: XCTestCase {
    /// Kern eines Geräts, `nil` heißt: der übliche. Siehe `SyncSettingsKernTests`.
    func core(for device: String) -> (any AppCore)? { nil }
    private struct Offline: Error {}
    /// Ein Ordner, bei dem das Hochladen eines Stands abbrechen kann.
    private struct Flaky: CloudStore {
        let folder: FolderStore
        var broken = false
        func list() async throws -> [CloudItem] { try await folder.list() }
        func download(_ name: String, to file: URL) async throws { try await folder.download(name, to: file) }
        func upload(_ file: URL, as name: String) async throws { if broken { throw Offline() }; try await folder.upload(file, as: name) }
        func delete(_ name: String) async throws { try await folder.delete(name) }
    }

    private let base = FileManager.default.temporaryDirectory.appending(path: "karto-sync-\(UUID().uuidString)")
    private func library(_ name: String) throws -> Library {
        if let own = core(for: name) { Cores.other = { own } }
        defer { Cores.other = KernWahl.usual }
        return try Library(root: base.appending(path: name))
    }
    private func cloud(broken: Bool = false) -> Flaky { Flaky(folder: FolderStore(folder: base.appending(path: "wolke")), broken: broken) }
    override func tearDown() { try? FileManager.default.removeItem(at: base) }

    /// Derselbe Ablauf wie in `Sync.now`.
    private func sync(_ library: Library, _ store: Flaky) async throws {
        let run = SyncRun(core: library.core, store: store, place: library.place, media: false, provider: "test")
        var state = run.loadState()
        let remote = try await run.look(), start = Date.now.timeIntervalSince1970
        if run.verify(remote, &state) { try run.remark(state) }
        guard case .done = try await run.merge(remote, &state, choice: nil, start: start) else { return XCTFail("Auswahl nicht erwartet") }
        library.reload()
    }
    /// Lernt die nächste Karte des Stapels.
    private func learn(_ deck: String, _ library: Library) throws {
        library.study(try XCTUnwrap(library.flatDecks.first { $0.path == deck }).id)
        let session = try XCTUnwrap(library.session)
        session.revealNow(); session.answer(.easy); session.end()
        XCTAssertNil(library.errorMessage)
    }
    private func learned(_ library: Library) throws -> Int {
        try library.core.search("rated:1 -is:new", sort: nil, reverse: false).count
    }
    private func ids(_ library: Library) throws -> [Int64] {
        try library.core.search("deck:*", sort: nil, reverse: false).sorted()
    }
    private func pair() async throws -> (Library, Library) {
        let mac = try library("mac"), phone = try library("iphone")
        Samples.install(in: mac)
        try await sync(mac, cloud()); try await sync(phone, cloud())
        XCTAssertEqual(try ids(phone).count, 12)
        return (mac, phone)
    }

    func testChangesSurviveAFailedUpload() async throws {
        let (mac, phone) = try await pair()
        try learn("Mathematik", phone)
        do { try await sync(phone, cloud(broken: true)); XCTFail("Hochladen sollte scheitern") } catch is Offline {}
        try await sync(phone, cloud()); try await sync(mac, cloud())
        XCTAssertEqual(try learned(mac), 1)
    }

    func testChangesSurviveAFailedUploadWhenAnotherDeviceWasFaster() async throws {
        let (mac, phone) = try await pair()
        // Ankis Kern hält die eben angelegte Karte sonst für so neu wie die beantwortete, er unterscheidet nur ganze Sekunden.
        try await Task.sleep(for: .milliseconds(1100))
        try learn("Mathematik", phone)
        do { try await sync(phone, cloud(broken: true)); XCTFail("Hochladen sollte scheitern") } catch is Offline {}
        try learn("Hauptstädte", mac); try await sync(mac, cloud())
        try await sync(phone, cloud()); try await sync(mac, cloud())
        XCTAssertEqual(try learned(mac), 2); XCTAssertEqual(try learned(phone), 2)
    }

    private func deck(_ name: String, _ library: Library) throws -> Deck { try XCTUnwrap((library.flatDecks + library.flatArchive).first { $0.name == name }) }
    private func archived(_ library: Library) -> [String] { library.archive.map(\.name).sorted() }

    /// Archivieren und Wiederherstellen kommen auf dem anderen Gerät an, in beide Richtungen.
    func testArchiveTravels() async throws {
        let (mac, phone) = try await pair()
        phone.archive(try deck("Mathematik", phone))
        try await sync(phone, cloud()); try await sync(mac, cloud())
        XCTAssertEqual(archived(mac), ["Mathematik"]); XCTAssertEqual(mac.archiveRoot?.id, phone.archiveRoot?.id); XCTAssertEqual(mac.totalReady, phone.totalReady)
        XCTAssertFalse(mac.decks.contains { $0.name.hasPrefix("Archiv") })
        mac.unarchive(try deck("Mathematik", mac))
        try await sync(mac, cloud()); try await sync(phone, cloud())
        XCTAssertEqual(archived(phone), []); XCTAssertNil(phone.archiveRoot)
        XCTAssertEqual(phone.flatDecks.map(\.path).sorted(), mac.flatDecks.map(\.path).sorted()); XCTAssertEqual(try ids(phone).count, 12)
    }

    /// Wird nach dem Archivieren anderswo gelernt, gewinnen dessen Einstellungen. Das Archiv muss trotzdem eines bleiben.
    func testArchiveSurvivesNewerSettingsElsewhere() async throws {
        let (mac, phone) = try await pair()
        phone.archive(try deck("Mathematik", phone))
        try await Task.sleep(for: .milliseconds(1100))
        try learn("Hauptstädte", mac)
        try await sync(phone, cloud()); try await sync(mac, cloud()); try await sync(phone, cloud())
        for library in [mac, phone] { XCTAssertEqual(archived(library), ["Mathematik"]); XCTAssertEqual(library.decks.filter { $0.total > 0 }.map(\.name), ["Hauptstädte"]) }
        XCTAssertEqual(try learned(phone), 1)
        // Andersherum: Das zuletzt geänderte Gerät gleicht zuerst ab.
        mac.unarchive(try deck("Mathematik", mac)); try await sync(mac, cloud()); try await sync(phone, cloud())
        mac.archive(try deck("Mathematik", mac))
        try await Task.sleep(for: .milliseconds(1100))
        try learn("Hauptstädte", phone)
        try await sync(phone, cloud()); try await sync(mac, cloud()); try await sync(phone, cloud())
        for library in [mac, phone] { XCTAssertEqual(archived(library), ["Mathematik"]) }
    }

    /// Beide legen offline ihr erstes Archiv an. Danach gibt es genau eines mit beiden Stapeln.
    func testTwoFirstArchivesBecomeOne() async throws {
        let (mac, phone) = try await pair()
        mac.archive(try deck("Hauptstädte", mac))
        try await Task.sleep(for: .milliseconds(1100))
        phone.archive(try deck("Mathematik", phone))
        try await sync(phone, cloud()); try await sync(mac, cloud()); try await sync(phone, cloud()); try await sync(mac, cloud())
        for library in [mac, phone] {
            XCTAssertEqual(archived(library), ["Hauptstädte", "Mathematik"]); XCTAssertEqual(library.totalReady, 0)
            XCTAssertFalse(library.decks.contains { $0.name.hasPrefix("Archiv") }, library.decks.map(\.path).description)
        }
    }

    private func exam(_ name: String, _ days: Int, _ library: Library) throws -> Exam {
        Exam(deck: try deck(name, library).id, date: Calendar.current.date(byAdding: .day, value: days, to: library.studyDay)!)
    }
    private func dates(_ library: Library) -> [String: String] { Dictionary(uniqueKeysWithValues: library.exams.map { (library.deck($0.deck)!.name, $0.day) }) }
    /// Termin setzen, ändern und entfernen kommt in beide Richtungen an, samt Tagesmenge.
    func testExamTravels() async throws {
        let (mac, phone) = try await pair()
        phone.setExam(try exam("Hauptstädte", 5, phone))
        try await sync(phone, cloud()); try await sync(mac, cloud())
        XCTAssertEqual(dates(mac), dates(phone)); XCTAssertEqual(dates(mac).count, 1)
        mac.refreshExams(); XCTAssertEqual(try deck("Hauptstädte", mac).new, try deck("Hauptstädte", phone).new); XCTAssertEqual(try deck("Hauptstädte", phone).new, 4)
        mac.setExam(try exam("Hauptstädte", 9, mac))
        try await sync(mac, cloud()); try await sync(phone, cloud())
        XCTAssertEqual(dates(phone), dates(mac)); XCTAssertEqual(phone.exams.first?.day, try exam("Hauptstädte", 9, mac).day)
        phone.removeExam(try deck("Hauptstädte", phone).id)
        try await sync(phone, cloud()); try await sync(mac, cloud()); try await sync(phone, cloud())
        XCTAssertTrue(mac.exams.isEmpty); XCTAssertTrue(phone.exams.isEmpty)
    }

    /// Beide ändern ohne Netz verschiedene Termine, danach wird auf einem noch gelernt. Nichts geht verloren, Gelöschtes bleibt gelöscht.
    func testExamsFromBothSidesMerge() async throws {
        let (mac, phone) = try await pair()
        phone.setExam(try exam("Hauptstädte", 5, phone))
        try await Task.sleep(for: .milliseconds(1100))
        mac.setExam(try exam("Mathematik", 8, mac)); try learn("Mathematik", mac)
        try await sync(phone, cloud()); try await sync(mac, cloud()); try await sync(phone, cloud())
        for library in [mac, phone] { XCTAssertEqual(Set(dates(library).keys), ["Hauptstädte", "Mathematik"]) }
        phone.removeExam(try deck("Hauptstädte", phone).id)
        try await Task.sleep(for: .milliseconds(1100))
        try learn("Mathematik", mac)
        try await sync(phone, cloud()); try await sync(mac, cloud()); try await sync(phone, cloud())
        for library in [mac, phone] { XCTAssertEqual(Set(dates(library).keys), ["Mathematik"]) }
    }

    /// Der Mac hat noch nichts vom iPhone geholt und ändert danach selbst etwas. Damit sind seine alten Einstellungen die neueren.
    func testPhoneChangesSurviveAMacThatMovedOn() async throws {
        let (mac, phone) = try await pair()
        for days in [5, 6] {
            phone.setExam(try exam("Hauptstädte", days, phone))
            if days == 5 { phone.archive(try deck("Mathematik", phone)) }
            try await sync(phone, cloud())
            try await Task.sleep(for: .milliseconds(1100)); try learn("Hauptstädte", mac)
            try await sync(mac, cloud()); try await sync(phone, cloud()); try await sync(mac, cloud()); try await sync(phone, cloud())
            for library in [mac, phone] { XCTAssertEqual(library.exams.map(\.day), [try exam("Hauptstädte", days, phone).day]); XCTAssertEqual(archived(library), ["Mathematik"]) }
        }
        phone.removeExam(try deck("Hauptstädte", phone).id); try await sync(phone, cloud())
        try await Task.sleep(for: .milliseconds(1100)); try learn("Hauptstädte", mac)
        try await sync(mac, cloud()); try await sync(phone, cloud()); try await sync(mac, cloud()); try await sync(phone, cloud())
        for library in [mac, phone] { XCTAssertTrue(library.exams.isEmpty) }
        mac.setExam(try exam("Hauptstädte", 8, mac)); try await sync(mac, cloud()); try await sync(phone, cloud()); XCTAssertEqual(phone.exams.count, 1)
        mac.removeExam(try deck("Hauptstädte", mac).id); try await sync(mac, cloud()); try await sync(phone, cloud()); XCTAssertTrue(phone.exams.isEmpty)
    }
}
