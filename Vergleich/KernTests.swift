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
}
#endif
