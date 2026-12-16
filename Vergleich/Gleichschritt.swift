#if os(macOS)
import Foundation
import XCTest

/// Ankis Kern und KartoCore lernen dieselbe Sammlung im selben Moment, über viele nachgestellte Tage.
/// Läuft nur mit TEST_RUNNER_KARTO_SAMMLUNGEN=<Ordner> und TEST_RUNNER_KARTO_TAGE=<Zahl>. Nur hier treffen beide Kerne aufeinander.
final class Gleichschritt: XCTestCase {
    private struct Side { let root: URL; let core: any LearningCore; var place: CollectionPlace { CollectionPlace(root: root) } }
    private var report: [String: [String]] = [:]
    private var checks: [String: Int] = [:]
    private var ties = 0
    /// Was an diesem Tag geschah, um eine Abweichung in der Datei zu erklären.
    private var diary: [String] = []

    private func check(_ what: String, _ a: String, _ b: String, _ context: @autoclosure () -> String) -> Bool {
        checks[what, default: 0] += 1
        if a == b { return true }
        report[what, default: []].append("\(context())\n      Anki:  \(a)\n      Karto: \(b)")
        return false
    }

    func testKlein() throws { try run("klein", perDay: 60) }
    func testMittel() throws { try run("mittel", perDay: 350) }
    func testGross() throws { try run("gross", perDay: 1_000) }

    /// 100.000 Karten aus Testsammlung mit KARTO_NUR=komplex, mit Pausen von bis zu drei Wochen. KARTO_START=<Zahl> würfelt einen anderen Ablauf.
    func testKomplex() throws { try run("komplex", perDay: 1_200, pauses: true) }

    private func run(_ name: String, perDay: Int, pauses: Bool = false) throws {
        let env = ProcessInfo.processInfo.environment
        guard let source = env["KARTO_SAMMLUNGEN"], let days = env["KARTO_TAGE"].flatMap(Int.init) else { throw XCTSkip("Nur auf Wunsch") }
        let base = FileManager.default.temporaryDirectory.appending(path: "karto-gleich-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: base) }
        func side(_ folder: String, _ core: any LearningCore) throws -> Side {
            let root = base.appending(path: folder)
            try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: URL(filePath: source).appending(path: name), to: root)
            return Side(root: root, core: core)
        }
        let anki = try side("anki", AnkiLearningCore(languages: ["en"])), karto = try side("karto", KartoLearningCore())
        var answers = 0, resyncs = 0, dice = env["KARTO_START"].flatMap(UInt64.init) ?? UInt64(days), calendar = 0
        func roll(_ n: Int) -> Int { dice = dice &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int((dice >> 33) % UInt64(n)) }

        for day in 0..<days {
            try anki.core.open(anki.place); try karto.core.open(karto.place)
            diary = []
            let ok = try study(anki.core, karto.core, "\(name) Tag \(day)", perDay, roll, &answers)
            try anki.core.close(); try karto.core.close()
            let same = try compareFiles(anki.root, karto.root, "\(name) Tag \(day)")
            // Jeden dritten Tag neue Einstellungen, für beide gleich.
            let varied = day % 3 == 2
            if varied { try vary(anki, day / 3, roll) }
            if !ok || !same || varied {
                // Mit dem Stand von Anki weiter, damit ein Fehler nicht alle folgenden Tage überdeckt. Sonst arbeitet KartoCore auf seiner eigenen Datei weiter.
                if !ok || !same { resyncs += 1 }
                for file in ["collection.anki2", "collection.anki2-wal", "collection.anki2-shm"] { try? FileManager.default.removeItem(at: karto.root.appending(path: file)) }
                try FileManager.default.copyItem(at: anki.place.file, to: karto.place.file)
            }
            let off = pauses && roll(6) == 0 ? 2 + roll(20) : 1; calendar += off
            for side in [anki, karto] { try nextDay(side.place.file, off) }
        }
        // Ankis Kern prüft beide Dateien. Meldet er bei KartoCore etwas, das er bei sich selbst nicht meldet, ist die Datei nicht in Ordnung.
        func problems(_ side: Side) throws -> String {
            let judge = try AnkiLearningCore(languages: ["en"]); try judge.open(side.place); defer { try? judge.close() }
            let found = try judge.client.checkDatabase().problems
            return found.isEmpty ? "ohne Befund" : found.joined(separator: "; ")
        }
        _ = check("Datenbankprüfung", try problems(anki), try problems(karto), name)
        print("GLEICH \(name): \(days) Lerntage über \(calendar) Tage, \(answers) Antworten, \(resyncs - ties) Tage mit Abweichung, \(ties) Tage wegen Gleichstand neu angesetzt")
        for (what, count) in checks.sorted(by: { $0.key < $1.key }) { print("GLEICH   \(what): \(count - (report[what]?.count ?? 0))/\(count) gleich") }
        for (what, list) in report.sorted(by: { $0.key < $1.key }) { for line in list.prefix(30) { print("ABWEICHUNG \(what): \(line)") } }
        XCTAssertEqual(report.values.reduce(0) { $0 + $1.count }, 0)
    }

