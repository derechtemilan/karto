import AppKit
import SwiftUI
import XCTest

/// „Mehr lernen“ bringt genau die Karten, die man verlangt hat.
@MainActor
final class MoreStudyTests: XCTestCase {
    private func makeLibrary() throws -> Library {
        let library = try Library(root: FileManager.default.temporaryDirectory.appending(path: "karto-mehr-\(UUID().uuidString)"))
        Account.shared = Account(file: library.root.appending(path: "konto.json")) { _ in throw URLError(.notConnectedToInternet) }
        return library
    }
    private func id(_ path: String, _ library: Library) throws -> Int64 { try XCTUnwrap(library.flatDecks.first { $0.path == path }).id }
    private func add(_ count: Int, to path: String, _ library: Library) throws {
        library.createDeck(path)
        let target = try id(path, library)
        let type = try XCTUnwrap(library.noteTypes.first { ["Einfach", "Basic"].contains($0.name) }).id
        library.change { try $0.addNotes((0..<count).map { NewNote(typeID: type, deckID: target, fields: ["\(path) \($0)", "Antwort"]) }) }
        XCTAssertNil(library.errorMessage)
    }
    private func left(_ deck: Int64, _ library: Library) -> Int { ReviewSession(library: library, deckID: deck).left }

    /// Beim zweiten Mal gibt es den Übungsstapel schon. Ein anderer Auswahlstapel darf nicht dazwischenkommen.
    func testAllCardsIgnoresOtherFilteredDecks() throws {
        let library = try makeLibrary()
        try add(65, to: "Biologie", library); try add(18, to: "Chemie", library)
        library.change { try $0.addSearchDeck(name: "Auswahl", search: "deck:Chemie", limit: 100, weakestFirst: false) }
        let deck = try id("Biologie", library)
        for round in 1...2 {
            let target = try XCTUnwrap(library.prepare(.all, amount: 100, deck: deck))
            XCTAssertEqual(left(target, library), 65, "Runde \(round)")
        }
    }

    /// Nach der Runde steht „Mehr lernen“ auf dem Übungsstapel selbst.
    func testAllCardsAgainFromThePracticeDeck() throws {
        for name in ["Biologie", "Bio::Zelle & Kern_1", "Biologie (neu) \"A\""] { try again(name) }
    }
    private func again(_ name: String) throws {
        let library = try makeLibrary()
        try add(65, to: name, library); try add(5, to: "Kern_1", library)
        let practice = try XCTUnwrap(library.prepare(.all, amount: 18, deck: try id(name, library)))
        XCTAssertEqual(left(practice, library), 18)
        let again = library.prepare(.all, amount: 100, deck: practice)
        XCTAssertNil(library.errorMessage)
        XCTAssertEqual(again.map { left($0, library) }, 65)
    }

    /// Jedes Kapitel hat sein eigenes Tageslimit. Es darf den Wunsch nicht kappen, aber auch nicht mehr daraus machen.
    func testMoreNewCardsReachChapters() throws {
        let library = try makeLibrary()
        for (name, count) in [("Bio::A", 30), ("Bio::B::Tief", 35), ("Biologie", 30)] { try add(count, to: name, library) }
        let deck = try id("Bio", library), other = try id("Biologie", library)
        XCTAssertEqual([left(deck, library), left(other, library)], [20, 20])
        let chapter = try id("Bio::A", library)
        func new() -> [Int?] { [deck, chapter].map { library.deck($0)?.new } }
        XCTAssertEqual(library.prepare(.new, amount: 5, deck: deck), deck); XCTAssertEqual(new(), [25, 25])
        library.undo(); XCTAssertNil(library.errorMessage); XCTAssertEqual(new(), [20, 20], "Ein Schritt macht alles rückgängig")
        XCTAssertEqual(library.prepare(.new, amount: 65, deck: deck), deck)
        XCTAssertEqual([left(deck, library), left(other, library)], [65, 20], "Nur die eigenen Kapitel")
    }
    /// Auch nach angefangenem Lernen zählt die Zahl obendrauf.
    func testMoreNewCardsAfterStudying() throws {
        let library = try makeLibrary()
        for name in ["Bio::A", "Bio::B"] { try add(40, to: name, library) }
        let deck = try id("Bio", library), session = ReviewSession(library: library, deckID: deck)
        for _ in 0..<20 { session.revealNow(); session.answer(.easy) }
        XCTAssertEqual([session.answered, session.new], [20, 0])
        XCTAssertNotNil(library.prepare(.new, amount: 60, deck: deck))
        XCTAssertEqual(ReviewSession(library: library, deckID: deck).new, 60)
    }
    func testChaptersWithoutNewCardsStayOut() throws {
        let library = try makeLibrary()
        for name in ["Bio::A", "Bio::B"] { try add(30, to: name, library) }
        let deck = try id("Bio", library)
        try library.core.setTodayLimits(try id("Bio::B", library), new: 0, review: nil, day: library.core.today().number); library.reload()
        XCTAssertNotNil(library.prepare(.new, amount: 65, deck: deck))
        XCTAssertEqual(left(deck, library), 30, "Nur Kapitel A")
    }

    func testMoreNewCards() throws {
        let library = try makeLibrary()
        try add(65, to: "Bio", library)
        let deck = try id("Bio", library), before = left(deck, library)
        XCTAssertEqual(before, 20)
        let target = try XCTUnwrap(library.prepare(.new, amount: 65, deck: deck))
        XCTAssertEqual(left(target, library), 65)
    }

    /// Eine getippte Zahl gilt auch, wenn man gleich auf „Lernen“ klickt.
    func testTypedAmountCountsWithoutReturn() async throws {
        let library = try makeLibrary()
        try add(65, to: "Biologie", library)
        final class KeyWindow: NSWindow { override var isKeyWindow: Bool { true }; override var canBecomeKey: Bool { true } }
        let window = KeyWindow(contentRect: .init(x: 80, y: 80, width: 300, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        var amount = 18
        window.contentView = NSHostingView(rootView: NumberField(name: "Anzahl", value: Binding(get: { amount }, set: { amount = $0 })))
        window.orderBack(nil); defer { window.close() }
        try await Task.sleep(for: .seconds(0.4))
        func find(_ view: NSView) -> NSTextField? { (view as? NSTextField) ?? view.subviews.lazy.compactMap(find).first }
        let field = try XCTUnwrap(window.contentView.flatMap(find))
        window.makeFirstResponder(field); field.currentEditor()?.selectAll(nil)
        for letter in "65" {
            window.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, characters: String(letter), charactersIgnoringModifiers: String(letter), isARepeat: false, keyCode: 0)!)
            try await Task.sleep(for: .seconds(0.1))
        }
        XCTAssertEqual(field.currentEditor()?.string, "65", "Die Tasten kommen an")
        XCTAssertEqual(amount, 65)
    }
}
