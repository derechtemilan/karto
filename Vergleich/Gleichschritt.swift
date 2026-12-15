#if os(macOS)
import Foundation
import XCTest

/// Ankis Kern und KartoCore lernen dieselbe Sammlung im selben Moment, über viele nachgestellte Tage.
/// Läuft nur mit TEST_RUNNER_KARTO_SAMMLUNGEN=<Ordner> und TEST_RUNNER_KARTO_TAGE=<Zahl>. Nur hier treffen beide Kerne aufeinander.
final class Gleichschritt: XCTestCase {
    private struct Side { let root: URL; let core: any LearningCore; var place: CollectionPlace { CollectionPlace(root: root) } }
    private var report: [String: [String]] = [:]
    private var checks: [String: Int] = [:]

    private func check(_ what: String, _ a: String, _ b: String, _ context: @autoclosure () -> String) -> Bool {
        checks[what, default: 0] += 1
        if a == b { return true }
        report[what, default: []].append("\(context())\n      Anki:  \(a)\n      Karto: \(b)")
        return false
    }

    func testKlein() throws { try run("klein", perDay: 60) }
    func testMittel() throws { try run("mittel", perDay: 350) }
    func testGross() throws { try run("gross", perDay: 1_000) }

    private func run(_ name: String, perDay: Int) throws {
        let env = ProcessInfo.processInfo.environment
        guard let source = env["KARTO_SAMMLUNGEN"], let days = env["KARTO_TAGE"].flatMap(Int.init) else { throw XCTSkip("Nur auf Wunsch") }
        let base = FileManager.default.temporaryDirectory.appending(path: "karto-gleich-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: base) }
        func side(_ folder: String, _ core: any LearningCore) throws -> Side {
            let root = base.appending(path: folder)
            try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: URL(filePath: source).appending(path: name), to: root)
            return Side(root: root, core: core)
        }
        let anki = try side("anki", AnkiLearningCore(languages: ["en"])), karto = try side("karto", KartoLearningCore(languages: ["en"]))
        var answers = 0, resyncs = 0, dice = UInt64(days)
        func roll(_ n: Int) -> Int { dice = dice &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int((dice >> 33) % UInt64(n)) }

        for day in 0..<days {
            try anki.core.open(anki.place); try karto.core.open(karto.place)
            let ok = try study(anki.core, karto.core, "\(name) Tag \(day)", perDay, roll, &answers)
            try anki.core.close(); try karto.core.close()
            let same = try compareFiles(anki.root, karto.root, "\(name) Tag \(day)")
            if !ok || !same {
                // Mit dem Stand von Anki weiter, damit ein Fehler nicht alle folgenden Tage überdeckt.
                resyncs += 1
                for file in ["collection.anki2", "collection.anki2-wal", "collection.anki2-shm"] { try? FileManager.default.removeItem(at: karto.root.appending(path: file)) }
                try FileManager.default.copyItem(at: anki.place.file, to: karto.place.file)
            }
            for side in [anki, karto] { try nextDay(side.place.file) }
        }
        // Ankis Kern prüft die Datei, die KartoCore geschrieben hat.
        let judge = try AnkiLearningCore(languages: ["en"]); try judge.open(karto.place)
        let problems = try judge.client.checkDatabase().problems; try judge.close()
        print("GLEICH \(name): \(days) Tage, \(answers) Antworten, \(resyncs) Tage mit Abweichung, Datenbankprüfung: \(problems.isEmpty ? "ohne Fehler" : problems.joined(separator: "; "))")
        for (what, count) in checks.sorted(by: { $0.key < $1.key }) { print("GLEICH   \(what): \(count - (report[what]?.count ?? 0))/\(count) gleich") }
        for (what, list) in report.sorted(by: { $0.key < $1.key }) { for line in list.prefix(6) { print("ABWEICHUNG \(what): \(line)") } }
        XCTAssertEqual(report.values.reduce(0) { $0 + $1.count }, 0)
    }

    private func describe(_ nodes: [DeckNode], _ path: String = "") -> [String] {
        nodes.flatMap { ["\(path)\($0.name) \($0.new) \($0.learn) \($0.due) \($0.total)"] + describe($0.children, path + $0.name + "::") }
    }

