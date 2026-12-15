import AnkiCore
import XCTest

/// Zwei Geräte gleichen sich über einen gemeinsamen Ordner ab.
@MainActor
final class SyncTests: XCTestCase {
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
    private func library(_ name: String) throws -> Library { try Library(root: base.appending(path: name)) }
    private func cloud(broken: Bool = false) -> Flaky { Flaky(folder: FolderStore(folder: base.appending(path: "wolke")), broken: broken) }
    override func tearDown() { try? FileManager.default.removeItem(at: base) }

    /// Derselbe Ablauf wie in `Sync.now`.
    private func sync(_ library: Library, _ store: Flaky) async throws {
        let run = SyncRun(client: library.client, store: store, home: library.root, mediaFolder: library.mediaFolder, media: false, provider: "test")
        var state = run.loadState()
        let remote = try await run.look(), start = Date.now.timeIntervalSince1970
        if run.verify(remote, &state) {
            library.close(); try SyncRun.remark(run.collection, since: state.confirmedTime); library.reopen()
        }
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
        var request = Anki_Search_SearchRequest(); request.search = "rated:1 -is:new"
        return try library.client.searchCards(request).ids.count
    }
    private func ids(_ library: Library) throws -> [Int64] {
        var request = Anki_Search_SearchRequest(); request.search = "deck:*"
        return try library.client.searchCards(request).ids.sorted()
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
        try learn("Mathematik", phone)
        do { try await sync(phone, cloud(broken: true)); XCTFail("Hochladen sollte scheitern") } catch is Offline {}
        try learn("Hauptstädte", mac); try await sync(mac, cloud())
        try await sync(phone, cloud()); try await sync(mac, cloud())
        XCTAssertEqual(try learned(mac), 2); XCTAssertEqual(try learned(phone), 2)
    }
}