    /// Andere Reihenfolgen, Schritte und Limits, mal mit und mal ohne FSRS, dazu ein Auswahlstapel.
    private func vary(_ side: Side, _ round: Int, _ roll: (Int) -> Int) throws {
        let core = side.core
        try core.open(side.place); defer { try? core.close() }
        let decks = try core.tree(at: .now)
        for (i, deck) in [(0, Int64(1))] + decks.filter { !$0.filtered }.prefix(1).enumerated().map({ ($0 + 1, $1.id) }) {
            let list = try core.presets(for: deck)
            guard var preset = list.all.first(where: { $0.config.id == list.current })?.config else { continue }
            let n = round * 2 + i
            preset.config.reviewOrder = .init(rawValue: n % 13)!
            preset.config.newCardGatherPriority = .init(rawValue: n % 6)!
            preset.config.newCardSortOrder = .init(rawValue: (n / 2) % 5)!
            preset.config.newMix = .init(rawValue: n % 3)!; preset.config.interdayLearningMix = .init(rawValue: (n / 3) % 3)!
            preset.config.buryNew = n % 2 == 0; preset.config.buryReviews = n % 3 != 0; preset.config.buryInterdayLearning = n % 4 == 0
            preset.config.learnSteps = [[1, 10], [], [15], [1, 10, 1_440, 2_880], [0.5, 5, 30]][n % 5]; preset.config.relearnSteps = [[10], [], [5, 20], [1_440]][n % 4]
            preset.config.easyDaysPercentages = n % 3 == 1 ? [1, 0.5, 1, 0, 1, 0.5, 1] : []
            preset.config.leechThreshold = n % 2 == 0 ? 3 : 8; preset.config.leechAction = n % 4 < 2 ? .suspend : .tagOnly
            preset.config.hardMultiplier = n % 3 == 0 ? 1 : 1.2; preset.config.maximumReviewInterval = n % 5 == 4 ? 90 : 36_500; preset.config.lapseMultiplier = n % 2 == 0 ? 0 : 0.3
            preset.config.desiredRetention = [0.9, 0.85, 0.94][n % 3]
            try core.savePreset(.init(deck: deck, preset: preset, limits: DeckLimits(new: n % 4 == 1 ? 7 : nil, review: nil, newToday: nil, reviewToday: n % 5 == 2 ? 15 : nil),
                                      newIgnoresReviews: n % 3 == 2, parentLimits: n % 4 == 3, fsrs: round % 3 != 2, children: false, removed: []))
        }
        // Auswahlstapel: fällige und vergessene Karten eines Stapels, Antworten zählen.
        for old in decks where old.filtered { try core.removeDecks([old.id]) }
        // Jede zweite Runde stattdessen eine Übung, deren Antworten nicht zählen.
        if round % 2 == 1, let deck = decks.first(where: { !$0.filtered && $0.total > 20 }) { _ = try core.startExtra(round % 4 == 1 ? .all : .forgot, amount: round % 4 == 1 ? 60 : 30, deck: deck.id) }
        else if let deck = decks.first(where: { !$0.filtered && $0.total > 20 }) { _ = try? core.addSearchDeck(name: "Auswahl \(round)", search: "deck:\"\(deck.name)\" -is:suspended", limit: 25, weakestFirst: round % 2 == 0) }
    }

