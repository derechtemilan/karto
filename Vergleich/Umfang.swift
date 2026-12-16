#if os(macOS)
import AnkiCore
import Foundation
import XCTest

/// Alles außer dem Lernen selbst: dieselbe Änderung, dieselbe Suche, dieselbe Datei mit beiden Kernen.
/// Läuft nur mit TEST_RUNNER_KARTO_SAMMLUNGEN=<Ordner>. Runden mit TEST_RUNNER_KARTO_RUNDEN=<Zahl>.
final class Umfang: XCTestCase {
    final class Side {
        let root: URL, core: any EditingCore
        var place: CollectionPlace { CollectionPlace(root: root) }
        init(_ root: URL, _ core: any EditingCore) { self.root = root; self.core = core }
    }
    var report: [String: [String]] = [:], checks: [String: Int] = [:], base = FileManager.default.temporaryDirectory
    var env: [String: String] { ProcessInfo.processInfo.environment }
    /// KARTO_NAMEN=komplex nimmt statt der üblichen Sammlungen eine andere.
    func names(_ usual: String...) -> [String] { env["KARTO_NAMEN"]?.components(separatedBy: ",") ?? usual }

    override func setUpWithError() throws {
        guard env["KARTO_SAMMLUNGEN"] != nil else { throw XCTSkip("Nur auf Wunsch") }
        report = [:]; checks = [:]
        base = FileManager.default.temporaryDirectory.appending(path: "karto-umfang-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws {
        for (what, count) in checks.sorted(by: { $0.key < $1.key }) { print("UMFANG   \(what): \(count - (report[what]?.count ?? 0))/\(count) gleich") }
        for (what, list) in report.sorted(by: { $0.key < $1.key }) { for line in list.prefix(what.hasPrefix("Such") || what == "Kartenbild" || what == "Ergebnis" ? 30 : 8) { print("ABWEICHUNG \(what): \(line)") } }
        let wrong = report.values.reduce(0) { $0 + $1.count }
        if !checks.isEmpty { print("UMFANG \(name): \(checks.values.reduce(0, +)) Vergleiche, \(wrong) Abweichungen") }
        XCTAssertEqual(wrong, 0)
        try? FileManager.default.removeItem(at: base)
    }
    @discardableResult
    func check(_ what: String, _ a: String, _ b: String, _ context: @autoclosure () -> String) -> Bool {
        checks[what, default: 0] += 1
        if a == b { return true }
        report[what, default: []].append("\(context())\n      Anki:  \(a.prefix(700))\n      Karto: \(b.prefix(700))"); return false
    }
    func same(_ a: [String: [String]], _ b: [String: [String]], _ context: String) {
        for (what, x) in a {
            let y = b[what] ?? []
            checks["Datei: " + what, default: 0] += max(x.count, y.count)
            if x == y { continue }
            let left = Set(x), right = Set(y); var p = x.filter { !right.contains($0) }, q = y.filter { !left.contains($0) }
            if p.count == q.count, !p.isEmpty {
                let real = p.indices.filter { !Dateivergleich.onlyRounding(p[$0], q[$0]) }
                checks["Datei: " + what + ", nur letzte Stelle anders", default: 0] += p.count - real.count
                if real.isEmpty { continue }
                p = real.map { p[$0] }; q = real.map { q[$0] }
            }
            if p.isEmpty, q.isEmpty { report["Datei: " + what, default: []].append("\(context): andere Reihenfolge oder Anzahl, \(x.count) gegen \(y.count)"); continue }
            for i in 0..<min(6, max(p.count, q.count)) { report["Datei: " + what, default: []].append("\(context) (\(p.count)/\(q.count))\n      Anki:  \((p[safe: i] ?? "fehlt").prefix(900))\n      Karto: \((q[safe: i] ?? "fehlt").prefix(900))") }
        }
    }
    func pair(_ name: String) throws -> (Side, Side) {
        func side(_ folder: String, _ core: any EditingCore) throws -> Side {
            let root = base.appending(path: folder + "-\(UUID().uuidString.prefix(4))")
            try FileManager.default.copyItem(at: URL(filePath: env["KARTO_SAMMLUNGEN"]!).appending(path: name), to: root)
            try FileManager.default.createDirectory(at: root.appending(path: "collection.media"), withIntermediateDirectories: true)
            return Side(root, core)
        }
        // KARTO_SELBST vergleicht Anki mit sich selbst und prüft damit den Vergleich.
        return (try side("anki", AnkiLearningCore(languages: ["en"])), try side("karto", env["KARTO_SELBST"] == nil ? { let core = KartoLearningCore(); core.sessionName = "Custom Study Session"; return core }() : AnkiLearningCore(languages: ["en"])))
    }
    /// Beide Änderungen in derselben Sekunde, sonst unterscheiden sich Zeiten.
    func settle() { let f = Date.now.timeIntervalSince1970.truncatingRemainder(dividingBy: 1); if f > 0.9 { Thread.sleep(forTimeInterval: 1.003 - f) } }
    func result<T>(_ work: () throws -> T) -> (T?, String) { do { return (try work(), "geht") } catch { return (nil, "Fehler") } }

    // MARK: Änderungen

    func testAendern() throws {
        let rounds = env["KARTO_RUNDEN"].flatMap(Int.init) ?? 60
        for name in names("klein", "mittel") {
            let (a, b) = try pair(name)
            var dice = UInt64(rounds + name.count)
            func roll(_ n: Int) -> Int { dice = dice &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int((dice >> 33) % UInt64(max(1, n))) }
            func pick<T>(_ list: [T]) -> T? { list.isEmpty ? nil : list[roll(list.count)] }
            var start = Int64(Date.now.timeIntervalSince1970 * 1000)
            try a.core.open(a.place); try b.core.open(b.place)
            for round in 0..<rounds {
                let paths = try a.core.deckPaths().sorted(), cards = try a.core.search("deck:*", sort: "noteCrt", reverse: false).sorted(), day = try a.core.today().number
                // Neue Stapel tragen in beiden Sammlungen andere Kennungen, deshalb läuft alles über den Pfad.
                let some = Array(Set((0..<(1 + roll(30))).compactMap { _ in pick(cards) })).sorted(), path = pick(paths)!, other = pick(paths)!, kind = roll(24)
                var label = "", random = false, drawn = false
                func both(_ text: String, _ work: (any LearningCore) throws -> String) {
                    label = "\(name) Runde \(round): \(text)"; settle()
                    let (x, xe) = result { try work(a.core) }, (y, ye) = result { try work(b.core) }
                    check("Ergebnis", x ?? xe, y ?? ye, label)
                }
                func id(_ core: any LearningCore, _ path: String) throws -> Int64 { try core.deckID(path: path) }
                switch kind {
                case 0: let new = [path + "::Neu \(round)", "Neu::Tief \(round)::Ganz", " rand : ::x\(round) ", path.uppercased() + "::k\(round)", path][roll(5)]; both("anlegen \(new)") { _ = try $0.addDeck(path: new); return "" }
                case 1: let new = ["Anders \(round)", other + "::U\(round)", path + " neu", "A::B\(round)"][roll(4)]; both("umbenennen \(path) → \(new)") { try $0.renameDeck(id($0, path), to: new); return "" }
                case 2: if roll(3) == 0 { both("löschen \(path)") { try $0.removeDecks([id($0, path)]); return "" } }
                case 3: both("verschieben \(path) → \(other)") { try $0.moveDecks([id($0, path)], under: id($0, other)); return "" }
                case 4: both("nach oben \(path)") { try $0.moveDecks([id($0, path)], under: 0); return "" }
                case 5: both("beschreiben \(path)") { try $0.describe(id($0, path), "Text \(round) <b>ü</b>"); return "" }
                case 6: let n = roll(3) == 0 ? nil : roll(40), r = roll(3) == 0 ? nil : roll(90); both("Limits \(path) \(n ?? -1) \(r ?? -1)") { try $0.setTodayLimits(id($0, path), new: n, review: r, day: day); return "" }
                case 7: both("mehr neue \(path)") { try $0.allowMoreNew(id($0, path), by: 7, day: day); return "" }
                case 8: both("reset \(some.count)") { try $0.reset(some); return "" }
                case 9: both("Karten verschieben \(some.count) → \(path)") { try $0.move(cards: some, to: id($0, path)); return "" }
                case 10: if roll(3) == 0 { both("Notizen löschen") { try $0.deleteNotes(of: Array(some.prefix(3))); return "" } }
                case 11: let notes = (0..<(1 + roll(4))).map { ["Frage \(round) \($0) <i>é&amp;</i> <img src=\"bild.png\">", "Antwort"] }; both("Notizen anlegen \(path)") { try $0.addPlainNotes(notes, deck: id($0, path)); return "" }
                case 12, 13, 14, 15:
                    let seed = roll(1_000), removal = roll(6) == 0
                    both("Optionen \(path) \(seed)") { core in
                        let deck = try id(core, path), list = try core.presets(for: deck)
                        guard var preset = list.all.first(where: { $0.config.id == list.current })?.config else { throw CocoaError(.featureUnsupported) }
                        if seed % 7 == 0 { preset.id = 0; preset.name = "Profil \(round)" }
                        preset.config.newPerDay = UInt32(seed % 50); preset.config.desiredRetention = [0.9, 0.85, 0.94][seed % 3]
                        preset.config.learnSteps = [[1, 10], [], [15], [1, 10, 1_440], [0.5, 5, 30]][seed % 5]; preset.config.relearnSteps = [[10], [], [5, 20]][seed / 5 % 3]
                        preset.config.newCardInsertOrder = seed % 40 == 0 ? .random : .due
                        if seed % 4 == 1 { preset.config.fsrsParams = [0.2, 1.1, 3.0, 15.0, 6.9, 0.6, 2.1, 0.01, 1.5, 0.1, 1.0, 1.9, 0.1, 0.3, 2.2, 0.2, 3.0, 0.7, 0.4, 0.1, 0.15] } else if seed % 4 == 2 { preset.config.fsrsParams = [] }
                        let removed = removal ? list.all.map(\.config.id).filter { $0 != 1 && $0 != preset.id }.sorted().prefix(1) : []
                        try core.savePreset(.init(deck: deck, preset: preset, limits: DeckLimits(new: seed % 3 == 1 ? 9 : nil, review: seed % 5 == 1 ? 50 : nil, newToday: seed % 4 == 1 ? 3 : nil, reviewToday: seed % 6 == 1 ? 12 : nil),
                                                  newIgnoresReviews: seed % 2 == 0, parentLimits: seed % 5 == 0, fsrs: seed % 8 != 3, children: seed % 3 == 0, removed: Array(removed)))
                        return ""
                    }
                    random = seed % 40 == 0; drawn = random
                case 16, 17, 18:
                    let mode = [StudyMode.new, .review, .forgot, .ahead, .all][roll(5)], n = (1 + roll(12)) * (round % 2 == 0 ? 1_000 : 1)
                    both("Runde \(mode) \(n) \(path)") { core in let home = try id(core, path), deck = try core.startExtra(mode, amount: n, deck: home); return mode == .new || mode == .review ? "\(deck == home)" : "\(try core.search("did:\(deck)", sort: nil, reverse: false).count) Karten" }
                    // Wen der Zufall bei einer kleinen Runde auswählt, ist offen. Dann zählt nur, wie viele es sind.
                    random = mode == .forgot || mode == .all; drawn = mode == .all && n < 1_000
                case 19: let n = 5 + roll(60), weak = roll(2) == 0
                    // Ohne FSRS gibt es keine Abrufwahrscheinlichkeit, dann mischen beide Kerne.
                    random = try weak && !a.core.presets(for: 1).fsrs; drawn = random; both("Suchstapel \(path) \(n)") { core in
                    let deck = try core.addSearchDeck(name: "Suche \(round)", search: core.searchTerm(deck: path) + " -is:suspended", limit: n, weakestFirst: weak); return "\(try core.search("did:\(deck)", sort: nil, reverse: false).count)" }
                case 20: both("Zeiten") { try $0.setTimeRules(.init(dayStart: 4, learnAheadMinutes: 10 + round % 30)); return "\(try $0.timeRules())" }
                case 21: both("Einstellung") { try $0.setValue("kartoTest", Data("{\"a\":[1,2.5,null,\"ü\"],\"b\":\(round)}".utf8), undoable: true); return "" }
                case 22: both("zurück") { try $0.undo(); return "" }
                    if roll(2) == 0 { both("wieder") { try $0.redo(); return "" } }
                default: both("Gruppe") { core in
                    let step = try core.beginStep("Gruppe \(round)"); try core.flag(Array(some.prefix(2)), 3); try core.describe(id(core, path), "G"); try core.suspend(Array(some.prefix(1)), .suspend); try core.mergeStep(step); return "\(try core.undoSteps().undo)" }
                    if roll(2) == 0 { both("Gruppe zurück") { try $0.undo(); return "" } }
                }
                if label.isEmpty { continue }
                let now = Date.now
                func numbers(_ nodes: [DeckNode]) -> String { nodes.map { "\($0.name) \($0.new) \($0.learn) \($0.due) \($0.total) \($0.filtered)[\(numbers($0.children))]" }.joined(separator: "; ") }
                if !random { check("Stapelzahlen", numbers(try a.core.tree(at: now)), numbers(try b.core.tree(at: now)), label) }
                try a.core.close(); try b.core.close()
                var x = try Dateivergleich.dump(a.place.file, since: start, .init(positions: !random)), y = try Dateivergleich.dump(b.place.file, since: start, .init(positions: !random))
                if drawn { x["Karten"] = nil; y["Karten"] = nil }
                same(x, y, label)
                // Mit Ankis Stand weiter, wenn etwas abweicht, wenn gemischt wurde oder wenn neue Kennungen entstanden sind.
                for file in ["collection.anki2", "collection.anki2-wal", "collection.anki2-shm"] { try? FileManager.default.removeItem(at: b.root.appending(path: file)) }
                // Widerrufen braucht den Verlauf in beiden Kernen. Deshalb bleibt er nur innerhalb einer Runde erhalten, siehe testWiderrufen.
                try FileManager.default.copyItem(at: a.place.file, to: b.place.file)
                start = Int64(Date.now.timeIntervalSince1970 * 1000) + 1
                try a.core.open(a.place); try b.core.open(b.place)
            }
            try a.core.close(); try b.core.close()
        }
    }

    /// Nach jeder Änderung und dem Widerrufen steht wieder genau dasselbe in der Datei, nach dem Wiederholen wieder die Änderung.
    func testWiderrufen() throws {
        let (_, b) = try pair(names("mittel")[0])
        func dump(_ since: Int64) throws -> [String: [String]] { try b.core.close(); defer { try? b.core.open(b.place) }; return try Dateivergleich.dump(b.place.file, since: since) }
        try b.core.open(b.place)
        let cards = try b.core.search("deck:*", sort: "noteCrt", reverse: false), paths = try b.core.deckPaths().sorted()
        let path = paths.first { $0.contains("::") } ?? paths[0], deck = try b.core.deckID(path: path), parent = try b.core.deckID(path: String(path.components(separatedBy: "::")[0]))
        let steps: [(String, (any LearningCore) throws -> Void)] = [
            ("anlegen", { _ = try $0.addDeck(path: "X::Y") }), ("umbenennen", { try $0.renameDeck(parent, to: "Neu::Name") }), ("verschieben", { try $0.moveDecks([deck], under: 0) }), ("löschen", { try $0.removeDecks([parent]) }),
            ("Notizen", { try $0.addPlainNotes([["a", "b"], ["c", "d"]], deck: deck) }), ("Notizen löschen", { try $0.deleteNotes(of: Array(cards.prefix(40))) }), ("reset", { try $0.reset(Array(cards.prefix(200))) }), ("Karten", { try $0.move(cards: Array(cards.prefix(80)), to: deck) }),
            ("Runde", { _ = try $0.startExtra(.all, amount: 30, deck: parent) }), ("mehr", { _ = try $0.startExtra(.new, amount: 5, deck: deck) }), ("Suche", { _ = try $0.addSearchDeck(name: "S", search: "is:review", limit: 50, weakestFirst: true) }),
            ("Optionen", { core in let list = try core.presets(for: deck); var p = list.all.first { $0.config.id == list.current }!.config; p.id = 0; p.name = "N"; p.config.desiredRetention = 0.8; p.config.learnSteps = [3]
                try core.savePreset(.init(deck: parent, preset: p, limits: DeckLimits(new: 4), newIgnoresReviews: true, parentLimits: true, fsrs: !list.fsrs, children: true, removed: list.all.map(\.config.id).filter { $0 != 1 && $0 != list.current })) })
        ]
        for (name, work) in steps {
            // Der Verlauf lebt nur, solange die Sammlung offen ist. Deshalb eine Kopie je Stand.
            func copy() throws -> [String: [String]] {
                let file = base.appending(path: "kopie-\(UUID().uuidString).anki2"); try FileManager.default.copyItem(at: b.place.file, to: file)
                let log = b.root.appending(path: "collection.anki2-wal"); if FileManager.default.fileExists(atPath: log.path) { try FileManager.default.copyItem(at: log, to: URL(filePath: file.path + "-wal")) }
                try SQLiteFile(file, readOnly: false).run("pragma wal_checkpoint(truncate); pragma journal_mode = delete")
                return try Dateivergleich.dump(file, since: .max)
            }
            let before = try copy(); try work(b.core); let after = try copy()
            XCTAssertNotEqual(before, after, name)
            try b.core.undo(); same(before, try copy(), "\(name) widerrufen"); try b.core.redo(); same(after, try copy(), "\(name) wiederholt"); try b.core.undo(); same(before, try copy(), "\(name) nochmal widerrufen")
        }
        try b.core.close()
    }

    // MARK: Suche

    static let queries = [
        "", "Niere", "niere", "NIERE", "Nie*", "*iere", "N_ere", "\"Niere Herz\"", "Niere Herz", "Niere or Herz", "Niere OR Herz", "-Niere", "(Niere or Herz) -Lunge", "-(Niere or Herz)", "Niere and Herz", "a b c", "ä", "Ä", "ö*", "é",
        "deck:*", "deck:current", "deck:filtered", "-deck:filtered", "deck:\"Fach 001\"", "\"deck:Fach 001\"", "deck:fach*", "deck:*::*", "deck:Fach_001", "deck:\"Fach 001::*\"", "deck:nichts", "-deck:\"Fach 001\"", "deck:FACH*",
        "is:new", "is:review", "is:learn", "is:due", "is:suspended", "is:buried", "is:buried-manually", "is:buried-sibling", "-is:new", "is:new -is:suspended", "-is:learn is:due -is:suspended", "is:due or is:new", "IS:NEW", "is:quatsch", "is:",
        "rated:1", "rated:7", "rated:30:1", "rated:30:4", "rated:365:2", "rated:0", "rated:x", "rated:1:5", "introduced:1", "-introduced:1", "introduced:30", "introduced:365", "added:1", "added:100", "added:5000", "edited:1", "edited:400", "resched:30",
        "tag:leech", "tag:none", "tag:*", "tag:", "-tag:leech", "tag:Le*", "tag:LEECH", "tag:re:^l", "tag:nc:leech", "tag:re:(", "tag:a b",
        "flag:0", "flag:1", "flag:7", "flag:8", "flag:x", "-flag:0", "card:1", "card:2", "card:Card*", "card:*", "note:*", "note:Basic*", "note:Einfach", "note:x", "nid:1", "nid:1,2", "cid:1", "nid:", "nid:x", "did:1", "mid:1", "preset:*", "preset:Default", "preset:x",
        "prop:ivl>10", "prop:ivl>=21", "prop:ivl<5", "prop:ivl=1", "prop:ivl!=1", "prop:due=0", "prop:due<0", "prop:due<=3", "prop:due>30", "prop:due=-1", "prop:reps>5", "prop:reps=0", "prop:lapses>2", "prop:ease>2.5", "prop:ease<=2.3", "prop:ease=2.5", "prop:pos<50", "prop:pos>=10",
        "prop:s>20", "prop:s<5", "prop:d>0.5", "prop:d<0.3", "prop:r<0.9", "prop:r>0.95", "prop:rated=0", "prop:rated=-1", "prop:rated>-7", "prop:rated=-1:3", "prop:resched=0", "prop:rated=1", "prop:x=1", "prop:ivl", "prop:ivl>x", "prop:ivl=2.5",
        "re:Nie", "re:^Frage", "re:\\d{3}", "re:(", "re:(?i)niere", "nc:Uber", "nc:niere", "w:Niere", "w:Nier", "w:Nier*", "sc:Niere", "has-cd:x", "has:x",
        "Front:Niere", "Front:*Niere*", "Front:", "Front:_*", "front:*", "Fr*:*a*", "Back:*a*", "Front:re:a$", "Front:nc:*u*", "Gibtesnicht:x", "\"Front:*a b*\"", "Front:\"*a*\"", "*:*Niere*",
        "and", "or", "Niere or", "or Niere", "Niere and", "()", "(", ")", "(Niere", "Niere)", "\"", "\"Niere", "\"\"", "-", "--Niere", "\\", "\\x", "\\*", "\\_", "\\\"", "a\\:b", "\\(x\\)", "%", "'", "';drop table cards;--", "<br>", "&amp;", "  Niere  ", "Niere\tHerz", "Niere　Herz", ":x", "deck:", "prop:", "added:", "added:0", "added:-1", "edited:0", "dupe:1,x",
        "解剖", "東京", "とうきょう", "عاصمة", "ẞ", "ß", "É", "nc:unicode", "🧠", "int_0", "tag:日本語", "tag:fach", "tag:fach::*", "tag:prüfung::2026::1*", "tag:PRÜFUNG", "tag:x_y", "tag:x\\_y", "deck:*Herz*", "deck:a\\_b\\*c*", "deck:Übung*", "deck:übung*", "note:\"Vokabel breit\"", "Wort:*1*", "Beispiel:", "card:6", "card:Karte*", "preset:\"Profil 3\"", "dupe:1", "prop:lapses>=10 tag:Wichtig -is:suspended",
        "deck:\"Fach 001\" is:due", "(is:due or is:new) deck:*", "deck:\"Fach 001\" (is:new -is:suspended or -is:learn is:due -is:suspended)", "-(is:new or is:due) rated:30", "tag:leech or flag:1", "is:review prop:ivl>=21 -is:suspended",
    ]
    func testSuchen() throws {
        for name in names("klein", "mittel", "gross") {
            let (a, b) = try pair(name)
            try a.core.open(a.place); try b.core.open(b.place)
            // Tageswechsel (lastUnburied) in beiden Kernen vor dem Zurückstellen abschließen, wie beim normalen Öffnen in der App.
            _ = try a.core.tree(at: .now); _ = try b.core.tree(at: .now)
            let paths = try a.core.deckPaths().sorted(), cards = try a.core.search("deck:*", sort: "noteCrt", reverse: false)
            if name != "gross" {
                // Etwas Abwechslung in beide: Markierungen, Ausgesetztes, ein Auswahlstapel.
                for core in [a.core, b.core] { settle(); try core.flag(Array(cards.prefix(9)), 1); try core.suspend(Array(cards.dropFirst(20).prefix(5)), .suspend); try core.suspend(Array(cards.dropFirst(40).prefix(5)), .bury); _ = try? core.addSearchDeck(name: "Auswahl", search: "is:review", limit: 20, weakestFirst: false) }
            }
            let queries = name == "gross" ? ["", "Niere", "deck:\"Fach 001\"", "is:due", "is:new -is:suspended", "prop:r<0.9", "rated:30:1", "-(is:new or is:due) rated:30"] : Self.queries + paths.prefix(40).map { try! a.core.searchTerm(deck: $0) }
            for query in queries {
                let (x, _) = result { try a.core.search(query, sort: nil, reverse: false).sorted() }, (y, _) = result { try b.core.search(query, sort: nil, reverse: false).sorted() }
                check("Suche", x.map { "\($0.count) \($0.prefix(8))" } ?? "Fehler", y.map { "\($0.count) \($0.prefix(8))" } ?? "Fehler", "\(name): \(query)")
                if x == nil || x != y { continue }
                for (sort, reverse) in [("noteFld", false), ("noteFld", true), ("noteCrt", false), ("noteCrt", true), ("cardDue", false), ("cardIvl", true)] {
                    let p = try a.core.search(query, sort: sort, reverse: reverse), q = try b.core.search(query, sort: sort, reverse: reverse)
                    // Bei Gleichstand ist die Reihenfolge offen, deshalb nur die festen Sortierungen Platz für Platz.
                    if sort.hasPrefix("note") { check("Reihenfolge", "\(p == q)", "true", "\(name): \(query) nach \(sort) \(reverse)") }
                }
            }
            for path in paths.prefix(60) + ["a b", "a::b c", "x*y", "x_y", "a\"b", "a\\b", "a(b)", "ü:x", "or", "-x"] { check("Suchtext", try a.core.searchTerm(deck: path), try b.core.searchTerm(deck: path), path) }
            for (search, days) in [("", 365), ("", 30), ("", 0), ("deck:\"Fach 001\"", 365), ("is:review", 365), ("deck:nichts", 365), ("tag:leech", 90)] {
                let x = try a.core.graphs(search, days: days), y = try b.core.graphs(search, days: days)
                func list<T>(_ d: [Int: T]) -> String { d.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: ", ") }
                check("Statistik Antworten", list(x.answers), list(y.answers), "\(name) \(search) \(days)"); check("Statistik Zeit", list(x.milliseconds), list(y.milliseconds), "\(name) \(search)")
                check("Statistik Fällig", list(x.upcoming), list(y.upcoming), "\(name) \(search)"); check("Statistik Quote", "\(x.month) \(x.year)", "\(y.month) \(y.year)", "\(name) \(search) \(days)")
            }
            let dates = (0..<8).map { Date.now.addingTimeInterval(Double($0) * 86_400) }
            func numbers(_ nodes: [DeckNode]) -> String { nodes.map { "\($0.name) \($0.level) \($0.new) \($0.learn) \($0.due) \($0.total) \($0.filtered)[\(numbers($0.children))]" }.joined(separator: "; ") }
            for (i, (x, y)) in zip(try a.core.trees(at: dates), try b.core.trees(at: dates)).enumerated() { check("Widgets", numbers(x), numbers(y), "\(name) Tag \(i)") }
            try a.core.close(); try b.core.close()
        }
    }

