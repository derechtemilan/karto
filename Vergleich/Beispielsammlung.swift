#if os(macOS)
import AnkiCore
import Foundation
import XCTest

/// Erfundene Sammlung für die Bilder im App Store, auf Deutsch und Englisch. Läuft nur mit TEST_RUNNER_KARTO_BEISPIEL=<Zielordner>.
/// Nie mit echten Karten aufnehmen.
@MainActor
final class Beispielsammlung: XCTestCase {
    private typealias Card = (String, String)
    private struct Subject { let name: String, new: Int, learn: Int, due: Int, cards: [Card] }

    private let german = [
        Subject(name: "Mikroökonomie", new: 24, learn: 2, due: 9, cards: [
            ("Wie ist die Preiselastizität der Nachfrage definiert?", "\\(\\varepsilon = \\dfrac{\\Delta x / x}{\\Delta p / p}\\)"), ("Was sagt das Gesetz der Nachfrage?", "Steigt der Preis, sinkt die nachgefragte Menge"), ("Wann maximiert ein Unternehmen seinen Gewinn?", "Wenn Grenzerlös gleich Grenzkosten ist"),
            ("Was sind Opportunitätskosten?", "Der Wert der besten Alternative, auf die man verzichtet"), ("Was ist ein öffentliches Gut?", "Nicht ausschließbar und nicht rivalisierend")]),
        Subject(name: "Spanisch B1", new: 5, learn: 1, due: 12, cards: [("aprovechar", "nutzen, ausnutzen"), ("sin embargo", "trotzdem, jedoch"), ("el alquiler", "die Miete"), ("echar de menos", "vermissen")]),
        Subject(name: "Statistik", new: 3, learn: 0, due: 8, cards: [("Varianz einer Stichprobe", "\\(s^2 = \\frac{1}{n-1}\\sum (x_i-\\bar x)^2\\)"), ("Was ist der Median?", "Der mittlere Wert einer sortierten Reihe")]),
        Subject(name: "Handelsrecht", new: 2, learn: 0, due: 5, cards: [("Wer ist Kaufmann nach § 1 HGB?", "Wer ein Handelsgewerbe betreibt")]),
    ]
    private let english = [
        Subject(name: "Microeconomics", new: 24, learn: 2, due: 9, cards: [
            ("How is the price elasticity of demand defined?", "\\(\\varepsilon = \\dfrac{\\Delta x / x}{\\Delta p / p}\\)"), ("What does the law of demand say?", "When the price rises, the quantity demanded falls"), ("When does a firm maximize its profit?", "When marginal revenue equals marginal cost"),
            ("What are opportunity costs?", "The value of the best alternative you give up"), ("What is a public good?", "Non-excludable and non-rivalrous")]),
        Subject(name: "Spanish B1", new: 5, learn: 1, due: 12, cards: [("aprovechar", "to make use of"), ("sin embargo", "however"), ("el alquiler", "the rent"), ("echar de menos", "to miss someone")]),
        Subject(name: "Statistics", new: 3, learn: 0, due: 8, cards: [("Sample variance", "\\(s^2 = \\frac{1}{n-1}\\sum (x_i-\\bar x)^2\\)"), ("What is the median?", "The middle value of a sorted series")]),
        Subject(name: "Business Law", new: 2, learn: 0, due: 5, cards: [("What makes a contract binding?", "Offer, acceptance and consideration")]),
    ]

    func testBuild() throws {
        guard let target = ProcessInfo.processInfo.environment["KARTO_BEISPIEL"] else { throw XCTSkip("Nur auf Wunsch") }
        for (name, subjects) in [("de", german), ("en", english)] { try build(subjects, at: URL(filePath: target).appending(path: name)) }
    }

