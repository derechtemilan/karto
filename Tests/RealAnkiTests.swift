import XCTest

/// Übernimmt eine Kopie des Anki auf diesem Mac in eine Wegwerf-Sammlung. Läuft mit TEST_RUNNER_KARTO_REAL=1.
@MainActor
final class RealAnkiTests: XCTestCase {
    func testRealCollection() async throws {
        guard ProcessInfo.processInfo.environment["KARTO_REAL"] != nil else { throw XCTSkip("Nur auf Wunsch") }
        let profile = try XCTUnwrap(AnkiProfile.all.first)
        let found = try await AnkiTransfer.look(into: profile)
        print("ECHT gefunden", found)
        for mode in [AnkiOptions.Mode.replace, .merge] {
            let root = FileManager.default.temporaryDirectory.appending(path: "karto-echt-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: root) }
            let library = try Library(root: root); Samples.install(in: library)
            let start = Date.now
            try await library.take(profile, .init(mode: mode))
            let copy = try AnkiTransfer.copy(.init(name: "", folder: root), media: false); defer { copy.remove() }
            let got = try AnkiTransfer.contents(of: copy)
            print("ECHT", mode, "Karten \(got.cards) Antworten \(got.reviews) Stapel \(got.decks) Medien \(try FileManager.default.contentsOfDirectory(atPath: library.mediaFolder.path).count) in \(String(format: "%.1f", Date.now.timeIntervalSince(start))) s")
            // Beim Zusammenführen bleiben Antworten zu längst gelöschten Karten zurück.
            XCTAssertEqual(got.reviews, found.reviews, accuracy: mode == .replace ? 0 : 20); XCTAssertEqual(got.cards, mode == .replace ? found.cards : found.cards + 12)
            let reload = Date.now; library.reload(); print("ECHT Neu laden", String(format: "%.0f ms", Date.now.timeIntervalSince(reload) * 1000))
            library.close()
        }
    }
}
