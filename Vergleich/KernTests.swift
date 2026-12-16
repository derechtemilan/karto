#if os(macOS)
import Foundation
import XCTest

/// Der Adapter für KartoCore, ohne Vergleichssammlung.
final class KernTests: XCTestCase {
    private func make() throws -> (KartoLearningCore, CollectionPlace, Int64) {
        let place = CollectionPlace(root: FileManager.default.temporaryDirectory.appending(path: "karto-kern-\(UUID().uuidString)"))
        try FileManager.default.createDirectory(at: place.media, withIntermediateDirectories: true)
        let core = KartoLearningCore()
        try core.open(place); try core.setValue("fsrs", Data("true".utf8), undoable: false)
        let deck = try core.addDeck(path: "Länder")
        try core.addPlainNotes((1...5).map { ["Frage \($0)", "Antwort \($0)"] }, deck: deck)
        return (core, place, deck)
    }

    /// Statistik und Suche zwischen Karte und Antwort stören nicht.
    func testReadingDoesNotDisturbStudy() throws {
        let (core, _, deck) = try make()
        try core.select(deck: deck)
        let card = try XCTUnwrap(try core.next().card)
        _ = try core.graphs("", days: 365); _ = try core.search("Frage", sort: "noteFld", reverse: false)
        try core.answer(card, .good, at: .now, milliseconds: 1_000)
        XCTAssertEqual(try core.card(card.card.id).reps, 1); XCTAssertEqual(try core.next().new, 4)
        try core.undo(); XCTAssertEqual(try core.card(card.card.id).reps, 0)
        try core.close()
    }

    /// Eine Antwort auf eine Karte, die sich wirklich geändert hat, wird abgelehnt.
    func testChangedCardIsRefused() throws {
        let (core, _, deck) = try make()
        try core.select(deck: deck)
        let card = try XCTUnwrap(try core.next().card)
        try core.reset([card.card.id]); try core.suspend([card.card.id], .suspend)
        XCTAssertThrowsError(try core.answer(card, .good, at: .now, milliseconds: 1_000))
        XCTAssertEqual(try core.card(card.card.id).queue, -1)
        try core.close()
    }

    /// Eine neu angelegte Sammlung und Stapeloptionen kommen bei Ankis Kern unverändert an.
    func testAnkiReadsANewCollection() throws {
        let (core, place, deck) = try make()
        var list = try core.presets(for: deck)
        var preset = try XCTUnwrap(list.all.first { $0.config.id == list.current }).config
        preset.config.newPerDay = 3; preset.config.learnSteps = [2, 20]
        try core.savePreset(.init(deck: deck, preset: preset, limits: DeckLimits(), newIgnoresReviews: false, parentLimits: false, fsrs: true, children: false, removed: []))
        list = try core.presets(for: deck)
        XCTAssertEqual(list.all.first { $0.config.id == list.current }?.config.config, preset.config)
        XCTAssertEqual(try core.tree(at: .now).first { $0.id == deck }?.new, 3)
        try core.close()
        let anki = try AnkiLearningCore(languages: ["de"]); try anki.open(place)
        let theirs = try anki.presets(for: deck)
        XCTAssertEqual(theirs.all.first { $0.config.id == theirs.current }?.config.config, preset.config)
        XCTAssertEqual(try anki.search("", sort: nil, reverse: false).count, 5)
        XCTAssertEqual(try anki.client.checkDatabase().problems, [])
        try anki.close()
    }

    /// Mehrere Änderungen in einem Schritt gehen mit einem Widerrufen zurück.
    func testGroupedStepsUndoTogether() throws {
        let (core, _, deck) = try make()
        let step = try core.beginStep("Aufräumen"), cards = try core.search("", sort: "noteCrt", reverse: false)
        try core.flag([cards[0]], 2); try core.describe(deck, "Text"); try core.renameDeck(deck, to: "Europa::Länder"); try core.mergeStep(step)
        XCTAssertEqual(try core.undoSteps().undo, "Aufräumen")
        try core.undo()
        XCTAssertEqual(try core.card(cards[0]).flags, 0); XCTAssertEqual(try core.details(of: deck).text, ""); XCTAssertEqual(try core.deckPaths().filter { $0.contains("Europa") }, [])
        try core.redo(); XCTAssertEqual(try core.deckID(path: "Europa::Länder"), deck)
        try core.close()
    }