    private func build(_ subjects: [Subject], at root: URL) throws {
        try? FileManager.default.removeItem(at: root)
        var dice: UInt64 = 11
        func roll(_ n: Int) -> Int { dice = dice &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int((dice >> 33) % UInt64(n)) }
        let library = try Library(root: root), age = 220
        var updates: [String] = [], old: [Int64] = [], shown: [Int64] = [], exam: Int64 = 0
        let now = Int64(Date.now.timeIntervalSince1970)
        for (i, subject) in subjects.enumerated() {
            let deck = try library.core.addDeck(path: subject.name), total = subject.new + subject.learn + subject.due + 40
            if i == 0 { exam = deck }
            // Die ausgeschriebenen Karten sind zuerst fällig, der Rest füllt nur die Zahlen.
            let cards = (0..<total).map { n in n < subject.cards.count ? [subject.cards[n].0, subject.cards[n].1] : ["\(subject.name) \(n)", "\(n)"] }
            try library.core.addPlainNotes(cards, deck: deck)
            let ids = try library.core.search("deck:" + quoted(subject.name), sort: "noteCrt", reverse: false)
            for (n, id) in ids.enumerated() {
                if n < subject.due { updates.append("update cards set type=2,queue=2,due=\(n < subject.cards.count ? age - 9 + n : age - roll(3)),ivl=\(8 + roll(20)),factor=2500,reps=5,left=0 where id=\(id)"); if n < subject.cards.count { shown.append(id) } else { old.append(id) } }
                else if n < subject.due + subject.learn { updates.append("update cards set type=1,queue=1,due=\(now + 900),reps=1,left=1001,ivl=0,factor=0 where id=\(id)") }
                else if n >= subject.due + subject.learn + subject.new { updates.append("update cards set type=2,queue=2,due=\(age + 1 + roll(45)),ivl=\(10 + roll(60)),factor=2500,reps=6,left=0 where id=\(id)"); old.append(id) }
            }
        }
        library.close()
        var logs: [String] = [], stamps = Set<Int64>()
        // Die gezeigten Karten haben einen gewöhnlichen Verlauf, damit auch die Abstände auf den Knöpfen stimmen.
        for (i, id) in shown.enumerated() {
            for (step, ago) in [29, 27, 21, 10].enumerated() {
                logs.append("(\((now - Int64(ago) * 86_400 - 900) * 1000 + Int64(i * 10 + step)),\(id),-1,3,\([2, 6, 11, 10][step]),\([0, 2, 6, 11][step]),2500,\(6_000 + roll(5_000)),\(step == 0 ? 0 : 1))")
            }
        }
        for ago in 0..<age - 5 {
            // In den letzten 27 Tagen jeden Tag, davor mit Lücken.
            guard ago < 27 || roll(6) != 0 else { continue }
            for _ in 0..<(8 + roll(ago < 40 ? 42 : 30)) {
                var stamp = (now - Int64(ago) * 86_400 - Int64(600 + roll(5_000))) * 1000 + Int64(roll(1_000))
                while !stamps.insert(stamp).inserted { stamp += 1 }
                let kind = roll(10), ease = kind == 0 ? 1 : kind == 1 ? 2 : kind == 2 ? 4 : 3, type = roll(8) == 0 ? 0 : ease == 1 ? 2 : 1
                logs.append("(\(stamp),\(old[roll(old.count)]),-1,\(ease),\(5 + roll(30)),\(3 + roll(9)),2500,\(4_000 + roll(9_000)),\(type))")
            }
        }
        func write() throws {
            let db = try SQLiteFile(root.appending(path: "collection.anki2"), readOnly: false)
            try db.run("update col set crt = crt - \(age * 86_400)")
            for update in updates { try db.run(update) }
            for start in stride(from: 0, to: logs.count, by: 400) { try db.run("insert into revlog values " + logs[start..<min(start + 400, logs.count)].joined(separator: ",")) }
        }
        try write()
        let again = try Library(root: root)
        for on in [false, true] { var draft = try again.presetDraft(for: 1); draft.fsrs = on; try again.save(draft, for: 1) }
        again.setExam(Exam(deck: exam, date: Calendar.current.date(byAdding: .day, value: 12, to: .now)!))
        XCTAssertNil(again.errorMessage)
        print("BEISPIEL \(root.lastPathComponent): " + again.decks.map { "\($0.path) \($0.new)/\($0.learn)/\($0.due)" }.joined(separator: ", ") + ", \(logs.count) Antworten")
        again.close()
    }
}
#endif
