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
        let only = ProcessInfo.processInfo.environment["KARTO_NUR"]
        if only == "komplex" { return try buildComplex(into: URL(filePath: target), cards: 100_000) }
        for (name, cards, decks) in [("klein", 300, 6), ("mittel", 4_000, 24), ("gross", 50_000, 200)] where only == nil || only == name {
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
            else { draft.preset = try XCTUnwrap(library.presets(for: id).all.first { $0.config.name == "Streng" }).config }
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

    /// Wie eine über Jahre gewachsene Sammlung: tiefe Stapel, zwölf Profile, Notizen mit bis zu acht Karten, fremde Schriften, Formeln,
    /// Markierungen, ausgesetzte Karten, ein Rückstand von Tausenden und fünf Jahre Verlauf.
    private func buildComplex(into target: URL, cards wanted: Int) throws {
        let root = target.appending(path: "komplex"); try? FileManager.default.removeItem(at: root)
        let library = try Library(root: root), client = library.client
        var dice = Dice(state: 4_711)
        let types = try client.getNotetypeNames().entries.sorted { $0.id < $1.id }.map { entry in var id = Anki_Notetypes_NotetypeId(); id.ntid = entry.id; return try client.getNotetype(id) }
        let basic = try XCTUnwrap(types.first { $0.templates.count == 1 && $0.config.kind == .normal }), both = try XCTUnwrap(types.first { $0.templates.count == 2 }), cloze = try XCTUnwrap(types.first { $0.config.kind == .cloze })
        // Eigener Notiztyp mit sechs Feldern und sechs Karten je Notiz, manche nur unter einer Bedingung.
        var wide = basic; wide.id = 0; wide.name = "Vokabel breit"
        let field = basic.fields[0], template = basic.templates[0]
        wide.fields = ["Wort", "Lesung", "Bedeutung", "Beispiel", "Bild", "Notiz"].enumerated().map { i, name in var f = field; f.name = name; f.ord.val = UInt32(i); return f }
        wide.templates = (0..<6).map { i in
            var t = template, names = ["Wort", "Lesung", "Bedeutung", "Beispiel", "Bild", "Notiz"]; t.name = "Karte \(i + 1)"; t.ord.val = UInt32(i)
            let ask = names.remove(at: i)
            t.config.qFormat = i == 3 ? "{{#Beispiel}}<i>{{Beispiel}}</i>{{/Beispiel}}" : i == 1 ? "{{furigana:Lesung}} {{Tags}}" : "{{\(ask)}}"
            t.config.aFormat = "{{FrontSide}}<hr id=answer>" + names.map { "{{#\($0)}}<div class=\"f\">{{\($0)}}</div>{{/\($0)}}" }.joined()
            return t
        }
        wide.id = try client.addNotetype(wide).id

        // Bis zu fünf Ebenen tief, sehr ungleich gefüllt.
        var paths = [String](), ids = [Int64]()
        for i in 0..<600 {
            let parent = i < 25 ? nil : paths[dice.int(0...(min(i, 300) - 1))], name = ["Kapitel", "解剖学", "Übung & Praxis", "الفصل", "🫀 Herz", "Teil \"B\"", "a_b*c"][dice.int(0...6)] + " \(i)"
            let path = parent.flatMap { $0.components(separatedBy: "::").count < 5 ? "\($0)::\(name)" : nil } ?? name
            var deck = try client.newDeck(); deck.name = path; paths.append(path); ids.append(try client.addDeck(deck).id)
        }
        let texts = ["Leber und Niere", "東京[とうきょう]は日本の首都です", "ما هي عاصمة ألمانيا؟", "Ünïcödé ß ẞ é e\u{301}", "\\(\\int_0^1 x^2\\,dx = \\frac13\\)", "👩‍⚕️🧠 <b>fett</b> &amp; <i>kursiv</i>", "Zeile eins<br>Zeile zwei<div>Block</div>", "<img src=\"bild 1.png\"> [sound:ton ü.mp3]", String(repeating: "Ein langer Absatz, wie er aus einem Skript kopiert wird. ", count: 25)]
        var made = 0, n = 0
        while made < wanted {
            var batch = Anki_Notes_AddNotesRequest()
            while batch.requests.count < 4_000, made < wanted {
                let kind = dice.int(1...100), type = kind <= 45 ? basic : kind <= 55 ? both : kind <= 85 ? cloze : wide
                var key = Anki_Notetypes_NotetypeId(); key.ntid = type.id
                // Ein Zehntel der Stapel enthält zwei Drittel der Karten.
                let deck = dice.chance(66) ? dice.int(0...59) : dice.int(0...599)
                var request = Anki_Notes_AddNoteRequest(); request.note = try client.newNote(key); request.deckID = ids[deck]
                let text = texts[dice.int(0...(texts.count - 1))]
                if type.id == cloze.id {
                    let gaps = dice.int(1...8); made += gaps
                    request.note.fields[0] = "\(n): " + (1...gaps).map { "{{c\($0)::\($0 % 3 == 0 ? "außen {{c\($0)::innen}}" : "Lücke \($0)")\($0 % 2 == 0 ? "::Hinweis" : "")}}" }.joined(separator: ", ") + " " + text
                } else if type.id == wide.id {
                    let full = dice.chance(60); made += full ? 6 : 3
                    request.note.fields = ["Wort \(n)", "言葉[ことば] \(n)", text, full ? "Beispiel \(n)" : "", full ? "<img src=\"b\(n % 50).png\">" : "", full ? "Notiz" : ""]
                } else { request.note.fields[0] = "Frage \(n) \(text)"; request.note.fields[1] = text; made += type.id == both.id ? 2 : 1 }
                request.note.tags = (0..<dice.int(0...4)).map { _ in ["prüfung::2026", "Wichtig", "später", "fach::bio::zelle", "日本語", "x_y"][dice.int(0...5)] + (dice.chance(30) ? "::\(dice.int(1...40))" : "") }
                batch.requests.append(request); n += 1
            }
            _ = try client.addNotes(batch)
        }
        library.reload()
        // Elf weitere Profile mit sehr verschiedenen Regeln, quer über den Baum verteilt.
        var presets = [Int64: Int64]()
        for (i, id) in ids.enumerated() where i % 4 == 0 {
            let k = Int64(i / 4 % 11) + 1
            var draft = try library.presetDraft(for: id)
            if let known = presets[k] { draft.preset = try XCTUnwrap(library.presets(for: id).all.first { $0.config.id == known }).config }
            else {
                let j = Int(k)
                draft.preset.id = 0; draft.preset.name = "Profil \(j)"
                draft.config.newPerDay = [0, 5, 20, 100, 9_999][j % 5]; draft.config.reviewsPerDay = [30, 200, 9_999][j % 3]
                draft.config.learnSteps = [[1, 10], [], [0.5, 5, 30, 240], [1, 1_440, 4_320], [20]][j % 5]; draft.config.relearnSteps = [[10], [], [1, 1_440]][j % 3]
                draft.config.desiredRetention = [0.7, 0.8, 0.9, 0.95, 0.97][j % 5]; draft.config.maximumReviewInterval = [36_500, 21, 365][j % 3]
                draft.config.reviewOrder = .init(rawValue: j % 13)!; draft.config.newCardGatherPriority = .init(rawValue: j % 6)!; draft.config.newCardSortOrder = .init(rawValue: j % 5)!
                draft.config.newMix = .init(rawValue: j % 3)!; draft.config.interdayLearningMix = .init(rawValue: j / 3 % 3)!
                draft.config.buryNew = j % 2 == 0; draft.config.buryReviews = j % 3 == 0; draft.config.buryInterdayLearning = j % 4 == 0
                draft.config.leechThreshold = [1, 4, 8][j % 3]; draft.config.leechAction = j % 2 == 0 ? .suspend : .tagOnly
                draft.config.easyDaysPercentages = j % 3 == 2 ? [0, 1, 0.5, 1, 1, 0.5, 0] : []
            }
            try library.save(draft, for: id)
            if presets[k] == nil { presets[k] = try library.presetDraft(for: id).preset.id }
        }
        XCTAssertNil(library.errorMessage)
        library.close()
        let answers = try history(root, &dice, age: 1_825, most: 24)
        // Rückstand, Markierungen, zurückgestellte Karten, mehrtägige Lernschritte, viele Fehler und sehr lange Abstände.
        // Die Datei muss danach zu sein, sonst öffnet der Kern sie nicht.
        func adjust() throws { let db = try SQLiteFile(root.appending(path: "collection.anki2"), readOnly: false); for sql in ["update cards set due = due - (id % 400) where type=2 and id % 5 = 0", "update cards set flags = id % 8 where id % 9 = 0", "update cards set queue=-3 where queue=2 and id % 37 = 0", "update cards set queue=-2 where queue=2 and id % 41 = 0",
                    "update cards set type=3, queue=3, left=1001, due=1825 - (id % 4) where queue=2 and id % 53 = 0", "update cards set lapses = lapses + id % 12 where type=2 and id % 11 = 0", "update cards set queue=-1 where type=0 and id % 23 = 0"] { try db.run(sql) } }
        try adjust()
        let again = try Library(root: root)
        for on in [false, true] { var draft = try again.presetDraft(for: 1); draft.fsrs = on; try again.save(draft, for: 1) }
        XCTAssertNil(again.errorMessage)
        let problems = try again.client.checkDatabase().problems
        print("TESTSAMMLUNG komplex: \(try again.search("", sort: "noteCrt", reverse: false).count) Karten aus \(n) Notizen, \(answers) Antworten, \(again.flatDecks.count) Stapel, \(presets.count + 1) Profile, Prüfung \(problems)")
        again.close()
    }

    /// Schreibt den Verlauf direkt in die Datei: Die Sammlung ist 400 Tage alt. Liefert die Zahl der Antworten.
    private func history(_ root: URL, _ dice: inout Dice, age: Int = 400, most: Int = 7) throws -> Int {
        let file = root.appending(path: "collection.anki2"), db = try SQLiteFile(file, readOnly: false)
        let now = Int64(Date.now.timeIntervalSince1970)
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
            for _ in 0..<dice.int(1...most) { let ease = dice.chance(12) ? 1 : dice.chance(15) ? 2 : dice.chance(12) ? 4 : 3; reviews.append((gap, ease)); if ease == 1 { gap = 1; lapses += 1 } else { gap = min(age == 400 ? 150 : 900, max(gap + 1, gap * dice.int(15...26) / 10)) } }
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
