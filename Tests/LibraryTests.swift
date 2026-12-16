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

    func testStandardNoteTypesAppearOncePerSlot() throws {
        let names = ["Basic", "Basic (type in the answer)", "Basic+", "Bildverdeckung", "Einfach", "Einfach (Antwort eintippen)",
                     "Einfach (und die umgekehrte Richtung)", "Einfach (und wahlweise die umgekehrte Richtung)", "Einfach-66c4d", "Image Occlusion", "Lückentext"]
        let types = names.enumerated().map { NoteTypeInfo(id: Int64($0.offset + 1), name: $0.element, count: 0) }

        let german = Library.grouped(types, language: "de")
        XCTAssertEqual(german.standard.map(\.name), ["Einfach", "Einfach (und die umgekehrte Richtung)", "Einfach (und wahlweise die umgekehrte Richtung)",
                                                     "Einfach (Antwort eintippen)", "Lückentext", "Bildverdeckung"])
        XCTAssertEqual(Set(german.custom.map(\.name)), ["Basic", "Basic (type in the answer)", "Basic+", "Einfach-66c4d", "Image Occlusion"])

        let english = Library.grouped(types, language: "en")
        XCTAssertEqual(english.standard.map(\.name), ["Basic", "Einfach (und die umgekehrte Richtung)", "Einfach (und wahlweise die umgekehrte Richtung)",
                                                      "Basic (type in the answer)", "Lückentext", "Image Occlusion"])
        XCTAssertEqual(english.standard.count + english.custom.count, types.count, "Kein Typ geht verloren")

        let library = try makeLibrary()
        // Kartos Kern legt den Typ für Bildverdeckung erst mit der ersten solchen Karte an.
        XCTAssertGreaterThanOrEqual(library.groupedNoteTypes.standard.count, 5, "Kartos eigene Typen füllen jeden Platz")
        XCTAssertTrue(library.groupedNoteTypes.custom.isEmpty)
    }

    func testActionsForSeveralDecksAreOneUndoStep() throws {
        let library = try makeLibrary()
        for name in ["A", "A::Kapitel", "B", "Ziel"] { library.createDeck(name) }
        func decks(_ names: String...) throws -> [Deck] { try names.map { try deck($0, library) } }
        func paths() -> [String] { library.flatDecks.map(\.path) }
        let before = paths()

        library.moveDecks(try decks("A", "A::Kapitel", "B"), under: try deck("Ziel", library).id)
        XCTAssertTrue(paths().contains("Ziel::A::Kapitel"), "Kapitel bleiben bei ihrem Stapel"); XCTAssertTrue(paths().contains("Ziel::B"))
        library.undo(); XCTAssertEqual(paths(), before)
        library.moveDecks(try decks("A", "Ziel"), under: try deck("A::Kapitel", library).id)
        XCTAssertEqual(paths(), before, "Nicht in sich selbst"); XCTAssertNil(library.errorMessage)

        library.archiveDecks(try decks("Hauptstädte", "Mathematik"))
        XCTAssertNil(library.errorMessage); XCTAssertEqual(Set(library.archive.map(\.name)), ["Hauptstädte", "Mathematik"])
        library.undo(); XCTAssertEqual(paths(), before); XCTAssertTrue(library.archive.isEmpty)
        library.archiveDecks(try decks("Hauptstädte", "Mathematik")); library.unarchiveDecks(library.archive)
        XCTAssertNil(library.errorMessage); XCTAssertEqual(paths(), before)

        library.deleteDecks(try decks("A", "A::Kapitel", "Hauptstädte"))
        XCTAssertEqual(paths(), ["B", "Mathematik", "Ziel"])
        library.undo(); XCTAssertEqual(paths(), before); XCTAssertEqual(try cards("deck:Hauptstädte", library).count, 8)
        XCTAssertTrue(library.marked.isEmpty); XCTAssertNil(library.errorMessage)
    }

    func testPresetForManyDecks() throws {
        let library = try makeLibrary()
        for i in 0..<40 { library.createDeck("S\(i)") }
        let first = try deck("S0", library).id
        var draft = try library.presetDraft(for: first)
        draft.preset.id = 0; draft.preset.name = "Intensiv"
        try library.save(draft, for: first)
        let preset = try XCTUnwrap(library.preset(for: first)).config
        XCTAssertEqual(preset.name, "Intensiv")
        let all = library.flatDecks.filter { $0.name.hasPrefix("S") }
        library.setPreset(preset.id, name: preset.name, for: all)
        XCTAssertNil(library.errorMessage)
        XCTAssertTrue(all.allSatisfy { library.preset(for: $0.id)?.config.id == preset.id })
        library.undo()
        XCTAssertEqual(library.flatDecks.filter { library.preset(for: $0.id)?.config.id == preset.id }.map(\.name), ["S0"])
    }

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
        let type = try XCTUnwrap(library.noteTypes.first { $0.id == before.typeID }).name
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
        library.back(); XCTAssertEqual(library.route, .deck(id))
        library.study(id)
        guard case .card(let note) = library.agentFocus else { return XCTFail() }
        XCTAssertEqual(AgentContext(.card(note), library: library).notes, [note])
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
        XCTAssertThrowsError(try failed.finish(errors: "", provider: .grok)) { XCTAssertTrue($0.localizedDescription.contains("nicht angemeldet")) }
    }

    /// Jede Option lässt sich lesen, ändern und wieder lesen.
    func testEveryDeckOption() throws {
        let library = try makeLibrary(), math = try deck("Mathematik", library).id
        for setting in Setting.all where setting.scope != .app {
            let old = library.value(of: setting, deck: math)
            XCTAssertEqual(setting.normalize(old), old, "\(setting.key): \(old)")
            let new: String = switch setting.kind {
            case .toggle: old == "true" ? "false" : "true"
            case .number(let range, _): String(min(range.upperBound, (Int(old) ?? range.lowerBound) + 1))
            case .decimal(let range, _, let digits): Setting.decimal((range.lowerBound + range.upperBound) / 2, digits)
            case .percent: "0.85"
            case .steps: "2m 15m"
            case .choice(let options): options.first { $0.value != old }!.value
            case .week: "1.0 1.0 1.0 1.0 1.0 0.5 0.0"
            }
            try library.set(setting, to: new, deck: math)
            XCTAssertEqual(library.value(of: setting, deck: math), new, setting.key)
        }
        XCTAssertEqual(Set(Setting.all.map(\.key)).count, Setting.all.count)
    }

    func testLimitOnlyForThisDeck() throws {
        let library = try makeLibrary(), math = try deck("Mathematik", library).id
        try library.set(Setting(rawValue: "new_this_deck")!, to: "1", deck: math)
        XCTAssertEqual(library.deck(math)?.new, 1)
        XCTAssertGreaterThan(try deck("Hauptstädte", library).new, 1)
        try library.set(Setting(rawValue: "new_this_deck")!, to: "", deck: math)
        XCTAssertGreaterThan(library.deck(math)?.new ?? 0, 1)
    }

    /// Änderungen an der offenen Karte gelten sofort, bleiben aufgedeckt und lassen sich zurücknehmen.
    func testOpenCardChangesAtOnce() throws {
        let library = try makeLibrary()
        library.study(try deck("Hauptstädte", library).id)
        let session = try XCTUnwrap(library.session), note = try XCTUnwrap(session.queued?.card.noteID), old = try XCTUnwrap(library.note(note)), card = session.queued?.card.id
        let id = library.agent.propose(Changeset(update: [.init(note_id: String(note), fields: [old.fields[0], "Neu und besser"], tags: [])]), allowed: [note])
        library.agent.applyOpenCard(library.agent.chat.entries.last!, focus: .card(note), library: library)
        XCTAssertEqual(library.note(note)?.fields[1], "Neu und besser")
        session.refresh()
        XCTAssertTrue(session.showsAnswer); XCTAssertTrue(session.html.contains("Neu und besser")); XCTAssertEqual(session.queued?.card.id, card)
        library.agent.restore(id, library: library)
        XCTAssertEqual(library.note(note)?.fields, old.fields)
        // Mehrere Karten warten weiter auf die Freigabe.
        library.agent.propose(Changeset(update: [.init(note_id: String(note), fields: ["a", "b"], tags: [])], delete: [String(note)]), allowed: [note])
        library.agent.applyOpenCard(library.agent.chat.entries.last!, focus: .card(note), library: library)
        XCTAssertEqual(library.agent.chat.entries.last?.status, .open)
    }

    /// Der Agent schreibt in die offene neue Karte, ohne sie anzulegen.
    func testAgentFillsTheOpenDraft() throws {
        let library = try makeLibrary(), store = library.agent
        let type = try XCTUnwrap(library.groupedNoteTypes.standard.first).id, notes = library.noteTypes.reduce(0) { $0 + $1.count }
        XCTAssertNil(library.openDraft, "Nur auf der Seite „Neue Karte“")
        library.compose(in: try deck("Mathematik", library).id); library.draft.type = type; library.draft.fields = ["Frage", ""]
        let sent = try XCTUnwrap(library.openDraft)
        XCTAssertTrue(AgentContext(library.agentFocus, library: library, draft: sent).text.contains("<neue_karte>"))

        func answer(_ changes: Changeset) -> UUID { let id = store.propose(changes, allowed: []); store.fillDraft(id, sent: sent, library: library); return id }
        func entry(_ id: UUID) throws -> AgentEntry { try XCTUnwrap(store.chat.entries.first { $0.id == id }) }
        let first = answer(Changeset(update: [.init(note_id: "neu", fields: ["Frage", "\\(a^2\\)"], tags: ["mathe"])]))
        XCTAssertEqual(library.draft.fields, ["Frage", "\\(a^2\\)"]); XCTAssertEqual(library.draft.tags, ["mathe"]); XCTAssertEqual(library.draftRevision, 1)
        XCTAssertNil(try entry(first).changes, "Nichts mehr freizugeben")
        XCTAssertEqual(library.noteTypes.reduce(0) { $0 + $1.count }, notes, "Keine Karte angelegt")
        store.unfill(first, library: library)
        XCTAssertEqual(library.draft.fields, ["Frage", ""]); XCTAssertEqual(library.draft.tags, [])

        // Inzwischen selbst Geschriebenes bleibt, weitere Karten warten auf die Freigabe.
        library.draft.fields = ["Meine Frage", ""]
        let second = answer(Changeset(create: [.init(deck: "Mathematik", notetype: "x", fields: ["a"], tags: [])], update: [.init(note_id: "neu", fields: ["Andere", "Antwort"], tags: [])]))
        XCTAssertEqual(library.draft.fields, ["Meine Frage", "Antwort"])
        XCTAssertEqual(try entry(second).changes?.count, 1); XCTAssertEqual(try entry(second).status, .open)

        // Ist die Karte schon hinzugefügt, wird daraus ein gewöhnlicher Vorschlag.
        library.draft.fields = ["", ""]; library.draft.type = try XCTUnwrap(library.groupedNoteTypes.standard.last).id
        let third = answer(Changeset(update: [.init(note_id: "neu", fields: ["F", "A"], tags: [])]))
        XCTAssertEqual(try entry(third).changes?.create.map(\.fields), [["F", "A"]]); XCTAssertNil(try entry(third).filled)
        XCTAssertNil(library.errorMessage)
    }

    func testOtherProvidersAreUnderstood() throws {
        var gemini = StreamParser()
        XCTAssertTrue(gemini.read(#"{"event":"step_update","step_update":{"step_type":"agent_response","text_delta":"{\"message\":\"Ho"}}"#))
        XCTAssertFalse(gemini.read(#"{"event":"result","result":{"status":"SUCCESS","response":"","structured_output":{"message":"Hallo","create":[],"update":[],"move":[],"delete":[],"settings":[]},"usage":{"input_tokens":5,"output_tokens":4,"total_tokens":9}}}"#))
        let answer = try gemini.finish(errors: "", provider: .gemini)
        XCTAssertEqual(answer.changes.message, "Hallo"); XCTAssertEqual(answer.tokens, 9)
        var empty = StreamParser()
        _ = empty.read(#"{"event":"result","result":{"status":"ERROR","error":"Your AI credits balance is too low to continue."}}"#)
        XCTAssertThrowsError(try empty.finish(errors: "", provider: .gemini)) { XCTAssertTrue($0.localizedDescription.contains("Limit")) }
        var codex = StreamParser()
        _ = codex.read(#"{"type":"item.completed","item":{"type":"agent_message","text":"{\"message\":\"Ja\",\"create\":[],\"update\":[],\"move\":[],\"delete\":[],\"settings\":[]}"}}"#)
        _ = codex.read(#"{"type":"turn.completed","usage":{"input_tokens":3,"output_tokens":2}}"#)
        XCTAssertEqual(try codex.finish(errors: "", provider: .codex).changes.message, "Ja")
        let groks = AgentRunner.grokModels("Default model: grok-4.7\n\nAvailable models:\n  * grok-4.7 (default)\n  - grok-4.7-build-fast\n  - grok-4.6")
        XCTAssertEqual(groks.map(\.name), ["Grok 4.7", "Grok 4.7 Build Fast", "Grok 4.6"]); XCTAssertEqual(Set(groks.map(\.id)).count, 3)
        let models = AgentRunner.antigravityModels("gemini-4-neon-high\tGemini 4 Neon (High)\ngemini-4-neon-low\tGemini 4 Neon (Low)\ngemini-pro-orchestrator\tOrchestrator (Carbon)")
        XCTAssertEqual(models.map(\.name), ["Gemini 4 Neon"]); XCTAssertEqual(models.first?.efforts, [.low, .high])
    }

    /// Das Ende eines Programms wird nie verpasst, auch nicht bei vielen kurzen hintereinander.
    func testManyShortCallsNeverHang() async throws {
        let echo = URL(filePath: "/bin/echo")
        let texts = await withTaskGroup(of: String.self) { group in
            for i in 0..<60 { group.addTask { await AgentRunner.call(echo, ["\(i)"]).text } }
            return await group.reduce(into: [String]()) { $0.append($1) }
        }
        XCTAssertEqual(texts.count, 60); XCTAssertFalse(texts.contains(""))
    }

    func testUsage() throws {
        var claude = StreamParser()
        _ = claude.read(#"{"type":"rate_limit_event","rate_limit_info":{"unifiedWindows":{"five_hour":{"utilization":0.2,"resetsAt":1797273600},"seven_day":{"utilization":0.42,"resetsAt":1797458400}}}}"#)
        XCTAssertEqual(claude.usage?.windows.map(\.name), ["5 Stunden", "Woche"]); XCTAssertEqual(claude.usage?.windows.last?.used, 0.42)
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-14T20:00:00Z"))
        let asked = try XCTUnwrap(AgentRunner.claudeUsage("You are using your subscription\n\nCurrent session: 14% used · 1h 19m of 5h · resets Dec 15 at 12:50am (Europe/Berlin)\nCurrent week (all models): 46% used · day 5 of 7 · resets Jan 2 at 11pm (Europe/Berlin)\nCurrent week (Fable): 19% used\n\nLast 24h · 521 requests\n  94%  Start fresh", now: now))
        XCTAssertEqual(asked.windows.map(\.used), [0.14, 0.46, 0.19])
        XCTAssertEqual(asked.windows[0].resets, ISO8601DateFormatter().date(from: "2026-12-14T23:50:00Z")); XCTAssertEqual(asked.windows[1].resets, ISO8601DateFormatter().date(from: "2027-01-02T22:00:00Z"))
        XCTAssertEqual(asked.windows(for: .init(id: "", name: "Haiku 5.5")).count, 2); XCTAssertEqual(asked.windows(for: .init(id: "", name: "Fable 5.2")).count, 3)
        XCTAssertNil(AgentRunner.claudeUsage("Unknown command: /usage"))
        let data = Data(#"{"command":{"data":{"groups":[{"name":"Gemini Models","buckets":[{"window":"5h","remaining_fraction":0.25,"reset_time":"2026-12-14T19:15:38Z"}]},{"name":"Claude and GPT models","buckets":[{"window":"weekly","remaining_fraction":0.5}]}]}}}"#.utf8)
        let usage = try XCTUnwrap(AgentRunner.antigravityUsage(data))
        XCTAssertEqual(usage.windows(for: .init(id: "", name: "Gemini 4 Neon")).map(\.used), [0.75])
        XCTAssertEqual(usage.windows(for: .init(id: "", name: "Claude Opus 5.5")).map(\.used), [0.5])
        XCTAssertEqual(AgentStore.versionName("claude-haiku-5-5"), "Haiku 5.5")
    }

    // MARK: Anki übernehmen

    /// Legt eine kleine Anki-Sammlung mit Lernstand an.
    private func makeAnki() throws -> AnkiProfile {
        let source = try makeLibrary()
        source.renameDeck(try deck("Mathematik", source).id, to: "Aus Anki")
        try source.set(.newPerDay, to: "33", deck: try deck("Aus Anki", source).id)
        try source.set(.dayStart, to: "6")
        source.study(try deck("Aus Anki", source).id)
        let session = try XCTUnwrap(source.session)
        for _ in 0..<2 { answer(session) }
        source.session?.end(); source.close()
        return AnkiProfile(name: "Test", folder: source.root)
    }
    private func answer(_ session: ReviewSession) { session.revealNow(); session.answer(.easy) }
    private func reviews(_ library: Library) throws -> Int { let c = try AnkiTransfer.copy(.init(name: "", folder: library.root), media: false); defer { c.remove() }; return try AnkiTransfer.contents(of: c).reviews }

    func testTakeAnkiMerged() async throws {
        let anki = try makeAnki(), before = try Data(contentsOf: anki.collection)
        let found = try await AnkiTransfer.look(into: anki); XCTAssertEqual(found.reviews, 2); XCTAssertGreaterThan(found.decks, 1)
        let library = try makeLibrary(); let own = library.flatDecks.count
        try await library.take(anki, .init())
        XCTAssertNotNil(library.flatDecks.first { $0.path == "Aus Anki" }); XCTAssertNotNil(library.flatDecks.first { $0.path == "Mathematik" }); XCTAssertGreaterThan(library.flatDecks.count, own)
        XCTAssertEqual(try reviews(library), 2)
        XCTAssertEqual(library.value(of: .dayStart), "6")
        XCTAssertEqual(try cards("deck:\"Aus Anki\" is:review", library).count, 2)
        XCTAssertEqual(try Data(contentsOf: anki.collection), before, "Das Original bleibt unberührt")
    }

    func testTakeAnkiReplaced() async throws {
        let anki = try makeAnki(), library = try makeLibrary()
        try await library.take(anki, .init(mode: .replace))
        XCTAssertNil(library.flatDecks.first { $0.path == "Mathematik" })
        XCTAssertEqual(library.value(of: .newPerDay, deck: try deck("Aus Anki", library).id), "33"); XCTAssertEqual(try reviews(library), 2)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: library.backupFolder.path).contains { $0.hasPrefix("vor-anki-") })
    }

    func testTakeAnkiOnlyCards() async throws {
        let anki = try makeAnki(), library = try makeLibrary()
        try await library.take(anki, .init(progress: false, statistics: false, settings: false, mode: .replace))
        XCTAssertEqual(try reviews(library), 0)
        XCTAssertEqual(try cards("deck:\"Aus Anki\" -is:new", library).count, 0); XCTAssertGreaterThan(try cards("deck:\"Aus Anki\"", library).count, 1)
        XCTAssertNotEqual(library.value(of: .newPerDay, deck: try deck("Aus Anki", library).id), "33")
    }

    func testTakeAnkiProgressWithoutStatistics() async throws {
        let anki = try makeAnki(), library = try makeLibrary()
        try await library.take(anki, .init(statistics: false, mode: .replace))
        XCTAssertEqual(try reviews(library), 0); XCTAssertEqual(try cards("deck:\"Aus Anki\" is:review", library).count, 2)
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
        let note = Note(typeID: typed.id, fields: ["Frage", "Antwort"])
        let card = try CardRenderer.render(note: note, ordinal: 0, type: XCTUnwrap(library.noteType(typed.id)), library: library)
        XCTAssertEqual(card.expected, "Antwort")
        XCTAssertTrue(CardRenderer.page(card, answer: false, typed: nil, library: library).contains("id=\"typeans\""))
        XCTAssertTrue(CardRenderer.page(card, answer: true, typed: "Antwrt", library: library).contains("typeMissed"))
    }

    func testCustomStudyCreatesPracticeDeck() throws {
        let library = try makeLibrary(), id = try deck("Mathematik", library).id
        XCTAssertNotNil(library.change { try $0.startExtra(.all, amount: 100, deck: id) })
        let filtered = try XCTUnwrap(library.flatDecks.first { $0.filtered })
        let session = ReviewSession(library: library, deckID: filtered.id)
        XCTAssertEqual([filtered.total, session.new, session.learn, session.due], [4, 0, 0, 4])
    }

    func testCollectionExportAndRestore() async throws {
        let library = try makeLibrary()
        let file = library.root.appending(path: "alles.colpkg")
        let done: Bool? = await library.changeSlow("", reloading: false) { try $0.exportAll(to: file, media: true, job: CoreJob()); return true }
        library.reopen()
        XCTAssertEqual(done, true); XCTAssertEqual(library.flatDecks.reduce(0) { $0 + $1.total }, 12)
        let other = try Library(root: library.root.appending(path: "zweite"))
        await other.importCollection(file)
        XCTAssertNil(other.errorMessage)
        XCTAssertEqual(other.flatDecks.reduce(0) { $0 + $1.total }, 12)
    }

    func testNewCollectionUsesFSRS() throws {
        let library = try makeLibrary()
        XCTAssertTrue(try library.core.presets(for: 1).fsrs)
    }

    func testPlainText() {
        XCTAssertEqual("Name <b>drei</b>, <span class=\"x\">bitte</span>.<br>Danke &amp; tschüss".plain, "Name drei, bitte. Danke & tschüss")
        XCTAssertEqual("<div>Eins</div><div>Zwei &ndash; &quot;ok&quot;</div>".plain, "Eins Zwei – \"ok\"")
    }

    func testReadableMathAndCardSummary() {
        XCTAssertEqual(#"Partial \(\eta^2\) in a two-way ANOVA?"#.readableMath, "Partial η² in a two-way ANOVA?")
        XCTAssertEqual(#"\(0.3 \le \eta^2 \le 0.5\): moderate \(\ge 0.5\): strong"#.readableMath, "0.3 ≤ η² ≤ 0.5: moderate ≥ 0.5: strong")
        XCTAssertEqual(#"\(\text{Partial } \eta_g^2 = \frac{SS_{bg}}{SS_{bg} + SS_w}\)"#.readableMath, "Partial η_g² = SS_bg/(SS_bg + SS_w)")
        XCTAssertEqual(CardText.summary("<div>{{c1::Varianz::Begriff}} mit \\(\\alpha = 0.05\\)</div>"), "Varianz mit α = 0.05")
    }

    func testCompactPreviewPageDoesNotAutoScrollOrStealFocus() throws {
        let library = try makeLibrary()
        let rendered = RenderedCard(question: "Frage", answer: "Frage<hr id=answer>Antwort", css: "")
        let compact = CardRenderer.page(rendered, answer: true, typed: nil, library: library, compact: true)
        XCTAssertFalse(compact.contains("scrollIntoView"))
        XCTAssertFalse(compact.contains("typeans')?.focus"))
        XCTAssertTrue(compact.contains("kartoMeasure"))
        XCTAssertTrue(compact.contains("display:flow-root!important"))
    }

    func testCompactWebControllerMeasuresZoomedHeightWithoutScrolling() throws {
        let library = try makeLibrary()
        let controller = CardWebController(media: library.mediaFolder, scrolls: false, zoom: 0.84)
        controller.web.frame = NSRect(x: 0, y: 0, width: 320, height: 72)
        var measured: CGFloat = 0, ready = false
        controller.onHeight = { measured = $0 }
        controller.onReady = { ready = true }
        let rendered = RenderedCard(
            question: "<div style='height:120px'>Oben</div>",
            answer: "<div style='height:120px'>Oben</div><hr id=answer><div style='height:240px'>Unten</div>",
            css: "body.card{background:#f5f7fa}"
        )
        controller.show(CardRenderer.page(rendered, answer: true, typed: nil, library: library, compact: true))
        let deadline = Date().addingTimeInterval(5)
        while (!ready || measured == 0) && Date() < deadline {
            RunLoop.main.run(until: .now + 0.05)
        }
        XCTAssertTrue(ready)
        // 120 + ~57 (hr + margin) + 240 + 36 (padding) ≈ 453 CSS px * 0.84 ≈ 380pt
        XCTAssertGreaterThan(measured, 340)
        XCTAssertLessThan(measured, 430)
        var scrollY: Double = -1
        controller.web.evaluateJavaScript("window.scrollY") { value, _ in scrollY = (value as? NSNumber)?.doubleValue ?? -1 }
        let scrollDeadline = Date().addingTimeInterval(2)
        while scrollY < 0 && Date() < scrollDeadline { RunLoop.main.run(until: .now + 0.05) }
        XCTAssertEqual(scrollY, 0, "Kompakte Vorschau darf nicht nach unten scrollen und den Kopf abschneiden")
    }

    func testSteps() {
        XCTAssertEqual(Steps.format([1, 10, 60, 1440, 0.5]), "1m 10m 1h 1d 30s")
        XCTAssertEqual(Steps.parse("1m 10 1h 2d"), [1, 10, 60, 2880])
        XCTAssertNil(Steps.parse("abc"))
    }
}

extension LibraryTests {
    /// Archivieren blendet aus, ändert aber keine Karte. Wiederherstellen und Rückgängig führen genau zurück.
    func testArchive() throws {
        let library = try makeLibrary()
        for name in ["Uni::Mathe", "Uni::Mathe::Analysis", "Uni::Recht"] { library.createDeck(name) }
        func id(_ path: String) -> Int64? { library.flatDecks.first { $0.path == path }?.id }
        func deck(_ path: String) throws -> Deck { try XCTUnwrap(library.flatDecks.first { $0.path == path }, path) }
        let cards = try library.search("deck:Mathematik", sort: "noteCrt", reverse: false), all = try library.search("", sort: "noteCrt", reverse: false).count
        library.move(Array(cards.prefix(2)), to: try deck("Uni::Mathe").id); library.move([cards[2]], to: try deck("Uni::Mathe::Analysis").id); library.move([cards[3]], to: try deck("Uni::Recht").id)
        library.suspend([cards[0]])
        let before = cards.map { library.card($0)! }, tree = library.flatDecks.map(\.path), ready = library.totalReady, math = try deck("Uni::Mathe")
        func unchanged(_ line: UInt = #line) { for old in before { let now = library.card(old.id)!; XCTAssertEqual([now.queue, now.due, now.interval, now.kind], [old.queue, old.due, old.interval, old.kind], line: line) } }

        // Ein Kapitel: verschwindet überall, zählt nicht mehr, der Oberstapel bleibt.
        library.archive(math)
        XCTAssertNil(library.errorMessage); XCTAssertEqual(library.archive.map(\.name), ["Mathe"]); XCTAssertEqual(library.archive.first?.total, 3)
        XCTAssertNotNil(id("Uni")); XCTAssertNil(id("Uni::Mathe")); XCTAssertFalse(library.flatDecks.contains { $0.path.hasPrefix("Archiv") })
        XCTAssertEqual(library.totalReady, ready - math.ready); XCTAssertEqual(try library.search(library.activeScope, sort: "noteCrt", reverse: false).count, all - 3)
        XCTAssertEqual(library.menu(for: library.archive[0]).first?.title, "Wiederherstellen"); unchanged()

        // Danach der ganze Stapel: das Kapitel gehört wieder dazu, es gibt nur einen Eintrag.
        library.archive(try deck("Uni"))
        XCTAssertEqual(library.archive.map(\.name), ["Uni"]); XCTAssertEqual(library.archive.first?.total, 4); XCTAssertNil(id("Uni"))
        library.unarchive(library.archive[0])
        XCTAssertNil(library.errorMessage); XCTAssertEqual(library.flatDecks.map(\.path), tree); XCTAssertTrue(library.archive.isEmpty); XCTAssertNil(library.archiveRoot, "Leeres Archiv bleibt nicht zurück"); XCTAssertEqual(library.activeScope, ""); unchanged()

        // Ein einziger Schritt zurück genügt.
        library.archive(try deck("Uni::Mathe")); XCTAssertEqual(library.undoLabel, "Archivieren"); library.undo()
        XCTAssertEqual(library.flatDecks.map(\.path), tree); XCTAssertTrue(library.archive.isEmpty)

        // Gibt es den Stapel inzwischen neu, werden beide zusammengelegt.
        library.archive(try deck("Uni::Mathe")); library.createDeck("Uni::Mathe"); library.createDeck("Uni::Mathe::Algebra")
        XCTAssertEqual(library.archive.map(\.name), ["Mathe", "Analysis"])
        library.unarchive(library.archive[0])
        XCTAssertNil(library.errorMessage); XCTAssertEqual(try deck("Uni::Mathe").total, 3); XCTAssertEqual(try deck("Uni::Mathe::Analysis").total, 1); XCTAssertNotNil(id("Uni::Mathe::Algebra"))
        XCTAssertTrue(library.archive.isEmpty); XCTAssertEqual(try library.search("", sort: "noteCrt", reverse: false).count, all); unchanged()

        // Ein eigener Stapel namens Archiv bleibt ein normaler Stapel.
        // IDs sind Millisekunden. So schnell wie hier bekäme der neue Stapel sonst die des eben gelöschten Archivs.
        Thread.sleep(forTimeInterval: 0.05)
        library.createDeck("Archiv"); library.archive(try deck("Uni::Recht"))
        XCTAssertNotNil(id("Archiv")); XCTAssertEqual(library.archiveRoot?.path, "Archiv 2"); XCTAssertEqual(library.archive.map(\.name), ["Recht"])
        library.reopen(); XCTAssertEqual(library.archive.map(\.name), ["Recht"], "Auch nach einem Neustart")
    }
}