    /// Knöpfe sehen in der deutschen App genauso aus wie bisher.
    func testLabelsMatch() throws {
        guard Language.current == "de" else { throw XCTSkip("Nur auf Deutsch") }
        let (core, place, deck) = try make()
        try core.select(deck: deck); let mine = try XCTUnwrap(try core.next().card).intervals; try core.close()
        let anki = try AnkiLearningCore(languages: ["de"]); try anki.open(place); try anki.select(deck: deck)
        XCTAssertEqual(mine, try XCTUnwrap(try anki.next().card).intervals); try anki.close()
    }

    /// Rückweg zur alten Version: Eine mit KartoCore bearbeitete Sammlung (Notizen, Lücken, Typ-Umbau, Antworten) öffnet Ankis Kern fehlerfrei.
    func testRollbackToOldEngineReadsEditedCollection() throws {
        let (core, place, deck) = try make()
        defer { try? FileManager.default.removeItem(at: place.root) }
        // Notiztyp erweitern und CSS ändern
        let types = try core.noteTypes()
        let basicID = try XCTUnwrap(types.first { ["Einfach", "Basic"].contains($0.name) }?.id)
        var basic = try core.noteType(basicID)
        basic.fields.append(.init(name: "Hinweis"))
        basic.css += "\n.card { font-size: 19px; }"
        try core.saveNoteType(basic)
        // Neue Notiz mit drei Feldern und Tags anlegen + bestehende bearbeiten
        let added = try core.addNotes([NewNote(typeID: basicID, deckID: deck, fields: ["Hauptstadt", "Berlin", "Deutschland"], tags: ["geografie", "europa"])])
        XCTAssertEqual(added.count, 1)
        var edited = try core.note(added[0])
        edited.fields[2] = "Bundesrepublik"
        try core.updateNotes([edited])
        // Eine Lückentext-Notiz anlegen
        let clozeID = try XCTUnwrap(types.first { ["Lückentext", "Cloze"].contains($0.name) }?.id)
        _ = try core.addNotes([NewNote(typeID: clozeID, deckID: deck, fields: ["Das {{c1::Herz::Organ}} pumpt {{c2::Blut}}.", "Extra"], tags: ["medizin"])])
        // Karte bewerten und Fälligkeit einer anderen setzen
        try core.select(deck: deck)
        let first = try XCTUnwrap(try core.next().card)
        try core.answer(first, .good, at: .now, milliseconds: 1_500)
        let allCards = try core.search("deck:Länder", sort: "noteCrt", reverse: false)
        try core.setDue([allCards[1]], days: "5")
        try core.close()

        // Alte Version (Ankis Kern) öffnet dieselbe Datei und prüft alles
        let old = try AnkiLearningCore(languages: ["de"])
        try old.open(place)
        XCTAssertEqual(try old.client.checkDatabase().problems, [])
        let oldCards = try old.search("deck:Länder", sort: "noteCrt", reverse: false)
        XCTAssertEqual(oldCards.count, 8) // 5 + 1 Einfach + 2 Lücken
        let oldNote = try old.note(added[0])
        XCTAssertEqual(oldNote.fields, ["Hauptstadt", "Berlin", "Bundesrepublik"])
        XCTAssertEqual(Set(oldNote.tags), Set(["geografie", "europa"]))
        let oldBasic = try old.noteType(basicID)
        XCTAssertEqual(oldBasic.fields.map(\.name), basic.fields.map(\.name))
        XCTAssertTrue(oldBasic.css.contains("font-size: 19px"))
        XCTAssertEqual(try old.card(first.card.id).reps, 1)
        let rendered = try old.render(oldNote, ordinal: 0, type: oldBasic)
        XCTAssertTrue(rendered.question.contains("Hauptstadt"))
        try old.close()
    }
}
#endif
