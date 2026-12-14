import AnkiCore
import AppKit
import XCTest

@MainActor
final class LibraryTests: XCTestCase {
    private func makeLibrary() throws -> Library {
        let library = try Library(root: FileManager.default.temporaryDirectory.appending(path: "karto-test-\(UUID().uuidString)"))
        Samples.install(in: library)
        XCTAssertNil(library.errorMessage)
        return library
    }
    private func deck(_ name: String, _ library: Library) throws -> Deck { try XCTUnwrap(library.flatDecks.first { $0.path == name }) }
    private func cards(_ query: String, _ library: Library) throws -> [Int64] { try library.search(query, sort: "noteCrt", reverse: false) }

    func testReviewSession() throws {
        let library = try makeLibrary(), id = try deck("Hauptstädte", library).id
        let session = ReviewSession(library: library, deckID: id)
        library.session = session
        XCTAssertEqual(session.new, 8)
        XCTAssertEqual(session.intervals.count, 4)
        XCTAssertTrue(session.html.contains("Portugal"))
        session.suspend()
        XCTAssertEqual(session.new, 7)
        session.undo()
        XCTAssertEqual(session.new, 8)
        XCTAssertNil(library.errorMessage)
    }

    func testAgentProposalAppliesAndUndoesAsOneStep() throws {
        let library = try makeLibrary()
        let all = library.noteIDs(for: try cards("deck:Hauptstädte", library)).sorted()
        let before = try XCTUnwrap(library.note(all[0]))
        let chat = AgentChat()
        chat.allowed = Set(all)
        let type = try XCTUnwrap(library.noteTypes.first { $0.id == before.notetypeID }).name
        chat.proposal = Changeset(message: "", create: [.init(deck: "Chemie::Gase", notetype: type, fields: ["Edelgas mit 2 Elektronen", "Helium"], tags: ["neu"])],
                                  update: [.init(note_id: String(all[0]), fields: ["Geändert", "Wert"], tags: ["x"])],
                                  move: [.init(note_id: String(all[1]), deck: "Europa")], delete: [String(all[2])])
        chat.apply(library)
        XCTAssertNil(library.errorMessage); XCTAssertNil(chat.proposal)
        XCTAssertEqual(try cards("deck:Chemie::Gase", library).count, 1)
        XCTAssertEqual(library.note(all[0])?.fields, ["Geändert", "Wert"])
        XCTAssertEqual(try cards("deck:Europa", library).count, 1)
        XCTAssertNil(library.note(all[2]))
        library.undo()
        XCTAssertEqual(library.note(all[0])?.fields, before.fields)
        XCTAssertNotNil(library.note(all[2]))
        XCTAssertEqual(try cards("deck:Hauptstädte", library).count, 8)
        XCTAssertFalse(library.flatDecks.contains { $0.path == "Europa" || $0.path.hasPrefix("Chemie") })
    }

    func testAgentCannotTouchNotesOutsideItsContext() throws {
        let library = try makeLibrary()
        let note = library.noteIDs(for: try cards("deck:Mathematik", library))[0]
        let chat = AgentChat()
        chat.proposal = Changeset(message: "", create: [], update: [], move: [], delete: [String(note)])
        chat.apply(library)
        XCTAssertNotNil(library.errorMessage)
        XCTAssertNotNil(library.note(note))
    }

    func testImageOcclusion() throws {
        let library = try makeLibrary(), id = try deck("Mathematik", library).id
        let image = NSImage(size: .init(width: 40, height: 40), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
        let file = library.root.appending(path: "bild.png")
        try NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: file)
        XCTAssertNotNil(library.addOcclusion(image: file, masks: [.init(x: 0.1, y: 0.1, width: 0.2, height: 0.2), .init(x: 0.5, y: 0.5, width: 0.2, height: 0.2)], hideAll: true, header: "Titel", deck: id))
        let made = try cards("deck:Mathematik Titel", library)
        XCTAssertEqual(made.count, 2)
        let card = try CardRenderer.render(card: made[0], library: library)
        XCTAssertTrue(card.question.contains("data-shape=\"rect\""))
        XCTAssertTrue(card.question.contains("<img"))
    }

    func testTypedAnswerAndCloze() throws {
        let library = try makeLibrary()
        let typed = try XCTUnwrap(library.noteTypes.first { $0.name.contains("eintippen") || $0.name.contains("type in") })
        var note = Anki_Notes_Note(); note.notetypeID = typed.id; note.fields = ["Frage", "Antwort"]
        let card = try CardRenderer.render(note: note, ordinal: 0, type: XCTUnwrap(library.noteType(typed.id)), library: library)
        XCTAssertEqual(card.expected, "Antwort")
        XCTAssertTrue(CardRenderer.page(card, answer: false, typed: nil, library: library).contains("id=\"typeans\""))
        XCTAssertTrue(CardRenderer.page(card, answer: true, typed: "Antwrt", library: library).contains("typeMissed"))
    }

    func testCustomStudyCreatesPracticeDeck() throws {
        let library = try makeLibrary(), id = try deck("Mathematik", library).id
        var request = Anki_Scheduler_CustomStudyRequest(); request.deckID = id; request.cram.kind = .all; request.cram.cardLimit = 100
        XCTAssertNotNil(library.perform { try $0.customStudy(request) })
        let filtered = try XCTUnwrap(library.flatDecks.first { $0.filtered })
        let session = ReviewSession(library: library, deckID: filtered.id)
        XCTAssertEqual([filtered.total, session.new, session.learn, session.due], [4, 0, 0, 4])
    }

    func testCollectionExportAndRestore() async throws {
        let library = try makeLibrary()
        let file = library.root.appending(path: "alles.colpkg")
        let done: Bool? = await library.performSlow("", reloading: false) { client in
            var r = Anki_ImportExport_ExportCollectionPackageRequest(); r.outPath = file.path; r.includeMedia = true
            try client.exportCollectionPackage(r); return true
        }
        library.reopen()
        XCTAssertEqual(done, true); XCTAssertEqual(library.flatDecks.reduce(0) { $0 + $1.total }, 12)
        let other = try Library(root: library.root.appending(path: "zweite"))
        await other.importCollection(file)
        XCTAssertNil(other.errorMessage)
        XCTAssertEqual(other.flatDecks.reduce(0) { $0 + $1.total }, 12)
    }

    func testNewCollectionUsesFSRS() throws {
        let library = try makeLibrary()
        var id = Anki_Decks_DeckId(); id.did = 1
        XCTAssertTrue(try library.client.getDeckConfigsForUpdate(id).fsrs)
    }

    func testPlainText() {
        XCTAssertEqual("Name <b>drei</b>, <span class=\"x\">bitte</span>.<br>Danke &amp; tschüss".plain, "Name drei, bitte. Danke & tschüss")
    }

    func testSteps() {
        XCTAssertEqual(Steps.format([1, 10, 60, 1440, 0.5]), "1m 10m 1h 1d 30s")
        XCTAssertEqual(Steps.parse("1m 10 1h 2d"), [1, 10, 60, 2880])
        XCTAssertNil(Steps.parse("abc"))
    }
}
