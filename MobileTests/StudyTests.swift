@testable import Karto
#if !KARTO_KERN
import AnkiCore
#endif
import SwiftUI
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

        // Einzelne Stapel gibt nur der Mac weiter. Das Einlesen prüft für den eigenen Kern der Vergleich am Mac.
        #if !KARTO_KERN
        let package = mac.root.appending(path: "a.apkg")
        var export = Anki_ImportExport_ExportAnkiPackageRequest()
        export.outPath = package.path; export.limit.wholeCollection = .init(); export.options.withScheduling = true; export.options.withMedia = true
        XCTAssertNotNil(mac.perform { try $0.exportAnkiPackage(export) }); XCTAssertNil(mac.errorMessage)
        _ = try phone.core.importPackage(package, progress: true, options: false); phone.reload()
        XCTAssertEqual(try deck("Mathematik", phone).total, 4)
        XCTAssertEqual(try phone.search("deck:Mathematik -is:new", sort: "noteFld", reverse: false).count, 1)
        #endif

        let whole = mac.root.appending(path: "b.colpkg")
        try mac.core.exportCollection(to: whole, media: true)
        await phone.importCollection(whole)
        XCTAssertNil(phone.errorMessage)
        XCTAssertEqual(phone.decks.reduce(0) { $0 + $1.total }, 12)
    }

    /// Zwei Geräte über einen Ordner, der für die Cloud steht: Antworten, Archiv und Bilder kommen an.
    func testSyncOverAFolder() async throws {
        let one = try makeLibrary(), two = try Library(root: FileManager.default.temporaryDirectory.appending(path: "karto-test-\(UUID().uuidString)"))
        let cloud = FileManager.default.temporaryDirectory.appending(path: "karto-cloud-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: cloud) }
        func sync(_ library: Library) async throws {
            let run = SyncRun(core: library.core, store: FolderStore(folder: cloud), place: library.place, media: true, provider: "test")
            var state = run.loadState()
            let remote = try await run.look(), start = Date.now.timeIntervalSince1970
            if run.verify(remote, &state) { try run.remark(state) }
            guard case .done(_, nil) = try await run.merge(remote, &state, choice: nil, start: start) else { return XCTFail("Auswahl oder Warnung nicht erwartet") }
            library.reload()
        }
        try Data("bilddaten".utf8).write(to: one.mediaFolder.appending(path: "zelle.png"))
        try await sync(one); try await sync(two)
        XCTAssertEqual(try Data(contentsOf: two.mediaFolder.appending(path: "zelle.png")), Data("bilddaten".utf8))
        two.study(try deck("Mathematik", two).id)
        let session = try XCTUnwrap(two.session); session.revealNow(); session.answer(.easy); session.end()
        two.archive(try deck("Hauptstädte", two))
        try await sync(two); try await sync(one)
        XCTAssertEqual(try one.search("deck:Mathematik -is:new", sort: "noteFld", reverse: false).count, 1)
        XCTAssertEqual(one.archive.map(\.name), ["Hauptstädte"]); XCTAssertNil(one.errorMessage)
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

    /// Tippen auf ein Bild zeigt es groß, Tippen daneben deckt weiter die Antwort auf.
    func testPictureOpensLarge() async throws {
        final class Tap: UITapGestureRecognizer { var point = CGPoint.zero; override func location(in view: UIView?) -> CGPoint { point } }
        let library = try makeLibrary()
        let picture = UIGraphicsImageRenderer(size: .init(width: 300, height: 200)).image { UIColor.systemOrange.setFill(); $0.fill(.init(x: 0, y: 0, width: 300, height: 200)) }
        try XCTUnwrap(picture.pngData()).write(to: library.mediaFolder.appending(path: "bild.png"))
        let controller = CardWebController(media: library.mediaFolder), html = CardRenderer.page(RenderedCard(question: "Was ist das?<br><img src=\"bild.png\">"), answer: false, typed: nil, library: library)
        var taps = 0; controller.onTap = { taps += 1 }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first), window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: CardWebView(controller: controller, html: html).showsPictures(of: controller)); window.makeKeyAndVisible()
        defer { PictureStage.shared.close(); window.isHidden = true }
        try await Task.sleep(for: .seconds(3))
        let found = try await controller.web.evaluateJavaScript("(r=>[r.left+r.width/2,r.top+r.height/2,r.left+5,r.bottom+60])(document.querySelector('#qa img').getBoundingClientRect())") as? [Double], spot = try XCTUnwrap(found)
        let tap = Tap(); tap.point = .init(x: spot[2], y: spot[3]); controller.tapped(tap); try await Task.sleep(for: .seconds(0.5))
        XCTAssertEqual(taps, 1); XCTAssertNil(PictureStage.shared.picture)
        tap.point = .init(x: spot[0], y: spot[1]); controller.tapped(tap); try await Task.sleep(for: .seconds(2.5))
        XCTAssertEqual(taps, 1, "Das Bild gilt nicht als Tippen auf die Karte"); XCTAssertNotNil(PictureStage.shared.picture)
        XCTAssertNotNil(window.rootViewController?.presentedViewController)
        let web = try XCTUnwrap(PictureStage.shared.web), width = try await web.evaluateJavaScript("parseFloat(b.style.width)") as? Double
        XCTAssertEqual(try XCTUnwrap(width), window.bounds.width, accuracy: 1, "So breit wie der Bildschirm"); XCTAssertGreaterThan(web.scrollView.maximumZoomScale, 4)
        let shot = XCTAttachment(image: UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }); shot.lifetime = .keepAlways; add(shot)
        PictureStage.shared.close(); try await Task.sleep(for: .seconds(1)); XCTAssertNil(window.rootViewController?.presentedViewController)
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