    private func study(_ a: any LearningCore, _ b: any LearningCore, _ when: String, _ limit: Int, _ roll: (Int) -> Int, _ answers: inout Int) throws -> Bool {
        let now = Date.now
        func trees(_ what: String, _ context: String) throws -> Bool {
            var same = true
            let at = Date.now, x = describe(try a.tree(at: at)), y = describe(try b.tree(at: at))
            if x.count != y.count { return check(what, "\(x.count) Stapel", "\(y.count) Stapel", context) }
            for (p, q) in zip(x, y) where p != q { same = check(what, p, q, context) && same }
            checks[what, default: 0] += x.count
            return same
        }
        let t1 = try a.today(), t2 = try b.today()
        guard check("Lerntag", "\(t1.number) \(t1.next)", "\(t2.number) \(t2.next)", when), try trees("Stapelzahlen", when + " vorher") else { return false }
        for offset in [1, 7] { _ = check("Zahlen für später", describe(try a.tree(at: now.addingTimeInterval(Double(offset) * 86_400))).joined(separator: "|"), describe(try b.tree(at: now.addingTimeInterval(Double(offset) * 86_400))).joined(separator: "|"), "\(when) +\(offset)") }

        var left = limit
        let decks = try a.tree(at: now).filter { $0.new + $0.learn + $0.due > 0 }.sorted { ($0.new + $0.learn + $0.due, $0.id) > ($1.new + $1.learn + $1.due, $1.id) }
        for deck in decks where left > 0 {
            // Mal den ganzen Stapel, mal nur ein Kapitel.
            let target = roll(4) == 0 ? deck.children.first { $0.new + $0.due > 0 }?.id ?? deck.id : deck.id
            try a.select(deck: target); try b.select(deck: target)
            var step = 0
            while left > 0, step < 260 {
                let p = try a.next(), q = try b.next(), place = "\(when) Stapel \(deck.name) Schritt \(step)"
                let same = check("Nächste Karte", "\(p.new) \(p.learn) \(p.due) \(p.card?.card.id ?? 0)", "\(q.new) \(q.learn) \(q.due) \(q.card?.card.id ?? 0)", place)
                guard same else { return false }
                guard let x = p.card, let y = q.card else {
                    _ = check("Abschluss", "\(try a.finished().buried)", "\(try b.finished().buried)", place); break
                }
                _ = check("Kartendaten", "\(x.card)", "\(y.card)", place)
                guard check("Knöpfe", x.intervals.joined(separator: " "), y.intervals.joined(separator: " "), "\(place) Karte \(x.card)") else { return false }
                if step % 5 == 0 {
                    let f = try a.render(card: x.card.id), g = try b.render(card: y.card.id)
                    _ = check("Kartenbild", "\(f)", "\(g)", place)
                }
                switch roll(60) {
                case 0: try a.flag([x.card.id], step % 8); try b.flag([x.card.id], step % 8)
                case 1: try a.suspend([x.card.id], .bury); try b.suspend([x.card.id], .bury)
                case 2: try a.suspend([x.card.id], .suspend); try b.suspend([x.card.id], .suspend)
                default:
                    let rating = [Rating.good, .good, .again, .good, .easy, .hard, .good, .good, .again, .good][roll(10)], at = Date.now, spent = 1_000 + roll(90_000)
                    try a.answer(x, rating, at: at, milliseconds: spent); try b.answer(y, rating, at: at, milliseconds: spent)
                    answers += 1; left -= 1
                    if roll(25) == 0 { try a.undo(); try b.undo(); if roll(3) == 0 { try a.redo(); try b.redo() } }
                }
                step += 1
            }
            if roll(5) == 0 { try a.unbury(deck: deck.id); try b.unbury(deck: deck.id) }
            guard try trees("Stapelzahlen", "\(when) nach \(deck.name)") else { return false }
        }
        return true
    }

    /// Alles, was in der Datei steht, außer Änderungszeiten. Uhrzeiten dürfen zwei Sekunden auseinanderliegen, so lange braucht ein Schritt höchstens.
    private func compareFiles(_ a: URL, _ b: URL, _ when: String) throws -> Bool {
        let x = try SQLiteFile(a.appending(path: "collection.anki2"), readOnly: true), y = try SQLiteFile(b.appending(path: "collection.anki2"), readOnly: true)
        var same = true
        func table(_ what: String, _ sql: String, clock: String? = nil) throws {
            let p = try x.text(sql).map { $0[0] ?? "" }, q = try y.text(sql).map { $0[0] ?? "" }
            checks[what, default: 0] += p.count
            if p.count != q.count { same = check(what, "\(p.count) Zeilen", "\(q.count) Zeilen", when) && same; return }
            for (u, v) in zip(p, q) where u != v { same = check(what, u, v, when) && same }
            guard let clock else { return }
            for (u, v) in zip(try x.rows(clock), try y.rows(clock)) where abs((u[0] ?? 0) - (v[0] ?? 0)) > 2 { same = check(what + " (Uhrzeit)", "\(u)", "\(v)", when) && same }
        }
        try table("Karten in der Datei", "select id||' d'||did||' t'||type||' q'||queue||' '||(case when queue=1 then 'uhr' else due end)||' i'||ivl||' f'||factor||' r'||reps||' l'||lapses||' '||left||' '||odue||' '||odid||' '||flags||' u'||(usn=-1)||' '||coalesce(json_extract(nullif(data,''),'$.s'),'-')||' '||coalesce(json_extract(nullif(data,''),'$.d'),'-')||' '||coalesce(json_extract(nullif(data,''),'$.dr'),'-')||' '||coalesce(json_extract(nullif(data,''),'$.decay'),'-')||' '||coalesce(json_extract(nullif(data,''),'$.pos'),'-') from cards order by id",
                  clock: "select due from cards where queue=1 order by id")
        try table("Antworten in der Datei", "select id||' '||cid||' '||ease||' '||ivl||' '||lastIvl||' '||factor||' '||time||' '||type||' '||usn from revlog order by id")
        try table("Notizen in der Datei", "select id||' '||tags||' '||flds||' u'||(usn=-1) from notes order by id")
        try table("Stapel in der Datei", "select id||' '||hex(common)||' '||hex(kind) from decks order by id")
        return same
    }

    /// Schiebt die Sammlung um einen Tag zurück, für beide Kerne gleich.
    private func nextDay(_ file: URL) throws {
        let db = try SQLiteFile(file, readOnly: false)
        for sql in ["update col set crt = crt - 86400", "update cards set due = due - 86400 where due > 1000000000", "update cards set odue = odue - 86400 where odue > 1000000000",
                    "update cards set data = json_set(data, '$.lrt', json_extract(data, '$.lrt') - 86400) where data like '%\"lrt\"%'",
                    "update revlog set id = -(id - 86400000)", "update revlog set id = -id", "pragma wal_checkpoint(truncate)"] { try db.run(sql) }
    }
}
#endif
