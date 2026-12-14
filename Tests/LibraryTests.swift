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
        let type = try XCTUnwrap(library.noteTypes.first { $0.id == before.notetypeID }).name
        let id = library.agent.propose(Changeset(create: [.init(deck: "Chemie::Gase", notetype: type, fields: ["Edelgas mit 2 Elektronen", "Helium"], tags: ["neu"])],
                                  update: [.init(note_id: String(all[0]), fields: ["Geändert", "Wert"], tags: ["x"])],
                                  move: [.init(note_id: String(all[1]), deck: "Europa")], delete: [String(all[2])]), allowed: Set(all))
        library.agent.apply(id, library: library)
        XCTAssertNil(library.errorMessage); XCTAssertEqual(library.agent.chat.entries.last?.status, .applied)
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
        library.agent.apply(library.agent.propose(Changeset(delete: [String(note)]), allowed: []), library: library)
        XCTAssertNotNil(library.errorMessage)
        XCTAssertNotNil(library.note(note))
    }

    func testAgentChangesSettingsAndRevertsThem() throws {
        let library = try makeLibrary(), deck = try deck("Mathematik", library).id
        let before = library.value(of: .newPerDay, deck: deck)
        let id = library.agent.propose(Changeset(settings: [.init(key: "new_per_day", deck: "Mathematik", value: "7"), .init(key: "fsrs", deck: "", value: "false"),
                                                            .init(key: "desired_retention", deck: "Mathematik", value: "0.85")]), allowed: [])
        library.agent.apply(id, library: library)
        XCTAssertNil(library.errorMessage)
        XCTAssertEqual(library.value(of: .newPerDay, deck: deck), "7")
        XCTAssertEqual(library.value(of: .retention, deck: deck), "0.85")
        XCTAssertEqual(library.value(of: .fsrs), "false")
        library.agent.revert(id, library: library)
        XCTAssertEqual(library.value(of: .newPerDay, deck: deck), before)
        XCTAssertEqual(library.value(of: .fsrs), "true")
    }

    func testBadSettingIsRejected() throws {
        let library = try makeLibrary()
        XCTAssertThrowsError(try library.set(.retention, to: "2"))
        XCTAssertThrowsError(try library.set(.dayStart, to: "25"))
        XCTAssertThrowsError(try library.set(.appearance, to: "lila"))
        XCTAssertNoThrow(try library.set(.dayStart, to: "5"))
        XCTAssertEqual(library.value(of: .dayStart), "5")
    }

    func testRejectedRowsStayOut() throws {
        let library = try makeLibrary()
        let id = library.agent.propose(Changeset(create: [.init(deck: "Mathematik", notetype: library.noteTypes[0].name, fields: ["A", "B"], tags: []),
                                                          .init(deck: "Mathematik", notetype: library.noteTypes[0].name, fields: ["C", "D"], tags: [])]), allowed: [])
        let before = try cards("deck:Mathematik", library).count
        library.agent.toggle("c0", in: id)
        library.agent.apply(id, library: library)
        XCTAssertEqual(try cards("deck:Mathematik", library).count, before + 1)
        XCTAssertEqual(try cards("Vorderseite:A", library).count, 0)
    }

    func testChatsSurviveRestart() throws {
        let library = try makeLibrary()
        let id = library.agent.propose(Changeset(message: "Hallo"), allowed: [])
        library.agent.discard(id)
        XCTAssertEqual(AgentStore(folder: library.root).chats.first?.entries.first?.text, "Hallo")
    }

    func testFocusFollowsTheView() throws {
        let library = try makeLibrary(), id = try deck("Mathematik", library).id
        XCTAssertEqual(library.agentFocus, .all)
        library.go(.deck(id)); XCTAssertEqual(library.agentFocus, .deck(id))
        let card = try cards("deck:Mathematik", library)[0]
        library.selection = [card]; XCTAssertEqual(library.agentFocus, .deck(id))
        library.picked = true; XCTAssertEqual(library.agentFocus, .cards([card]))
        library.go(.settings); XCTAssertEqual(library.agentFocus, .settings)
        library.leaveSettings(); XCTAssertEqual(library.route, .deck(id))
        library.study(id)
        guard case .card(let note) = library.agentFocus else { return XCTFail() }
        XCTAssertEqual(AgentContext(.card(note), library: library).notes, [note])
        XCTAssertFalse(library.sidebarOpen)
        library.go(.stats); XCTAssertNil(library.session)
        XCTAssertTrue(AgentContext(.settings, library: library).text.contains("new_per_day"))
    }

    func testPartialAnswer() {
        XCTAssertNil(PartialAnswer.message(in: "{\"mess"))
        XCTAssertEqual(PartialAnswer.message(in: "{\"message\": \"Hallo \\\"Du\\\"\\nZeile"), "Hallo \"Du\"\nZeile")
        XCTAssertEqual(PartialAnswer.message(in: "{\"message\":\"gr\\u00fcn\",\"create\":["), "grün")
        XCTAssertEqual(PartialAnswer.changes(in: "{\"create\":[{\"notetype\":1},{\"notetype\""), 2)
    }

    func testStreamParser() throws {
        var parser = StreamParser()
        XCTAssertTrue(parser.read(#"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"input_json_delta","partial_json":"{\"message\":\"Hi"}}}"#))
        XCTAssertEqual(PartialAnswer.message(in: parser.partial), "Hi")
        XCTAssertFalse(parser.read(#"{"type":"result","is_error":false,"usage":{"input_tokens":3,"output_tokens":4},"structured_output":{"message":"Hi","create":[],"update":[],"move":[],"delete":[],"settings":[]}}"#))
        let output = try parser.finish(errors: "", provider: .claude)
        XCTAssertEqual(output.changes.message, "Hi"); XCTAssertEqual(output.tokens, 7)
        var failed = StreamParser()
        _ = failed.read(#"{"type":"result","is_error":true,"errors":["Not signed in. To authenticate"]}"#)
        XCTAssertThrowsError(try failed.finish(errors: "", provider: .grok)) { XCTAssertTrue($0.localizedDescription.contains("grok login")) }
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
