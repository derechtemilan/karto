#if os(macOS)
import Foundation
import XCTest

/// Der Adapter für KartoCore: Wechsel zwischen beiden Kernen dürfen das Lernen nicht stören.
final class KernTests: XCTestCase {
    private func make() throws -> (KartoLearningCore, CollectionPlace, Int64) {
        let place = CollectionPlace(root: FileManager.default.temporaryDirectory.appending(path: "karto-kern-\(UUID().uuidString)"))
        try FileManager.default.createDirectory(at: place.media, withIntermediateDirectories: true)
        let core = try KartoLearningCore(languages: ["de"])
        try core.open(place); try core.setValue("fsrs", Data("true".utf8), undoable: false)
        let deck = try core.addDeck(path: "Länder")
        try core.addPlainNotes((1...5).map { ["Frage \($0)", "Antwort \($0)"] }, deck: deck)
        return (core, place, deck)
    }

    func testAnswerSurvivesADetour() throws {
        let (core, _, deck) = try make()
        try core.select(deck: deck)
        let card = try XCTUnwrap(try core.next().card), before = core.detours
        _ = try core.graphs("", days: 365); XCTAssertEqual(core.detours, before + 1)
        try core.answer(card, .good, at: .now, milliseconds: 1_000)
        XCTAssertEqual(try core.card(card.card.id).reps, 1); XCTAssertEqual(try core.next().new, 4)
        // Widerrufen geht, solange Ankis Kern nicht dazwischen war.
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

    /// Stapeloptionen gehen über Ankis Kern und kommen bei KartoCore an, ohne etwas zu verlieren.
    func testPresetsTravel() throws {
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
        try anki.close()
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
