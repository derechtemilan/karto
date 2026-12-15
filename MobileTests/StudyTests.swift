@testable import Karto
import AnkiCore
import XCTest

@MainActor
final class StudyTests: XCTestCase {
    private func makeLibrary() throws -> Library {
        let library = try Library(root: FileManager.default.temporaryDirectory.appending(path: "karto-test-\(UUID().uuidString)"))
        Samples.install(in: library)
        XCTAssertNil(library.errorMessage)
        return library
    }
    private func deck(_ name: String, _ library: Library) throws -> Deck { try XCTUnwrap(library.flatDecks.first { $0.path == name }) }

    /// Eine ganze Runde: alle Karten mit „Einfach“, danach ist Schluss. Widerrufen bringt die letzte zurück.
    func testWholeRound() throws {
        let library = try makeLibrary()
        library.study(try deck("Hauptstädte", library).id)
        let session = try XCTUnwrap(library.session)
        XCTAssertEqual(session.left, 8); XCTAssertFalse(session.canUndo)
        for _ in 0..<8 { session.revealNow(); XCTAssertEqual(session.intervals.count, 4); session.answer(.easy) }
        XCTAssertNil(session.queued); XCTAssertEqual(session.answered, 8)
        session.undo()
        XCTAssertNotNil(session.queued); XCTAssertEqual(session.answered, 7)
        session.end()
        XCTAssertNil(library.session); XCTAssertNil(library.errorMessage)
    }

    func testPackageAndCollectionSurviveTheTrip() async throws {
        let mac = try makeLibrary(), phone = try Library(root: FileManager.default.temporaryDirectory.appending(path: "karto-test-\(UUID().uuidString)"))
        mac.study(try deck("Mathematik", mac).id)
        let session = try XCTUnwrap(mac.session)
        session.revealNow(); session.answer(.easy); session.end()

        let package = mac.root.appending(path: "a.apkg")
        var export = Anki_ImportExport_ExportAnkiPackageRequest()
        export.outPath = package.path; export.limit.wholeCollection = .init(); export.options.withScheduling = true; export.options.withMedia = true
        _ = try mac.client.exportAnkiPackage(export)
        var request = Anki_ImportExport_ImportAnkiPackageRequest()
        request.packagePath = package.path; request.options.withScheduling = true
        _ = try phone.client.importAnkiPackage(request); phone.reload()
        XCTAssertEqual(try deck("Mathematik", phone).total, 4)
        XCTAssertEqual(try phone.search("deck:Mathematik -is:new", sort: "noteFld", reverse: false).count, 1)

        let whole = mac.root.appending(path: "b.colpkg")
        var full = Anki_ImportExport_ExportCollectionPackageRequest(); full.outPath = whole.path; full.includeMedia = true
        try mac.client.exportCollectionPackage(full)
        await phone.importCollection(whole)
        XCTAssertNil(phone.errorMessage)
        XCTAssertEqual(phone.decks.reduce(0) { $0 + $1.total }, 12)
    }

    func testLimitsOfOneDeckLeaveTheOthersAlone() throws {
        let library = try makeLibrary(), capitals = try deck("Hauptstädte", library).id, maths = try deck("Mathematik", library).id
        var draft = try library.presetDraft(for: capitals)
        draft.limits.new = 3
        try library.save(draft, for: capitals)
        XCTAssertEqual(library.deck(capitals)?.new, 3); XCTAssertEqual(library.deck(maths)?.new, 4)
        XCTAssertEqual(library.profiles.count, 1)
    }

    /// Das Widget zeigt heute dieselben Zahlen wie die App und rechnet die nächsten Tage voraus.
    func testWidgetMatchesTheApp() async throws {
        let library = try makeLibrary()
        library.study(try deck("Hauptstädte", library).id)
        let session = try XCTUnwrap(library.session)
        for _ in 0..<3 { session.revealNow(); session.answer(.easy) }
        session.end(); library.reload()
        let found = await WidgetFeed.snapshot(library), snapshot = try XCTUnwrap(found)
        XCTAssertEqual(snapshot.days.count, 8)
        XCTAssertEqual(snapshot.days[0].left, library.totalReady); XCTAssertEqual(snapshot.days[0].new, library.decks.reduce(0) { $0 + $1.new })
        XCTAssertEqual(snapshot.days[0].decks?.reduce(0) { $0 + $1.left }, library.totalReady)
        XCTAssertLessThanOrEqual(snapshot.days[0].start, .now); XCTAssertGreaterThan(snapshot.days[1].start, .now)
        XCTAssertEqual(snapshot.answers.first, 3); XCTAssertEqual(snapshot.streak, 1)
        // Morgen hält die Serie noch, übermorgen ist sie gerissen.
        XCTAssertEqual(snapshot.seen(from: 1).streak, 1); XCTAssertEqual(snapshot.seen(from: 2).streak, 0)
        XCTAssertEqual(snapshot.seen(from: 1).days[0], snapshot.days[1])
    }

    /// Archiviertes zählt weder in der App noch im Widget, bleibt aber auffindbar und kommt unverändert zurück.
    func testArchivedDecksCountNowhere() async throws {
        let library = try makeLibrary(), maths = try deck("Mathematik", library), before = library.totalReady
        library.archive(maths)
        XCTAssertNil(library.errorMessage); XCTAssertEqual(library.archive.map(\.name), ["Mathematik"])
        XCTAssertEqual(library.totalReady, before - maths.ready); XCTAssertFalse(library.decks.contains { $0.name.hasPrefix("Archiv") })
        let found = await WidgetFeed.snapshot(library), snapshot = try XCTUnwrap(found)
        XCTAssertTrue(snapshot.days.allSatisfy { $0.decks?.contains { $0.name.hasPrefix("Archiv") } == false }); XCTAssertEqual(snapshot.days[0].left, library.totalReady)
        XCTAssertEqual(library.deck(maths.id)?.total, maths.total)
        library.unarchive(try XCTUnwrap(library.archive.first))
        XCTAssertEqual(library.totalReady, before); XCTAssertTrue(library.archive.isEmpty)
    }

    /// Die Lernzeit ruht, solange etwas über der Karte liegt, und lässt die offene Karte noch fertig machen.
    func testStudyTime() throws {
        let library = try makeLibrary()
        library.study(try deck("Hauptstädte", library).id)
        let session = try XCTUnwrap(library.session)
        session.setLimit(1); session.tick(30); XCTAssertEqual(session.timeLeft, 30)
        library.keysBusy = true; session.tick(30); XCTAssertEqual(session.timeLeft, 30); library.keysBusy = false
        session.tick(31); XCTAssertTrue(session.timeUp); XCTAssertNotNil(session.queued)
        session.revealNow(); session.answer(.easy); XCTAssertTrue(session.resting); XCTAssertNil(session.queued)
        session.setLimit(session.limit); XCTAssertNotNil(session.queued)
        session.end(); XCTAssertNil(library.session)
    }
}

@MainActor
final class RenderTests: XCTestCase {
    /// Formeln brauchen das Skript, alles andere soll schnell sein.
    func testFormulaScriptOnlyWhenNeeded() throws {
        let library = try Library(root: FileManager.default.temporaryDirectory.appending(path: "karto-test-\(UUID().uuidString)"))
        func page(_ text: String) -> String { CardRenderer.page(RenderedCard(question: text), answer: false, typed: nil, library: library) }
        XCTAssertFalse(page("Portugal").contains("mathjax.js"))
        XCTAssertTrue(page("\\(x^2\\)").contains("mathjax.js")); XCTAssertTrue(page("\\[x^2\\]").contains("mathjax.js"))
    }
}
