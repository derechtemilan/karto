import AppKit
import SwiftUI
import XCTest

@MainActor
final class PipTests: XCTestCase {
    private final class ActiveWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
    }
    let root = FileManager.default.temporaryDirectory.appending(path: "pip-tests-\(UUID())")
    private func sample() throws -> (Library, Deck) {
        let library = try Library(root: root.appending(path: "App"))
        library.createDeck("Marketing Analytics I")
        let deck = try XCTUnwrap(library.flatDecks.first { $0.name == "Marketing Analytics I" })
        library.pip.modelOptions = [.init(provider: .claude, model: Provider.claude.models[0], used: 0.1),
                                    .init(provider: .gemini, model: Provider.gemini.models[0], used: 0.3)]
        library.pip.generate = { provider, request in
            if provider.id == "claude" { throw AgentError.failed("rate limit") }
            let json = try XCTUnwrap(request.prompt.split(separator: "\n").first)
            let context = try JSONDecoder().decode([String: [String]].self, from: Data(json.utf8))
            let base = try XCTUnwrap(context["Stapel"]?.first)
            let cards = [
                Changeset.Create(deck: base + "::07 Conversion", notetype: "Einfach", fields: ["Was misst die Conversion Rate?", "Den Anteil der Besucher mit einer Zielaktion."], tags: []),
                Changeset.Create(deck: base, notetype: "Einfach", fields: ["Was zählt die Reichweite?", "Die erreichten Personen."], tags: [])
            ]
            if request.prompt.contains("Neue Kapitel") {
                return AgentOutput(changes: Changeset(create: [.init(deck: base, notetype: "Einfach", fields: ["Was ist neu?", "Ein Kapitel."], tags: [])]), tokens: 1)
            }
            return AgentOutput(changes: Changeset(create: cards, delete: ["99"]), tokens: 1)
        }
        return (library, deck)
    }
    private func finish(_ library: Library) {
        library.close()
        try? FileManager.default.removeItem(at: root)
    }
    private func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<120 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw AgentError.failed("Zeitüberschreitung")
    }

    func testSharedWelcomeAndSeparateTopLevelDecks() throws {
        let (library, parent) = try sample()
        defer { finish(library) }
        let pip = library.pip
        library.createDeck(parent.path + "::Kapitel::Details")
        library.createDeck(parent.path + "I")
        let child = try XCTUnwrap(library.flatDecks.first { $0.name == "Details" })
        let other = try XCTUnwrap(library.decks.first { $0.path == parent.path + "I" })
        let rule = PipRule(enabled: true)
        pip.finishSetup(rule, deck: pip.chatAgent(child.id))
        XCTAssertEqual(pip.requestedChat, parent.id)
        XCTAssertTrue(library.showAgent)
        pip.requestedChat = nil
        pip.finishSetup(rule, deck: parent.id)
        XCTAssertNil(pip.requestedChat)
        XCTAssertEqual(pip.lines(child.id).count, 1)
        XCTAssertEqual(pip.lines(child.id).first?.user, false)
        XCTAssertEqual(pip.lines(child.id).first?.id, pip.lines(parent.id).first?.id)
        XCTAssertTrue(pip.lines(other.id).isEmpty)
        XCTAssertEqual(PipStore(root: library.root).lines(parent.id).count, 1)
        pip.configure(rule, deck: child.id)
        XCTAssertNil(pip.state.rules[child.id])
    }

    func testRecoverEmptyChapterAndExistingThreads() async throws {
        let (original, parent) = try sample()
        original.createDeck(parent.path + "::Applied Causal Research")
        original.createDeck(parent.path + "::Separat")
        let child = try XCTUnwrap(original.flatDecks.first { $0.name == "Applied Causal Research" })
        let separate = try XCTUnwrap(original.flatDecks.first { $0.name == "Separat" })
        let index = original.pip.root.appending(path: "pip.json")
        original.close()
        var state = PipStore.State()
        let rule = PipRule(enabled: true, revisions: true, model: "gemini:gemini-helium")
        state.rules = [parent.id: rule, child.id: rule, separate.id: PipRule(enabled: true)]
        state.threads = [parent.id: [.init(user: true, text: "A")], child.id: [.init(user: false, text: "B")]]
        state.lastConversation = child.id
        try JSONEncoder().encode(state).write(to: index)
        let library = try Library(root: original.root)
        defer { finish(library) }
        let pip = library.pip
        XCTAssertEqual(pip.state.lastConversation, parent.id)
        XCTAssertEqual(pip.rule(child.id).owner, parent.id)
        XCTAssertEqual(pip.rule(separate.id).owner, separate.id)
        XCTAssertEqual(pip.chatAgent(separate.id), parent.id)
        XCTAssertNil(pip.state.threads?[child.id])
        XCTAssertEqual(pip.lines(child.id).prefix(2).map(\.text), ["A", "B"])
        let scope = PipScope(root: parent, library: library)
        let inventory = try await scope.inventory(library, material: "")
        XCTAssertTrue(inventory.lines.contains { $0.contains(child.path + " [0]") })
        XCTAssertFalse(inventory.lines.contains { $0.contains(separate.path) })
        let batch = try XCTUnwrap(library.pipProposals(for: child.id).first)
        XCTAssertEqual(batch.selectedMoves.map(\.from), [child.path])
        pip.accept(batch.id)
        XCTAssertNil(library.errorMessage)
        XCTAssertFalse(library.flatDecks.contains { $0.id == child.id })
        XCTAssertTrue(library.flatDecks.contains { $0.id == separate.id })
        XCTAssertEqual(pip.lines(parent.id).compactMap(\.summary).count, 1)
        XCTAssertTrue(pip.lines(parent.id).compactMap(\.batch).isEmpty)
        library.undo()
        XCTAssertTrue(library.flatDecks.contains { $0.id == child.id })
    }

    func testAgentOptInInheritanceAndReview() async throws {
        let (library, parent) = try sample()
        defer { finish(library) }
        let pip = library.pip
        library.createDeck(parent.path + "::Kapitel")
        let child = try XCTUnwrap(library.flatDecks.first { $0.name == "Kapitel" })
        XCTAssertFalse(pip.rule(child.id).value.enabled)
        XCTAssertEqual(pip.conversationDeck(child.id), parent.id)
        pip.configure(PipRule(enabled: true), deck: parent.id)
        XCTAssertEqual(pip.rule(child.id).owner, parent.id)
        XCTAssertEqual(pip.conversationDeck(child.id), parent.id)
        pip.configure(PipRule(), deck: child.id)
        XCTAssertFalse(pip.rule(child.id).value.enabled)
        XCTAssertEqual(pip.conversationDeck(child.id), parent.id)
        pip.configure(nil, deck: child.id)
        let file = root.appending(path: "07 Conversion.md")
        try "Eine Conversion ist eine Zielaktion.".write(to: file, atomically: true, encoding: .utf8)
        _ = try await library.shelf.add(file, to: child.id)
        try await waitFor { !pip.state.proposals.isEmpty }
        let batch = try XCTUnwrap(library.pipProposals(for: parent.id).first)
        XCTAssertTrue(batch.model.contains("Gemini"))
        XCTAssertEqual(library.deck(child.id)?.total, 0)
        XCTAssertTrue(library.agent.chat.entries.isEmpty)
        pip.toggle(batch.id, [0])
        let persisted = PipStore(root: library.root)
        XCTAssertEqual(persisted.state.proposals.first?.selected.count, 1)
        pip.accept(batch.id)
        XCTAssertEqual(library.deck(child.id)?.total, 1, library.errorMessage ?? "")
        XCTAssertFalse(library.flatDecks.contains { $0.name == "07 Conversion" })
        XCTAssertTrue(pip.state.proposals.isEmpty)
        XCTAssertEqual(pip.lines(child.id).first?.text, L("Schau dir meinen Vorschlag an."))
        XCTAssertEqual(pip.lines(child.id).last?.summary?.cards, 1)
        library.undo()
        XCTAssertEqual(library.deck(child.id)?.total, 0)
    }

    func testShelfReportsKnownFolderFileAndEmptyResult() async throws {
        let (library, deck) = try sample()
        defer { finish(library) }
        let pip = library.pip
        let folder = root.appending(path: "Uni")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "Formeln.md")
        try "Kennzahlen".write(to: file, atomically: true, encoding: .utf8)
        pip.configure(PipRule(enabled: true), deck: deck.id)
        pip.connect(try PipFolder(folder, writable: false), deck: deck.id)
        try await waitFor { pip.scanning.isEmpty }
        var runs = 0
        pip.generate = { _, _ in
            runs += 1
            return AgentOutput(changes: Changeset(), tokens: 1)
        }
        pip.analyzeExisting(deck.id)
        try await waitFor { runs == 1 && pip.state.jobs.isEmpty }
        XCTAssertTrue(pip.lines(deck.id).isEmpty)
        _ = try await library.shelf.add(file, to: deck.id)
        try await waitFor { pip.lines(deck.id).count == 1 }
        XCTAssertTrue(pip.lines(deck.id)[0].text.contains("Formeln"))
        XCTAssertEqual(runs, 1)
        let revision = root.appending(path: "Formeln.md")
        try "Neue Kennzahlen".write(to: revision, atomically: true, encoding: .utf8)
        _ = try await library.shelf.add(revision, to: deck.id)
        try await waitFor { pip.lines(deck.id).count == 2 }
        XCTAssertEqual(runs, 2)
        XCTAssertTrue(pip.lines(deck.id)[1].text.contains("Formeln"))
        XCTAssertTrue(pip.state.proposals.isEmpty)
        XCTAssertEqual(PipStore(root: library.root).lines(deck.id).count, 2)
    }

    func testFolderWatchAccessAndChanges() async throws {
        let (library, deck) = try sample()
        defer { finish(library) }
        let pip = library.pip
        let folder = root.appending(path: "Uni")
        let sub = folder.appending(path: "Folien")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let existing = sub.appending(path: "Alt.txt")
        try "Alter Text".write(to: existing, atomically: true, encoding: .utf8)
        let privateFile = root.appending(path: "Privat.md")
        try "Vertraulich".write(to: privateFile, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: sub.appending(path: "Link.md"), withDestinationURL: privateFile)
        pip.configure(PipRule(enabled: true, revisions: true), deck: deck.id)
        pip.connect(try PipFolder(folder, writable: false), deck: deck.id)
        try await waitFor { pip.scanning.isEmpty }
        XCTAssertEqual(library.shelf.linked.count, 1, pip.issues[deck.id] ?? "")
        XCTAssertTrue(pip.state.proposals.isEmpty)
        XCTAssertThrowsError(try pip.export("Text", name: "test", deck: deck.id))
        let file = sub.appending(path: "07.md")
        try "Conversion Rate".write(to: file, atomically: true, encoding: .utf8)
        try await waitFor { pip.state.proposals.count == 1 }
        let picked = await library.shelfPick("Conversion", focus: .deck(deck.id))
        XCTAssertTrue(picked.prompt.contains("Conversion Rate"))
        XCTAssertFalse(picked.prompt.contains("Vertraulich"))
        let unrelated = await library.shelfPick("Conversion", focus: .all)
        XCTAssertFalse(unrelated.prompt.contains("Conversion Rate"))
        let batch = try XCTUnwrap(pip.state.proposals.first)
        pip.accept(batch.id)
        XCTAssertTrue(library.flatDecks.contains { $0.name == "07 Conversion" }, library.errorMessage ?? "")
        try FileManager.default.copyItem(at: file, to: folder.appending(path: "Kopie.md"))
        pip.scan(deck.id)
        try await waitFor { pip.scanning.isEmpty }
        XCTAssertTrue(pip.state.jobs.isEmpty)
        XCTAssertTrue(pip.state.proposals.isEmpty)
        try "Neue Kapitel".write(to: file, atomically: true, encoding: .utf8)
        try await waitFor { pip.state.proposals.count == 1 }
        pip.discard(pip.state.proposals[0].id)
        pip.connect(try PipFolder(folder, writable: true), deck: deck.id)
        XCTAssertThrowsError(try pip.export("Text", name: "../Privat", deck: deck.id))
        let saved = try pip.export("Zusammenfassung", name: "Lernzettel", deck: deck.id)
        XCTAssertThrowsError(try pip.export("Anderer Text", name: "Lernzettel", deck: deck.id))
        XCTAssertEqual(try String(contentsOf: saved, encoding: .utf8), "Zusammenfassung")
        pip.scan(deck.id)
        try await waitFor { pip.scanning.isEmpty }
        XCTAssertFalse(library.shelf.linked.contains { $0.name == "Lernzettel.md" })
        pip.connect(nil, deck: deck.id)
        XCTAssertTrue(library.shelf.linked.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    func testFolderInheritedAcrossChapters() async throws {
        let (library, deck) = try sample()
        defer { finish(library) }
        let pip = library.pip
        library.createDeck(deck.path + "::Kapitel::Abschnitt")
        let middle = try XCTUnwrap(library.flatDecks.first { $0.name == "Kapitel" })
        let child = try XCTUnwrap(library.flatDecks.first { $0.name == "Abschnitt" })
        let dir = root.appending(path: "Vorlesung")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "Kennzahlen".write(to: dir.appending(path: "Skript.md"), atomically: true, encoding: .utf8)
        pip.connect(try PipFolder(dir, writable: false), deck: deck.id)
        try await waitFor { pip.scanning.isEmpty }
        XCTAssertEqual(pip.connection(child.id)?.owner, deck.id)
        XCTAssertEqual(pip.connection(child.id)?.folder.writable, false)
        XCTAssertTrue(library.hasShelf(.deck(child.id)))
        let local = root.appending(path: "Lokal")
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        pip.connect(try PipFolder(local, writable: true), deck: middle.id)
        try await waitFor { pip.scanning.isEmpty }
        XCTAssertEqual(pip.connection(child.id)?.owner, middle.id)
        XCTAssertEqual(pip.connection(child.id)?.folder.writable, true)
        XCTAssertFalse(library.hasShelf(.deck(child.id)))
        XCTAssertNil(pip.state.folders[child.id])
        pip.connect(nil, deck: middle.id)
        XCTAssertEqual(pip.connection(child.id)?.owner, deck.id)
        pip.connect(nil, deck: deck.id)
        XCTAssertNil(pip.connection(child.id))
    }

    func testFixedModelDoesNotSwitchAtLimit() async throws {
        let (library, deck) = try sample()
        defer { finish(library) }
        let pip = library.pip
        let file = root.appending(path: "Beispiel.md")
        try "Eine Zielaktion".write(to: file, atomically: true, encoding: .utf8)
        pip.configure(PipRule(enabled: true, model: "claude:sonnet"), deck: deck.id)
        _ = try await library.shelf.add(file, to: deck.id)
        try await waitFor { pip.state.jobs.first?.error == "rate limit" }
        XCTAssertTrue(pip.state.proposals.isEmpty)
        pip.configure(PipRule(enabled: true), deck: deck.id)
        pip.retry(deck.id)
        try await waitFor { !pip.state.proposals.isEmpty }
        XCTAssertTrue(pip.state.proposals.first?.model.contains("Gemini") == true)
    }

    func testScopedCardsAndLimits() {
        let options: [PipModel] = [
            .init(provider: .codex, model: Provider.codex.models[0], used: nil),
            .init(provider: .claude, model: Provider.claude.models[0], used: 1),
            .init(provider: .gemini, model: Provider.gemini.models[0], used: 0.1)
        ]
        XCTAssertEqual(PipModel.ranked(options, fixed: "").map(\.provider.id), ["gemini", "codex"])
        XCTAssertEqual(PipModel.ranked(options, fixed: options[1].id).map(\.provider.id), ["claude"])
        XCTAssertTrue(PipModel.ranked(options, fixed: "missing").isEmpty)
        XCTAssertTrue(PipModel.limited("Das Limit bei Gemini ist gerade aufgebraucht."))
        XCTAssertFalse(PipModel.limited("Keine Antwort"))
        let clean = PipStore.clean([
            .init(deck: "Fremd", notetype: "x", fields: ["Frage", "Antwort"], tags: ["x"]),
            .init(deck: "Uni", notetype: "x", fields: ["Frage?", "doppelt"], tags: []),
            .init(deck: "Uni::Test", notetype: "x", fields: ["Weitere Frage", "[sound:file]"], tags: []),
            .init(deck: "Uni::Test", notetype: "x", fields: ["Bereits da", "Ja"], tags: [])
        ], root: "Uni", type: "Einfach", known: ["bereitsda"])
        XCTAssertEqual(clean, [.init(deck: "Uni", notetype: "Einfach", fields: ["Frage", "Antwort"], tags: [])])
    }

    func testOlderReceiptsAreGroupedWithoutChangingHistory() throws {
        let pip = PipStore(root: root)
        defer { try? FileManager.default.removeItem(at: root) }
        var state = PipStore.State()
        state.threads = [1: [
            .init(user: false, text: "A", receipt: "15 Karten hinzugefügt"),
            .init(user: false, text: "B", receipt: "14 Karten hinzugefügt"),
            .init(user: true, text: "Weiter"),
            .init(user: false, text: "C", receipt: "Added 12 cards"),
            .init(user: false, text: "D", receipt: "Bereits vorhanden")
        ]]
        let index = pip.root.appending(path: "pip.json")
        let bytes = try JSONEncoder().encode(state)
        try bytes.write(to: index)
        let lines = PipStore(root: root).lines(1)
        XCTAssertEqual(lines.map(\.text), ["A", "B", "Weiter", "C", "D"])
        XCTAssertEqual(lines.compactMap(\.summary).count, 2)
        XCTAssertEqual(lines[safe: 1]?.summary?.cards, 29)
        XCTAssertEqual(lines.last?.summary?.cards, 12)
        XCTAssertEqual(try Data(contentsOf: index), bytes)
    }

    func testPipConversationAndBulkUndo() async throws {
        let (library, deck) = try sample()
        defer { finish(library) }
        let pip = library.pip
        let agentID = library.agent.chat.id
        pip.configure(PipRule(enabled: true), deck: deck.id)
        pip.send("Erstelle zwei Karten", deck: deck.id)
        try await waitFor { pip.state.proposals.count == 1 }
        pip.send("Neue Kapitel", deck: deck.id)
        try await waitFor { pip.state.proposals.count == 2 }
        pip.toggle(pip.state.proposals[0].id, [1])
        pip.accept(Set(pip.state.proposals.map(\.id)))
        XCTAssertEqual(library.deck(deck.id)?.total, 2, library.errorMessage ?? "")
        XCTAssertEqual(pip.lines(deck.id).compactMap(\.summary).count, 1)
        XCTAssertEqual(pip.lines(deck.id).last?.summary?.cards, 2)
        XCTAssertEqual(pip.lines(deck.id).last?.summary?.destinations.count, 2)
        XCTAssertTrue(pip.state.proposals.isEmpty)
        library.undo()
        XCTAssertEqual(library.deck(deck.id)?.total, 0)
        pip.generate = { _, request in
            XCTAssertTrue(request.prompt.contains("Neue Kapitel"))
            XCTAssertTrue(request.prompt.contains("danke"))
            return AgentOutput(changes: Changeset(message: "Sehr gern!"), tokens: 1)
        }
        pip.send("danke", deck: deck.id)
        try await waitFor { pip.state.jobs.isEmpty }
        let restored = PipStore(root: library.root)
        XCTAssertEqual(restored.lines(deck.id).last?.text, "Sehr gern!")
        XCTAssertEqual(library.agent.chat.id, agentID)
        XCTAssertTrue(library.agent.chat.entries.isEmpty)
    }

    func testOrganizeAndUndo() async throws {
        let (library, deck) = try sample()
        defer { finish(library) }
        let pip = library.pip
        pip.configure(PipRule(enabled: true), deck: deck.id)
        pip.send("Erstelle Karten", deck: deck.id)
        try await waitFor { pip.state.proposals.count == 1 }
        pip.accept(pip.state.proposals[0].id)
        let old = try XCTUnwrap(library.flatDecks.first { $0.name == "07 Conversion" })
        let card = try XCTUnwrap(library.search("", sort: "noteCrt", reverse: true).first { library.card($0)?.deckID == deck.id })
        let renamed = deck.path + "::Grundlagen::Conversion"
        let target = deck.path + "::Reichweite"
        library.createDeck(deck.path + "::Privat")
        let privateDeck = try XCTUnwrap(library.flatDecks.first { $0.name == "Privat" })
        pip.configure(PipRule(), deck: privateDeck.id)
        pip.generate = { _, request in
            XCTAssertTrue(request.prompt.contains("Was zählt die Reichweite?"))
            XCTAssertFalse(request.prompt.contains("Privat"))
            return AgentOutput(changes: Changeset(organize: [
                .init(id: "c\(card)", destination: privateDeck.path),
                .init(id: "c\(card)", destination: "Fremd"),
                .init(id: "d\(old.id)", destination: old.path + "::Zyklus"),
                .init(id: "d\(old.id)", destination: renamed),
                .init(id: "c\(card)", destination: target)
            ]), tokens: 2)
        }
        pip.send("Prüfe meine Stapelstruktur", deck: deck.id)
        try await waitFor { pip.state.jobs.isEmpty }
        let batch = try XCTUnwrap(pip.state.proposals.first)
        XCTAssertEqual(batch.count, 2)
        XCTAssertEqual(library.card(card)?.deckID, deck.id)
        pip.accept(batch.id)
        XCTAssertEqual(library.deck(old.id)?.path, renamed, library.errorMessage ?? "")
        XCTAssertEqual(library.card(card).flatMap { library.deck($0.deckID)?.path }, target)
        library.undo()
        XCTAssertEqual(library.deck(old.id)?.path, old.path)
        XCTAssertEqual(library.card(card)?.deckID, deck.id)
    }

    func testAnswerReviewAndStaleSuggestion() async throws {
        let (library, deck) = try sample()
        defer { finish(library) }
        let pip = library.pip
        pip.configure(PipRule(enabled: true), deck: deck.id)
        let type = try XCTUnwrap(library.simpleNoteTypeForPip?.name)
        let front = "Was ist eine Conversion?"
        try library.apply(Changeset(create: [
            .init(deck: deck.path, notetype: type, fields: [front, "Aktion"], tags: ["Kurs"])
        ]), allowed: [])
        let id = try XCTUnwrap(library.search("deck:" + quoted(deck.path), sort: "noteCrt", reverse: true).first)
        let note = try XCTUnwrap(library.card(id)?.noteID)
        let answer = "Eine zuvor definierte Zielaktion."
        pip.generate = { _, request in
            XCTAssertTrue(request.prompt.contains("c\(id)"))
            return AgentOutput(changes: Changeset(update: [
                .init(note_id: "c42", fields: [front, "Fremde Karte"], tags: []),
                .init(note_id: "c\(id)", fields: [front, "<b>HTML</b>"], tags: []),
                .init(note_id: "c\(id)", fields: [front, answer], tags: ["Fremd"])
            ]), tokens: 1)
        }
        pip.send("Verbessere meine Antwort", deck: deck.id)
        try await waitFor { pip.state.jobs.isEmpty }
        let first = try XCTUnwrap(pip.state.proposals.first)
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(first.selectedAnswers.first?.previous, "Aktion")
        XCTAssertEqual(library.note(note)?.fields, [front, "Aktion"])
        pip.toggle(first.id, [0])
        pip.accept(first.id)
        XCTAssertEqual(library.note(note)?.fields, [front, "Aktion"])
        pip.toggle(first.id, [0])
        pip.accept(first.id)
        XCTAssertEqual(library.note(note)?.fields, [front, answer], library.errorMessage ?? "")
        XCTAssertEqual(library.note(note)?.tags, ["Kurs"])
        library.undo()
        XCTAssertEqual(library.note(note)?.fields, [front, "Aktion"])
        pip.send("Verbessere meine Antwort", deck: deck.id)
        try await waitFor { pip.state.jobs.isEmpty }
        let second = try XCTUnwrap(pip.state.proposals.first)
        try library.apply(Changeset(update: [.init(note_id: String(note), fields: [front, "Meine Änderung"], tags: [])]), allowed: [note])
        pip.accept(second.id)
        XCTAssertNotNil(library.errorMessage)
        XCTAssertEqual(library.note(note)?.fields.last, "Meine Änderung")
    }

    func testMovingLastCardsArchivesOnlyEmptiedChapterAndUndoesTogether() async throws {
        let (library, deck) = try sample()
        defer { finish(library) }
        let pip = library.pip
        pip.configure(PipRule(enabled: true), deck: deck.id)
        let source = deck.path + "::Applied Causal Research"
        let target = deck.path + "::04 - Causal Research"
        let empty = deck.path + "::Freies Kapitel"
        library.createDeck(empty)
        let type = try XCTUnwrap(library.simpleNoteTypeForPip?.name)
        try library.apply(Changeset(create: ["A", "B"].map {
            .init(deck: source, notetype: type, fields: [$0, "Antwort"], tags: [])
        }), allowed: [])
        let original = try XCTUnwrap(library.flatDecks.first { $0.path == source })
        let ids = try library.search("deck:" + quoted(source), sort: "noteCrt", reverse: true)
        XCTAssertEqual(ids.count, 2)
        pip.generate = { _, _ in
            AgentOutput(changes: Changeset(organize: ids.map { .init(id: "c\($0)", destination: target) }), tokens: 1)
        }
        pip.send("Prüfe meine Stapelstruktur", deck: deck.id)
        try await waitFor { pip.state.jobs.isEmpty }
        let first = try XCTUnwrap(pip.state.proposals.first)
        pip.toggle(first.id, [1])
        pip.accept(first.id)
        XCTAssertEqual(library.deck(original.id)?.total, 1)
        XCTAssertTrue(library.flatArchive.isEmpty)
        pip.send("Prüfe meine Stapelstruktur", deck: deck.id)
        try await waitFor { pip.state.jobs.isEmpty }
        let rest = try XCTUnwrap(pip.state.proposals.first)
        pip.accept(rest.id)
        XCTAssertNil(library.errorMessage)
        XCTAssertEqual(library.flatDecks.first { $0.path == target }?.total, 2)
        XCTAssertTrue(library.flatArchive.contains { $0.id == original.id && $0.total == 0 })
        XCTAssertTrue(library.flatDecks.contains { $0.path == empty })
        library.undo()
        XCTAssertTrue(library.flatArchive.isEmpty)
        XCTAssertEqual(library.deck(original.id)?.path, source)
        XCTAssertEqual(library.deck(original.id)?.total, 1)
        XCTAssertEqual(library.flatDecks.first { $0.path == target }?.total, 1)
    }

    func testReviewEmptyChaptersProtectsFolderAndRechecksBeforeArchiving() async throws {
        let (library, deck) = try sample()
        defer { finish(library) }
        let pip = library.pip
        pip.configure(PipRule(enabled: true), deck: deck.id)
        let empty = deck.path + "::Leeres Kapitel"
        library.createDeck(empty)
        library.createDeck(deck.path + "::Unterlagen")
        let linked = try XCTUnwrap(library.flatDecks.first { $0.name == "Unterlagen" })
        let dir = root.appending(path: "Material")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        pip.connect(try PipFolder(dir, writable: false), deck: linked.id)
        pip.suggestEmptyChapters(deck.id)
        let batch = try XCTUnwrap(pip.state.proposals.first)
        XCTAssertEqual(batch.selectedMoves.map(\.from), [empty])
        let type = try XCTUnwrap(library.simpleNoteTypeForPip?.name)
        try library.apply(Changeset(create: [
            .init(deck: empty, notetype: type, fields: ["Inzwischen ergänzt", "Antwort"], tags: [])
        ]), allowed: [])
        pip.accept(batch.id)
        XCTAssertNotNil(library.errorMessage)
        XCTAssertTrue(library.flatArchive.isEmpty)
        XCTAssertEqual(library.flatDecks.first { $0.path == empty }?.total, 1)
        library.undo()
        library.errorMessage = nil
        pip.accept(batch.id)
        XCTAssertNil(library.errorMessage)
        XCTAssertFalse(library.flatDecks.contains { $0.path == empty })
        XCTAssertTrue(library.flatDecks.contains { $0.id == linked.id })
    }

    func testChapterConsolidationAndUndo() async throws {
        let (library, deck) = try sample()
        defer { finish(library) }
        let pip = library.pip
        pip.configure(PipRule(enabled: true), deck: deck.id)
        let canonical = deck.path + "::06 - Analysis of Variance"
        let source = deck.path + "::Analysis of Variance"
        let other = deck.path + "::06 Analysis of Variance"
        let type = try XCTUnwrap(library.simpleNoteTypeForPip?.name)
        library.createDeck(canonical)
        try library.apply(Changeset(create: [
            .init(deck: source, notetype: type, fields: ["Frage A", "Antwort"], tags: []),
            .init(deck: other, notetype: type, fields: ["Frage B", "Antwort"], tags: [])
        ]), allowed: [])
        let original = try XCTUnwrap(library.flatDecks.first { $0.path == source })
        let target = try XCTUnwrap(library.flatDecks.first { $0.path == canonical })
        let ids = try library.search("deck:" + quoted(deck.path), sort: "noteCrt", reverse: true)
        let scope = PipScope(root: deck, library: library)
        XCTAssertEqual(scope.preferredChapter(source), canonical)
        XCTAssertEqual(scope.preferredChapter(other), canonical)
        XCTAssertEqual(scope.preferredChapter(deck.path + "::07 Analysis of Variance"), deck.path + "::07 Analysis of Variance")
        pip.generate = { _, _ in AgentOutput(changes: Changeset(), tokens: 1) }
        pip.send("Bitte alle Karten einem Kapitel zuordnen", deck: deck.id)
        try await waitFor { pip.state.jobs.isEmpty }
        let batch = try XCTUnwrap(pip.state.proposals.first)
        XCTAssertEqual(batch.count, 2)
        XCTAssertEqual(library.deck(original.id)?.total, 1)
        XCTAssertEqual(library.deck(target.id)?.total, 0)
        pip.accept(batch.id)
        XCTAssertNil(library.errorMessage)
        XCTAssertEqual(library.deck(target.id)?.total, 2)
        XCTAssertTrue(ids.allSatisfy { library.card($0)?.deckID == target.id })
        XCTAssertTrue(library.flatArchive.contains { $0.id == original.id && $0.total == 0 })
        library.undo()
        XCTAssertEqual(library.deck(original.id)?.path, source)
        XCTAssertEqual(library.deck(original.id)?.total, 1)
        XCTAssertEqual(library.deck(target.id)?.total, 0)
        XCTAssertTrue(library.flatArchive.isEmpty)
        pip.suggestDuplicates(deck.id)
        let local = try XCTUnwrap(pip.state.proposals.first)
        XCTAssertEqual(local.count, 2)
        try library.apply(Changeset(create: [
            .init(deck: source, notetype: type, fields: ["Inzwischen ergänzt", "Antwort"], tags: [])
        ]), allowed: [])
        pip.accept(local.id)
        XCTAssertNotNil(library.errorMessage)
        XCTAssertEqual(library.deck(target.id)?.total, 0)
        XCTAssertEqual(library.deck(original.id)?.total, 2)
    }

    func testFinderFiling() async throws {
        let (library, deck) = try sample()
        defer { finish(library) }
        let fm = FileManager.default
        let dir = root.appending(path: "Ordner")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let source = root.appending(path: "Statistik.md")
        try "Inhalt".write(to: source, atomically: true, encoding: .utf8)
        let folder = try PipFolder(dir, writable: true)
        let pip = library.pip
        pip.connect(folder, deck: deck.id)
        let tool = pip.filing
        tool.incoming = [source]
        pip.generate = { _, request in
            XCTAssertFalse(request.prompt.contains(source.path))
            return AgentOutput(changes: Changeset(organize: [.init(id: "f0", destination: "Uni")]), tokens: 1)
        }
        await tool.preview(deck.id, library: library)
        XCTAssertEqual(tool.plans.count, 1, tool.notice)
        let copy = dir.appending(path: "Uni/Statistik.md")
        XCTAssertFalse(fm.fileExists(atPath: copy.path))
        await tool.apply(deck.id, pip: pip)
        XCTAssertTrue(fm.fileExists(atPath: source.path))
        XCTAssertTrue(fm.fileExists(atPath: copy.path), tool.notice)
        let inventory = try PipFiles(folder: folder, incoming: [])
        try fm.createSymbolicLink(at: dir.appending(path: "Link"), withDestinationURL: root)
        for bad in ["../Privat", "/etc", "Link", ".hidden"] {
            XCTAssertThrowsError(try inventory.plans([.init(id: "f0", destination: bad)]))
        }
        let plans = try inventory.plans([.init(id: "f0", destination: "Statistik")])
        XCTAssertThrowsError(try inventory.apply(plans, current: PipFolder(dir, writable: false)))
        try inventory.apply(plans, current: folder)
        XCTAssertFalse(fm.fileExists(atPath: copy.path))
        XCTAssertTrue(fm.fileExists(atPath: dir.appending(path: "Statistik/Statistik.md").path))
        XCTAssertThrowsError(try inventory.apply(plans, current: folder))
    }

    func testPipViews() async throws {
        guard let output = ProcessInfo.processInfo.environment["PIP_SHOTS"] else { throw XCTSkip() }
        let (library, deck) = try sample()
        defer { finish(library) }
        library.pip.configure(PipRule(enabled: true), deck: deck.id)
        let file = root.appending(path: "07 Conversion.md")
        try "Vorlesung 7".write(to: file, atomically: true, encoding: .utf8)
        _ = try await library.shelf.add(file, to: deck.id)
        try await waitFor { !library.pip.state.proposals.isEmpty }
        func shot(_ name: String, _ view: some View, width: CGFloat, height: CGFloat) async throws {
            let frame = CGRect(x: 0, y: 0, width: width, height: height)
            let host = NSHostingView(rootView: view.frame(width: width, height: height).background(Theme.side).environment(library))
            let window = ActiveWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderBack(nil)
            defer { window.close() }
            try await Task.sleep(for: .milliseconds(350))
            host.layoutSubtreeIfNeeded()
            let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: frame))
            host.cacheDisplay(in: frame, to: image)
            try image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: output).appending(path: name + ".png"))
        }
        try await shot("pipchat", VStack(spacing: 0) {
            PipHeading(working: false) {}.frame(height: 88)
            PipReview(deck: deck.id)
            PipComposer(deck: deck.id)
        }, width: 378, height: 610)
        library.agent.keep(Usage(windows: [.init(name: "Woche", used: 0.22)]), for: .claude)
        library.pip.configure(PipRule(enabled: true, model: "claude:sonnet"), deck: deck.id)
        try await shot("pipFixed", VStack(spacing: 0) {
            PipReview(deck: deck.id, headerHeight: PipHeading.height)
            PipComposer(deck: deck.id)
        }.overlay(alignment: .top) {
            PipHeading(working: false) {}.frame(height: PipHeading.height)
        }, width: 378, height: 610)
        try await shot("review", PipReview(deck: deck.id), width: 316, height: 420)
        let batch = try XCTUnwrap(library.pip.state.proposals.first)
        try await shot("card", PipCardSheet(batchID: batch.id, index: 0), width: 590, height: 490)
        try await shot("config", PipSettings(deck: deck.id).background(Theme.canvas, in: .rect(cornerRadius: 20)), width: 456, height: 542)
        library.createDeck("Biologie")
        let fresh = try XCTUnwrap(library.decks.first { $0.name == "Biologie" })
        try await shot("setup", PipSettings(deck: fresh.id).background(Theme.canvas, in: .rect(cornerRadius: 20)), width: 456, height: 508)
        try await shot("unconnected", ShelfSection(deck: deck).padding(.horizontal, 12).background(Theme.canvas), width: 432, height: 120)
        try await shot("folder", PipFolderSheet(deck: deck.id), width: 444, height: 362)
        try await shot("row", AgentPanel(), width: 375, height: 610)
        try await shot("models", PipModelPicker(selection: .constant("claude:sonnet")).background(Theme.menu), width: 392, height: 300)
        try await shot("thinking", HStack { PipImage(size: 24); PipThinking(title: PipStore.Phase.thinking.title) }, width: 260, height: 58)
        let folder = root.appending(path: "MaRa I")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        library.pip.connect(try PipFolder(folder, writable: false), deck: deck.id)
        try await shot("linkedFolder", PipFolderSheet(deck: deck.id), width: 424, height: 410)
        library.createDeck(deck.path + "::Unterkapitel")
        let child = try XCTUnwrap(library.flatDecks.first { $0.name == "Unterkapitel" })
        try await shot("inherited", ShelfSection(deck: child).padding(.horizontal, 12).background(Theme.canvas), width: 432, height: 120)
        try await shot("inheritedFolder", PipFolderSheet(deck: child.id), width: 424, height: 450)
        library.pip.accept(batch.id)
        try await shot("receipt", PipReview(deck: deck.id), width: 362, height: 136)
        try await shot("connected", ShelfSection(deck: deck).padding(.horizontal, 12).background(Theme.canvas), width: 432, height: 120)
        library.pip.generate = { _, _ in
            AgentOutput(changes: Changeset(message: "Die Conversion Rate ist der Anteil der Besucher, die eine gewünschte Aktion ausführen."), tokens: 1)
        }
        library.pip.send("Was bedeutet die Conversion Rate?", deck: deck.id)
        try await waitFor { library.pip.state.jobs.isEmpty }
        try await shot("pipScroll", VStack(spacing: 0) {
            PipReview(deck: deck.id, headerHeight: PipHeading.height)
            AgentInput(draft: .constant("Danke!"), files: .constant([]), placeholder: "", available: true, sendColor: Theme.pipBlue) {}
                .padding(14)
        }.overlay(alignment: .top) {
            PipHeading(working: false) {}.frame(height: PipHeading.height)
        }, width: 378, height: 285)
    }
}