    /// Dasselbe Zeichen, zwei Schreibweisen: Im Attribut liest der Browser beide gleich.
    private func plain(_ html: String) -> String {
        [("&#x3C;", "&lt;"), ("&#x3E;", "&gt;"), ("&#x22;", "&quot;"), ("&#x26;", "&amp;")].reduce(html) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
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
        let decks = try a.tree(at: now).filter { $0.new + $0.learn + $0.due > 0 }.sorted { ($0.filtered ? 1 : 0, $0.new + $0.learn + $0.due, $0.id) > ($1.filtered ? 1 : 0, $1.new + $1.learn + $1.due, $1.id) }
        for deck in decks where left > 0 {
            // Mal den ganzen Stapel, mal nur ein Kapitel.
            let target = roll(4) == 0 ? deck.children.first { $0.new + $0.due > 0 }?.id ?? deck.id : deck.id
            try a.select(deck: target); try b.select(deck: target)
            var step = 0, trail: [String] = [], late = false
            while left > 0, step < 260 {
                // Ab und zu eine Denkpause, vor allem wenn nur noch Lernkarten übrig sind. Dann zählt, wie beide mit verstrichener Zeit umgehen.
                if roll(late ? 25 : 250) == 0 { Thread.sleep(forTimeInterval: Double(1 + roll(3))) }
                // Nicht über einen Sekundenwechsel hinweg, sonst bekommen beide Kerne verschiedene Uhrzeiten.
                let fraction = Date.now.timeIntervalSince1970.truncatingRemainder(dividingBy: 1)
                if fraction > 0.97 { Thread.sleep(forTimeInterval: 1.002 - fraction) }
                let p = try a.next(), q = try b.next(), place = "\(when) Stapel \(deck.name) Schritt \(step)"
                // Zwei Lernkarten, die in derselben Sekunde fällig sind: Welche zuerst kommt, hängt bei Anki davon ab, wie SQLite die Tabelle durchläuft.
                if let x = p.card?.card, let y = q.card?.card, x.id != y.id, x.queue == 1, y.queue == 1, x.due == y.due, (p.new, p.learn, p.due) == (q.new, q.learn, q.due) { ties += 1; return false }
                let same = check("Nächste Karte", "\(p.new) \(p.learn) \(p.due) \(p.card?.card.id ?? 0)", "\(q.new) \(q.learn) \(q.due) \(q.card?.card.id ?? 0)", place)
                guard same else {
                    let ids = [p.card?.card.id, q.card?.card.id].compactMap { $0 }
                    report["Nächste Karte", default: []].append("  Vorher: \(trail.suffix(6).joined(separator: ", "))\n      \(ids.map { "\((try? a.card($0)).map { "\($0)" } ?? "")" }.joined(separator: "\n      "))"); checks["Nächste Karte", default: 0] += 1
                    return false
                }
                late = p.new == 0 && p.due == 0
                guard let x = p.card, let y = q.card else {
                    _ = check("Abschluss", "\(try a.finished().buried)", "\(try b.finished().buried)", place); break
                }
                // Uhrzeiten dürfen eine Sekunde auseinanderliegen, wenn ein Sekundenwechsel zwischen beide Kerne fiel.
                var theirs = y.card
                if abs(theirs.modified - x.card.modified) <= 1 { theirs.modified = x.card.modified }
                if x.card.queue == 1, theirs.queue == 1, abs(theirs.due - x.card.due) <= 1 { theirs.due = x.card.due }
                _ = check("Kartendaten", "\(x.card)", "\(theirs)", place)
                // Bewusster Unterschied: KartoCore hält den Höchstabstand auch nach „Nochmal“ ein, Ankis Kern nicht immer. Alle anderen Knöpfe müssen gleich sein.
                var capped = false
                if x.intervals != y.intervals, x.intervals.dropFirst() == y.intervals.dropFirst() {
                    let list = try a.presets(for: x.card.homeDeckID == 0 ? x.card.deckID : x.card.homeDeckID)
                    if let most = list.all.first(where: { $0.config.id == list.current })?.config.config.maximumReviewInterval, most < 30, y.intervals.first == "\(most)d" { capped = true; checks["Nochmal über dem Höchstabstand", default: 0] += 1 }
                }
                guard capped || check("Knöpfe", x.intervals.joined(separator: " "), y.intervals.joined(separator: " "), "\(place) Karte \(x.card)") else { return false }
                if step % 5 == 0 {
                    let f = try a.render(card: x.card.id), g = try b.render(card: y.card.id)
                    _ = check("Kartenbild", plain("\(f)"), plain("\(g)"), place)
                }
                switch roll(60) {
                case 0: trail.append("Markieren \(x.card.id)"); try a.flag([x.card.id], step % 8); try b.flag([x.card.id], step % 8)
                case 1: trail.append("Zurückstellen \(x.card.id)"); try a.suspend([x.card.id], .bury); try b.suspend([x.card.id], .bury)
                case 2: trail.append("Aussetzen \(x.card.id)"); try a.suspend([x.card.id], .suspend); try b.suspend([x.card.id], .suspend)
                default:
                    let drawn = [Rating.good, .good, .again, .good, .easy, .hard, .good, .good, .again, .good][roll(10)], rating = capped && drawn == .again ? .good : drawn, at = Date.now, spent = 1_000 + roll(90_000)
                    try a.answer(x, rating, at: at, milliseconds: spent); try b.answer(y, rating, at: at, milliseconds: spent)
                    answers += 1; left -= 1; trail.append("\(rating) \(x.card.id) Art \(x.card.queue)")
                    if roll(25) == 0 { trail.append("zurück"); try a.undo(); try b.undo(); if roll(3) == 0 { trail.append("wieder"); try a.redo(); try b.redo() } }
                }
                step += 1
            }
            diary.append("Stapel \(deck.name)"); diary += trail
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
            for (u, v) in zip(p, q) where u != v { let id = String(u.prefix { $0 != " " }); same = check(what, u, v, when + " " + diary.enumerated().filter { $1.contains(id) || $1.hasPrefix("Stapel") || $0 > 0 && diary[$0 - 1].contains(id) }.map(\.1).joined(separator: ", ")) && same }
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

    /// Schiebt die Sammlung um ganze Tage zurück, für beide Kerne gleich.
    private func nextDay(_ file: URL, _ days: Int) throws {
        let s = days * 86_400
        let db = try SQLiteFile(file, readOnly: false)
        for sql in ["update col set crt = crt - \(s)", "update cards set due = due - \(s) where due > 1000000000", "update cards set odue = odue - \(s) where odue > 1000000000",
                    "update cards set data = json_set(data, '$.lrt', json_extract(data, '$.lrt') - \(s)) where data like '%\"lrt\"%'",
                    "update revlog set id = -(id - \(s)000)", "update revlog set id = -id", "pragma wal_checkpoint(truncate)"] { try db.run(sql) }
    }
}
#endif