    // MARK: Karten zeigen

    func testZeigen() throws {
        let (a, b) = try pair("klein")
        try a.core.open(a.place)
        let client = (a.core as! AnkiLearningCore).client
        let fields = ["Plain", "<b>fett</b> &amp; <br>neu", "{{c1::Herz::Organ}} und {{c2::Lunge}}", "{{c1::a {{c2::b}} c}}", "{{c1,3::mehr}}", "\\({{c1::x<b>^2</b>}}&lt;1\\)", "[latex]a<br>b &lt; c[/latex]", "[$]x^2[/$] und [$$]y[/$$]", "[sound:a.mp3] Ton [sound:ä b.mp3]",
                      " 漢字[かんじ] 日[に]", "<img src=\"a b%20#.png\"><img src='http://x.y/a%20b'>", "{{c1::image-occlusion:rect:left=.1:top=.2:width=.3:height=.4:oi=1}}<br>{{c2::image-occlusion:ellipse:left=.5:top=0:rx=.1:ry=0:fill=#f00}}", "{{c1::image-occlusion:polygon:points=1,2 3,4:text=a\\:b \"q\"}}", "  ", "", "<br>", "<div></div>", "e\u{301} ü ß", "{{c1::}}", "{{c1::a::}}", "{{c2::nur zwei}}", "}} {{ c1::x", "[anki:tts lang=de_DE]Hallo[/anki:tts]", "{{c0::image-occlusion:rect:left=0}} {{c1::x}}"]
        let fronts = ["{{A}}", "{{text:A}}", "{{A}}{{^B}}leer{{/B}}{{#B}}voll {{B}}{{/B}}", "{{type:A}}", "{{A}} {{type:nc:B}}", "{{furigana:A}}|{{kana:A}}|{{kanji:A}}", "{{tts de_DE voices=x speed=1.5:A}}", "x {{B}}", "<!-- {{A}} -->x", "{{Tags}} {{Type}} {{Deck}} {{Subdeck}} {{Card}} {{CardFlag}}", "{{ A }} {{text:furigana:A}}", "x{{unbekannt:A}}"]
        let clozes = ["{{cloze:A}}", "{{cloze:A}} {{type:cloze:A}}", "{{text:cloze:A}}", "{{#c1}}eins{{/c1}}{{cloze:A}}", "{{cloze-only:A}} {{cloze:A}}", "{{tts de_DE:cloze-only:A}}{{cloze:A}}", "{{cloze:A}}{{cloze:B}}"]
        var deck = Anki_Decks_DeckId(); deck.did = 1
        for (cloze, templates) in [(false, fronts), (true, clozes)] {
            for (i, front) in templates.enumerated() {
                var kind = Anki_Notetypes_StockNotetype(); kind.kind = cloze ? .cloze : .basic
                var type = try JSONSerialization.jsonObject(with: client.getStockNotetypeLegacy(kind).json) as! [String: Any]
                type["name"] = "T\(cloze) \(i)"; type["id"] = 0
                var flds = type["flds"] as! [[String: Any]]; flds[0]["name"] = "A"; flds[1]["name"] = "B"; type["flds"] = flds
                var tmpls = type["tmpls"] as! [[String: Any]]; tmpls[0]["qfmt"] = front; tmpls[0]["afmt"] = front.contains("type:") ? "{{FrontSide}}<hr id=answer>{{B}}" : "\(front)<hr id=answer>{{B}} {{FrontSide}}"; type["tmpls"] = tmpls
                var json = Anki_Generic_Json(); json.json = try JSONSerialization.data(withJSONObject: type)
                // Vorlagen, die Anki gar nicht erst annimmt, fallen weg.
                guard let id = try? client.addNotetypeLegacy(json).id else { continue }
                var key = Anki_Notetypes_NotetypeId(); key.ntid = id
                for (n, text) in fields.enumerated() {
                    // Vorlesen und Furigana von LaTeX, Tönen oder Bildern ergibt nichts Sinnvolles, und beide Kerne lösen es verschieden.
                    if front.contains("kana") || front.contains("furigana"), text.contains("[$") || text.contains("[anki") { continue }
                    // Einen leeren Hinweis zeigt Karto wie keinen, also „[...]“ statt „[]“. Leere Vorlesestellen lässt es weg.
                    if text == "{{c1::a::}}" || fields[(n + 5) % fields.count] == "{{c1::a::}}" || text == "{{c1::}}" && front.contains("tts") { continue }
                    if front.contains("tts"), ["[anki", "[sound", "<img"].contains(where: text.contains) { continue }
                    var r = Anki_Notes_AddNoteRequest(); r.note = try client.newNote(key); r.note.fields = [text, fields[(n + 5) % fields.count]]; r.note.tags = n % 2 == 0 ? ["b", "a::c"] : []; r.deckID = 1
                    _ = try? client.addNote(r)
                }
            }
        }
        let cards = try a.core.search("note:T*", sort: "noteCrt", reverse: false)
        let theirs = cards.map { id in (id, result { try a.core.render(card: id) }.0) }
        try a.core.close()
        try? FileManager.default.removeItem(at: b.place.file); try FileManager.default.copyItem(at: a.place.file, to: b.place.file)
        try b.core.open(b.place)
        for (id, card) in theirs {
            let mine = result { try b.core.render(card: id) }.0, note = try b.core.note(try b.core.card(id).noteID)
            // Den Hinweis auf leere Karten schreibt jeder Kern selbst. Anki zeigt manchmal nur eine leere Seite, dann ist Kartos Hinweis auch recht.
            if let card, let mine, mine.question.contains("karto-empty") || card.question.contains("docs.ankiweb.net") {
                let visible = card.question.replacing(/<[^>]*>|\[anki:play:[^\]]*\]/, with: "").trimmingCharacters(in: .whitespaces)
                check("Hinweis leere Karte", "true", "\(mine.question.contains("karto-empty") && (card.question.contains("docs.ankiweb.net") || visible.isEmpty))", "\(note.fields) \(card.question)"); continue
            }
            func plain(_ card: RenderedCard?) -> String {
                // Gleichbedeutende Schreibweisen im Attribut und Ränder beim Vorlesen zählen nicht.
                guard var card else { return "Fehler" }
                func trim(_ sounds: [RenderedCard.Sound]) -> [RenderedCard.Sound] { sounds.map { if case .speech(let text, let language, let speed) = $0 { .speech(text: text.split(whereSeparator: \.isWhitespace).joined(separator: " "), language: language, speed: speed) } else { $0 } } }
                card.questionAudio = trim(card.questionAudio); card.answerAudio = trim(card.answerAudio)
                for (a, b) in [("&#x3C;", "&lt;"), ("&#x3E;", "&gt;"), ("&#x22;", "&quot;"), ("&#x26;", "&amp;"), ("&#x3A;", ":"), ("&#x20;", " ")] { card.question = card.question.replacingOccurrences(of: a, with: b); card.answer = card.answer.replacingOccurrences(of: a, with: b) }
                return "\(card)"
            }
            check("Kartenbild", plain(card), plain(mine), "\(note.typeID) \(note.fields)")
        }
        let answers = [("Paris", "Paris"), ("Paris", "paris"), ("Paris", "Pariss"), ("Paris", "Pris"), ("Paris", ""), ("<b>Pa</b>ris<br>x", "Paris x"), ("a &amp; b", "a & b"), ("Straße", "Strasse"), ("é", "e\u{301}"), ("abcdef", "abXdeYf"), ("der Hund", "die Hunde"), ("東京都", "京都"), (" x ", "x"), ("[sound:a.mp3]Ton", "ton"), ("a<b", "a<c"), ("\u{301}a", "a"), ("1,5", "1.5"), ("abcabc", "bcabca"), ("aaa", "aa"), ("", "x"), ("\"q\" 'r'", "q r"),
                       ("Der schnelle braune Fuchs springt über den faulen Hund", "Der schnele brauner Fuch sprang uber den Hund faul")]
        try a.core.open(a.place)
        for (expected, typed) in answers { check("Getippte Antwort", try a.core.compare(expected: expected, typed: typed), try b.core.compare(expected: expected, typed: typed), "\(expected) / \(typed)") }
        try a.core.close(); try b.core.close()
    }

    // MARK: Dateien

    func testDateien() throws {
        let start = Int64(Date.now.timeIntervalSince1970 * 1000)
        let (source, spare) = try pair(names("mittel")[0]); _ = spare
        try source.core.open(source.place)
        let client = (source.core as! AnkiLearningCore).client, cards = try source.core.search("deck:*", sort: "noteCrt", reverse: false), paths = try source.core.deckPaths().sorted()
        for (name, text) in [("bild.png", "eins"), ("ton ä.mp3", "zwei"), ("_stil.css", "drei"), ("unbenutzt.png", "vier")] { try Data(text.utf8).write(to: source.place.media.appending(path: name)) }
        try source.core.addPlainNotes([["Mit Bild <img src=\"bild.png\">", "[sound:ton ä.mp3]"], ["Ohne", "Bild"]], deck: source.core.deckID(path: paths.last!))
        try source.core.describe(source.core.deckID(path: paths[2]), "Beschreibung"); _ = try source.core.addSearchDeck(name: "Auswahl", search: "is:review", limit: 30, weakestFirst: false)
        // Pakete in jeder Form, die Anki schreiben kann.
        var packages: [(String, URL)] = []
        for legacy in [true, false] { for progress in [true, false] { for (what, deck) in [("alles", nil), ("ein Stapel", paths.first { $0.contains("::") })] as [(String, String?)] {
            let file = base.appending(path: "p\(packages.count).apkg")
            var r = Anki_ImportExport_ExportAnkiPackageRequest(); r.outPath = file.path; r.options.withScheduling = progress; r.options.withDeckConfigs = true; r.options.withMedia = true; r.options.legacy = legacy
            if let deck { r.limit.deckID = try source.core.deckID(path: deck) } else { r.limit.wholeCollection = .init() }
            _ = try client.exportAnkiPackage(r); packages.append(("\(what) \(legacy ? "alt" : "neu") \(progress ? "mit" : "ohne") Lernstand", file))
        } } }
        for (what, file) in packages {
            let x = try source.core.inspect(package: file), y = result { try KartoLearningCore().inspect(package: file) }.0
            func text(_ s: PackageSummary?) -> String { s.map { s in s.decks.sorted { ($0.name, $0.id) < ($1.name, $1.id) }.map(\.name).filter { $0 != "Default" }.joined(separator: ", ") + " \(s.cards) \(s.notes) \(s.media) \(s.hasProgress)" } ?? "Fehler" }
            check("Vorschau", text(x), text(y), what)
        }
        // In eine andere, in eine verwandte und in dieselbe Sammlung, jeweils mit beiden Kernen.
        func media(_ side: Side) -> String { ((try? FileManager.default.contentsOfDirectory(atPath: side.place.media.path)) ?? []).sorted().map { name in "\(name):\((try? String(contentsOf: side.place.media.appending(path: name), encoding: .utf8)) ?? "")" }.joined(separator: ", ") }
        for into in ["klein", names("mittel")[0]] { for (what, file) in packages { for progress in [true, false] { for options in [true, false] {
            let (a, b) = try pair(into), label = "\(what) → \(into), Lernstand \(progress), Optionen \(options)"
            for side in [a, b] {
                try Data("anders".utf8).write(to: side.place.media.appending(path: "bild.png")); try side.core.open(side.place)
                if into != "klein" { try side.core.deleteNotes(of: Array(cards.prefix(60))); try side.core.renameDeck(side.core.deckID(path: paths[3]), to: "Umbenannt") }
            }
            settle()
            let (x, xe) = result { try a.core.importPackage(file, progress: progress, options: options) }, (y, ye) = result { try b.core.importPackage(file, progress: progress, options: options) }
            check("Import gezählt", x.map { "\($0)" } ?? xe, y.map { "\($0)" } ?? ye, label)
            try a.core.close(); try b.core.close()
            // Zufällige Plätze und Reihenfolgen gibt es beim Import nicht, es muss also alles gleich sein.
            same(try Dateivergleich.dump(a.place.file, since: start), try Dateivergleich.dump(b.place.file, since: start), label)
            check("Import Medien", media(a), media(b), label)
            let judge = try AnkiLearningCore(languages: ["en"]); try judge.open(b.place); check("Datenbankprüfung", "[]", "\(try judge.client.checkDatabase().problems)", label); try judge.close()
            for side in [a, b] { try? FileManager.default.removeItem(at: side.root) }
        } } } }
        try source.core.close()

        // Ganze Sammlung: jeder Kern liest, was der andere schreibt.
        let original = try Dateivergleich.dump(source.place.file, since: start)
        for (what, writer, reader) in [("Karto schreibt, Anki liest", KartoLearningCore() as any EditingCore, try AnkiLearningCore(languages: ["en"]) as any EditingCore), ("Anki schreibt, Karto liest", try AnkiLearningCore(languages: ["en"]), KartoLearningCore()), ("Karto schreibt und liest", KartoLearningCore(), KartoLearningCore())] {
            let file = base.appending(path: "ganz-\(UUID().uuidString.prefix(4)).colpkg"), target = Side(base.appending(path: "ziel-\(UUID().uuidString.prefix(4))"), reader)
            try FileManager.default.createDirectory(at: target.place.media, withIntermediateDirectories: true)
            try writer.open(source.place); try writer.exportCollection(to: file, media: true)
            try reader.replaceCollection(target.place, with: file)
            same(original, try Dateivergleich.dump(target.place.file, since: start), what); check("Sammlung Medien", media(source), media(target), what)
            try reader.open(target.place); try reader.close()
        }
        // Ankis alte Form der ganzen Sammlung, Stand 11.
        let old = base.appending(path: "alt.colpkg"); try source.core.open(source.place)
        var r = Anki_ImportExport_ExportCollectionPackageRequest(); r.outPath = old.path; r.includeMedia = true; r.legacy = true
        try client.exportCollectionPackage(r)
        let targets = try (0..<2).map { i in let s = Side(base.appending(path: "alt\(i)"), i == 0 ? try AnkiLearningCore(languages: ["en"]) : KartoLearningCore()); try FileManager.default.createDirectory(at: s.place.media, withIntermediateDirectories: true); try s.core.replaceCollection(s.place, with: old); try s.core.open(s.place); try s.core.close(); return s }
        same(try Dateivergleich.dump(targets[0].place.file, since: start), try Dateivergleich.dump(targets[1].place.file, since: start), "Alte Fassung")
        check("Sammlung Medien", media(targets[0]), media(targets[1]), "Alte Fassung")

        // Sicherung: Anki liest, was Karto sichert.
        let folder = base.appending(path: "sicherungen"), mine = KartoLearningCore(); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try mine.open(source.place); try mine.backup(to: folder, force: true); try mine.backup(to: folder, force: false); try mine.close()
        let saved = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "colpkg" }
        check("Sicherung", "1", "\(saved.count)", "Anzahl")
        if let file = saved.first {
            let target = Side(base.appending(path: "aus-sicherung"), try AnkiLearningCore(languages: ["en"])); try FileManager.default.createDirectory(at: target.place.media, withIntermediateDirectories: true)
            try target.core.replaceCollection(target.place, with: file); same(original, try Dateivergleich.dump(target.place.file, since: start), "Sicherung")
        }
    }

    // MARK: Tempo

    func testTempo() throws {
        for name in names("mittel", "gross") {
            let (a, b) = try pair(name)
            func time(_ what: String, runs: Int = 9, _ work: (Side) throws -> Void) throws {
                var lines: [String] = []
                for side in [a, b] { var values: [Double] = []; for _ in 0..<runs { let t = ContinuousClock.now; try work(side); values.append((ContinuousClock.now - t) / .microseconds(1) / 1000) }; lines.append(String(format: "%.2f", values.sorted()[runs / 2])) }
                print("TEMPO \(name)|\(what)|\(lines.joined(separator: "|"))")
            }
            try time("Öffnen und Schließen") { try $0.core.open($0.place); try $0.core.close() }
            try a.core.open(a.place); try b.core.open(b.place)
            let path = try a.core.deckPaths().sorted()[1], cards = Array(try a.core.search("deck:*", sort: "noteCrt", reverse: false).prefix(200))
            for (what, query) in [("Suche alles", ""), ("Suche Wort", "Niere"), ("Suche Stapel", "deck:\"Fach 001\""), ("Suche heute fällig", "is:due")] { try time(what) { _ = try $0.core.search(query, sort: "noteFld", reverse: false) } }
            try time("Statistik") { _ = try $0.core.graphs("", days: 365) }
            let dates = (0..<8).map { Date.now.addingTimeInterval(Double($0) * 86_400) }
            try time("Acht Tage für Widgets") { _ = try $0.core.trees(at: dates) }
            var n = 0
            try time("Stapel anlegen") { n += 1; _ = try $0.core.addDeck(path: "Tempo \(n)") }
            try time("Stapel umbenennen") { n += 1; let id = try $0.core.deckID(path: path); try $0.core.renameDeck(id, to: "Zwischen \(n)"); try $0.core.renameDeck(id, to: path) }
            try time("200 Karten zurücksetzen") { try $0.core.reset(cards) }
            try time("200 Karten verschieben und zurück") { try $0.core.move(cards: cards, to: 1); try $0.core.undo() }
            try time("10 Karten anlegen") { try $0.core.addPlainNotes((0..<10).map { ["f\($0)", "b"] }, deck: 1) }
            try time("Zusätzliche Runde") { _ = try $0.core.startExtra(.all, amount: 50, deck: $0.core.deckID(path: path)) }
            var flip = false
            try time("Zielquote ändern") { side in
                flip.toggle(); let deck = try side.core.deckID(path: path), list = try side.core.presets(for: deck); var p = list.all.first { $0.config.id == list.current }!.config; p.config.desiredRetention = flip ? 0.88 : 0.9
                try side.core.savePreset(.init(deck: deck, preset: p, limits: list.limits, newIgnoresReviews: false, parentLimits: false, fsrs: true, children: false, removed: []))
            }
            let backups = base.appending(path: "s"); try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
            try time("Sicherung", runs: 3) { side in try side.core.flag([cards[0]], Int.random(in: 1...7)); let own = backups.appending(path: side === a ? "a" : "b"); try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true); try side.core.backup(to: own, force: true); if side === a { _ = try (side.core as! AnkiLearningCore).client.awaitBackupCompletion() } }
            try a.core.close(); try b.core.close()
            let package = URL(filePath: env["KARTO_SAMMLUNGEN"]!).appending(path: "\(name).colpkg")
            try time("Sammlung einlesen", runs: 3) { side in try side.core.replaceCollection(side.place, with: package) }
            try time("Sammlung ausgeben", runs: 3) { side in try side.core.open(side.place); try side.core.exportCollection(to: self.base.appending(path: "t.colpkg"), media: true) }
        }
    }
}
#endif
