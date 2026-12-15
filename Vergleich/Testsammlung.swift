#if os(macOS)
import AnkiCore
import Foundation
import XCTest

/// Erzeugt die Testsammlungen für Vergleich und Messung. Läuft nur mit TEST_RUNNER_KARTO_TESTSAMMLUNG=<Zielordner>.
/// Alles ist erfunden und entsteht aus festen Startwerten, zwei Läufe am selben Tag ergeben dieselben Karten.
@MainActor
final class Testsammlung: XCTestCase {
    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 { state &+= 0x9E37_79B9_7F4A_7C15; var z = state; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31) }
        mutating func int(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &self) }
        mutating func chance(_ percent: Int) -> Bool { int(1...100) <= percent }
    }

    func testBuild() async throws {
        guard let target = ProcessInfo.processInfo.environment["KARTO_TESTSAMMLUNG"] else { throw XCTSkip("Nur auf Wunsch") }
        for (name, cards, decks) in [("klein", 300, 6), ("mittel", 4_000, 24), ("gross", 50_000, 200)] {
            try await build(name, cards: cards, decks: decks, into: URL(filePath: target))
        }
    }

    private func build(_ name: String, cards wanted: Int, decks: Int, into target: URL) async throws {
        let root = target.appending(path: name); try? FileManager.default.removeItem(at: root)
        let library = try Library(root: root), client = library.client
        var dice = Dice(state: UInt64(wanted))
        let words = ["Leber", "Niere", "Nachfrage", "Integral", "Grundrecht", "Zellkern", "Rendite", "Vektor", "Muskel", "Vertrag", "Signal", "Enzym"]
        let types = try client.getNotetypeNames().entries.sorted { $0.id < $1.id }.map { entry in var id = Anki_Notetypes_NotetypeId(); id.ntid = entry.id; return try client.getNotetype(id) }
        let basic = try XCTUnwrap(types.first { $0.templates.count == 1 && $0.config.kind == .normal }), both = try XCTUnwrap(types.first { $0.templates.count == 2 }), cloze = try XCTUnwrap(types.first { $0.config.kind == .cloze })

        // Ein Drittel der Stapel sind Oberstapel mit je zwei Kapiteln.
        var ids: [Int64] = []
        for i in 0..<decks {
            let group = String(format: "Fach %03d", i / 3)
            var deck = try client.newDeck(); deck.name = i % 3 == 0 ? group : "\(group)::Kapitel \(i % 3)"
            ids.append(try client.addDeck(deck).id)
        }
        var made = 0, n = 0
        while made < wanted {
            var batch = Anki_Notes_AddNotesRequest()
            while batch.requests.count < 4_000, made < wanted {
                let type = n % 10 == 9 ? both : n % 5 == 3 ? cloze : basic
                var key = Anki_Notetypes_NotetypeId(); key.ntid = type.id
                var request = Anki_Notes_AddNoteRequest(); request.note = try client.newNote(key); request.deckID = ids[dice.int(0...(decks - 1))]
                let word = words[dice.int(0...(words.count - 1))]
                if type.id == cloze.id { request.note.fields[0] = "\(word) \(n): {{c1::erste Lücke \(n)}} und {{c2::zweite::Hinweis}}"; made += 2 }
                else { request.note.fields[0] = "Was bedeutet <b>\(word)</b> Nummer \(n)?"; request.note.fields[1] = "Die Antwort zu \(word) \(n), mit etwas mehr Text, wie echte Karten ihn haben."; made += type.id == both.id ? 2 : 1 }
                if n % 7 == 0 { request.note.tags = ["wichtig", "thema::\(word)"] }
                batch.requests.append(request); n += 1
            }
            _ = try client.addNotes(batch)
        }
        // Zweites Profil: Geschwister zurückstellen, andere Reihenfolge, knappe Limits, zwei Lernschritte.
        library.reload()
        for (i, id) in ids.enumerated() where i % 6 == 0 {
            var draft = try library.presetDraft(for: id)
            if i == 0 { draft.preset.id = 0; draft.preset.name = "Streng" }
            else { draft.preset = try XCTUnwrap(library.presets(for: id).allConfig.first { $0.config.name == "Streng" }).config }
            draft.config.buryNew = true; draft.config.buryReviews = true; draft.config.buryInterdayLearning = true
            draft.config.newPerDay = 12; draft.config.reviewsPerDay = 60; draft.config.learnSteps = [1, 10, 1440]; draft.config.relearnSteps = [10]
            draft.config.reviewOrder = .intervalsAscending; draft.config.newMix = .afterReviews; draft.config.desiredRetention = 0.92
            draft.children = true
            try library.save(draft, for: id)
        }
        let today = Int(try client.schedTimingToday().daysElapsed); XCTAssertEqual(today, 0)
        library.close()

        let answers = try history(root, &dice)

        // FSRS einmal aus und an: Der Kern berechnet die Gedächtniswerte aus dem Verlauf.
        let again = try Library(root: root)
        for on in [false, true] { var draft = try again.presetDraft(for: 1); draft.fsrs = on; try again.save(draft, for: 1) }
        XCTAssertNil(again.errorMessage)
        let problems = try again.client.checkDatabase().problems
        print("TESTSAMMLUNG \(name): \(try again.search("", sort: "noteCrt", reverse: false).count) Karten, \(answers) Antworten, \(again.flatDecks.count) Stapel, Prüfung \(problems)")
        let package = target.appending(path: "\(name).colpkg"); try? FileManager.default.removeItem(at: package)
        var export = Anki_ImportExport_ExportCollectionPackageRequest(); export.outPath = package.path; export.includeMedia = false
        try again.client.exportCollectionPackage(export)
    }

    /// Schreibt den Verlauf direkt in die Datei: Die Sammlung ist 400 Tage alt. Liefert die Zahl der Antworten.
    private func history(_ root: URL, _ dice: inout Dice) throws -> Int {
        let file = root.appending(path: "collection.anki2"), db = try SQLiteFile(file, readOnly: false)
        let age = 400, now = Int64(Date.now.timeIntervalSince1970)
        try db.run("update col set crt = crt - \(age * 86_400)")
        let rows = try db.rows("select id, did from cards order by id").map { ($0[0] ?? 0) }
        var stamps = Set<Int64>(), logs: [String] = [], updates: [String] = []
        func log(_ dice: inout Dice, _ card: Int64, daysAgo: Int, ease: Int, ivl: Int, last: Int, type: Int) {
            var stamp = (now - Int64(daysAgo) * 86_400 - Int64(dice.int(3_000...20_000))) * 1000 + Int64(dice.int(0...999))
            while !stamps.insert(stamp).inserted { stamp += 1 }
            logs.append("(\(stamp),\(card),-1,\(ease),\(ivl),\(last),2500,\(dice.int(2_000...25_000)),\(type))")
        }
        for id in rows {
            let roll = dice.int(1...100)
            if roll <= 42 { continue }                                       // neu
            if roll <= 46 {                                                  // heute im Lernschritt
                log(&dice, id, daysAgo: 0, ease: 1, ivl: -60, last: -60, type: 0)
                updates.append("update cards set type=1,queue=1,due=\(now - Int64(dice.int(0...900))),reps=1,left=1002,ivl=0,factor=0 where id=\(id)"); continue
            }
            // Wiederholungskarte mit wachsenden Abständen.
            var reviews: [(gap: Int, ease: Int)] = [(0, 3)], gap = dice.int(1...4), lapses = 0
            for _ in 0..<dice.int(1...7) { let ease = dice.chance(12) ? 1 : dice.chance(15) ? 2 : dice.chance(12) ? 4 : 3; reviews.append((gap, ease)); if ease == 1 { gap = 1; lapses += 1 } else { gap = min(150, max(gap + 1, gap * dice.int(15...26) / 10)) } }
            let overdue = dice.chance(22) ? dice.int(0...12) : -dice.int(0...60), since = max(1, min(gap, gap + overdue))
            var ago = since + reviews.reduce(0) { $0 + $1.gap }
            while ago > age - 5, reviews.count > 2 { ago -= reviews.remove(at: 1).gap }
            var last = 0
            for (i, review) in reviews.enumerated() {
                ago -= review.gap
                let next = i + 1 < reviews.count ? reviews[i + 1].gap : gap
                log(&dice, id, daysAgo: max(1, ago), ease: review.ease, ivl: next, last: last, type: i == 0 ? 0 : 1); last = next
            }
            let due = age - since + gap, suspended = dice.chance(6)
            updates.append("update cards set type=2,queue=\(suspended ? -1 : 2),due=\(due),ivl=\(gap),factor=2500,reps=\(reviews.count),lapses=\(lapses),left=0 where id=\(id)")
        }
        try db.run("begin"); for update in updates { try db.run(update) }
        for start in stride(from: 0, to: logs.count, by: 400) { try db.run("insert into revlog values " + logs[start..<min(start + 400, logs.count)].joined(separator: ",")) }
        try db.run("commit")
        return logs.count
    }
}
#endif
