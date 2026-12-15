#if os(macOS)
import Foundation
import XCTest

/// Wo wirklich gelost wird, dürfen beide Kerne Verschiedenes liefern. Hier zählt, ob jede Karte gleich oft drankommt (Chi-Quadrat).
/// Läuft nur mit TEST_RUNNER_KARTO_LOSE=<Zahl der Ziehungen>.
final class Zufallsprobe: XCTestCase {
    func testLose() throws {
        guard let draws = ProcessInfo.processInfo.environment["KARTO_LOSE"].flatMap(Int.init) else { throw XCTSkip("Nur auf Wunsch") }
        let own = KartoLearningCore(); own.sessionName = "Custom Study Session"
        for (name, core) in [("Anki", try AnkiLearningCore(languages: ["en"])), ("Karto", own)] as [(String, any LearningCore)] {
            let root = FileManager.default.temporaryDirectory.appending(path: "karto-lose-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: root) }
            try FileManager.default.createDirectory(at: root.appending(path: "collection.media"), withIntermediateDirectories: true)
            try core.open(CollectionPlace(root: root)); defer { try? core.close() }
            let deck = try core.addDeck(path: "Lose"), n = 60, size = 15
            try core.addPlainNotes((0..<n).map { ["Frage \($0)", "Antwort"] }, deck: deck)
            let cards = try core.search("deck:Lose", sort: "noteCrt", reverse: false); XCTAssertEqual(cards.count, n)
            var drawn = [Int64: Int](), first = [Int64: Int](), pairs = 0
            for _ in 0..<draws {
                let session = try core.startExtra(.all, amount: size, deck: deck)
                try core.select(deck: session)
                let round = try core.search("deck:Custom*", sort: nil, reverse: false); XCTAssertEqual(round.count, size)
                for id in round { drawn[id, default: 0] += 1 }
                // Geschwister im Stapel sollen nicht zusammenkleben: Wie oft sind die ersten beiden angelegten Karten gemeinsam dabei?
                if round.contains(cards[0]), round.contains(cards[1]) { pairs += 1 }
                let top = try XCTUnwrap(core.next().card).card.id; first[top, default: 0] += 1
                try core.removeDecks([session])
            }
            // Ohne Zurücklegen schwankt die Anzahl weniger, deshalb der Faktor.
            let p = Double(size) / Double(n), e = Double(draws) * p, e1 = Double(draws) / Double(n), f = Double(n - 1)
            let chosen = cards.reduce(0.0) { $0 + pow(Double(drawn[$1] ?? 0) - e, 2) / (e * (1 - p)) } * f / Double(n), top = cards.reduce(0.0) { $0 + pow(Double(first[$1] ?? 0) - e1, 2) / e1 }
            // 99,9-%-Grenze nach Wilson und Hilferty.
            let limit = f * pow(1 - 2 / (9 * f) + 3.0902 * (2 / (9 * f)).squareRoot(), 3)
            let q = p * Double(size - 1) / Double(n - 1), z = (Double(pairs) - Double(draws) * q) / (Double(draws) * q * (1 - q)).squareRoot()
            print(String(format: "LOSE %@: %d Ziehungen, Auswahl χ² %.1f, erste Karte χ² %.1f, Grenze %.1f, Paar z %.2f", name, draws, chosen, top, limit, z))
            XCTAssertLessThan(chosen, limit); XCTAssertLessThan(top, limit); XCTAssertLessThan(abs(z), 3.3)
        }
    }
}
#endif
