#if os(macOS)
import AnkiCore
import Foundation
import XCTest

/// Bearbeiten, Dateien, Zahlen und Wartung mit beiden Kernen, siehe PLAN-KERN-MAC.md. Läuft wie `Umfang` nur auf Wunsch.
extension Umfang {
    private func scheme(_ side: Side) throws -> Int64 { try SQLiteFile(side.place.file, readOnly: true).rows("select scm from col").first?.first?.flatMap { $0 } ?? 0 }
    /// Steuerzeichen fallen beim Sichern weg. Karto sieht sie schon bei der Suche nach Doppelten nicht mehr, Anki erst danach.
    private func clean(_ note: Note) -> Note { var note = note; note.fields = note.fields.map { $0.replacingOccurrences(of: "\u{7}", with: "") }; return note }
    /// Dasselbe Zeichen lässt sich in HTML verschieden schreiben.
    private func decoded(_ html: String) -> String {
        html.replacing(/&#x([0-9A-Fa-f]+);/) { UInt32($0.1, radix: 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? "" }
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&amp;", with: "&")
    }
    private func rough(_ type: NoteType) -> String { "\(type.name) \(type.cloze) \(type.occlusion) \(type.sortField) \(type.fields) \(type.templates) \(type.css)" }

    func testBearbeiten() throws {
        let rounds = env["KARTO_RUNDEN"].flatMap(Int.init) ?? 200
        for name in names("klein", "mittel") {
            let (a, b) = try pair(name)
            var dice = env["KARTO_SAAT"].flatMap(UInt64.init) ?? UInt64(rounds + name.count)
            func roll(_ n: Int) -> Int { dice = dice &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int((dice >> 33) % UInt64(max(1, n))) }
            func pick<T>(_ list: [T]) -> T? { list.isEmpty ? nil : list[roll(list.count)] }
            let words = ["Niere", "Herz &amp; Lunge", "<b>fett</b>", "{{c1::Lücke}}", "{{c2::zwei}} {{c3::drei::Hinweis}}", "", " ", "<br>", "<div></div>", "e\u{301} ä\u{7}x", "a\tb\nc", "<img src=\"bild 1.png\">", "[sound:ton.mp3]", "{{c1::a {{c12::b}}}}", "{{c0::null}}", "{{c600::viel}}", "&nbsp;", "漢字[かんじ]"]
            let tagWords = ["neu", "NEU", "Fach::Bio", "fach::bio::Zelle", "a::", "::b", "ü\u{308}", "leech", "x\u{3000}y", "Wort Zwei", "a*", "marked"]
            // Solange ein Kern die Datei offen hat, ist sie für andere gesperrt.
            var scm = try scheme(a)
            try a.core.open(a.place); try b.core.open(b.place)
            for round in 0..<rounds {
                let types = try a.core.noteTypes(), cards = try a.core.search("", sort: "noteCrt", reverse: false).sorted(), paths = try a.core.deckPaths().sorted(), notes = try a.core.notes(of: Array(Set((0..<(1 + roll(20))).compactMap { _ in pick(cards) })).sorted()).sorted()
                let some = Array(Set((0..<(1 + roll(30))).compactMap { _ in pick(cards) })).sorted(), path = pick(paths)!, type = try a.core.noteType(pick(types)!.id)
                let start = Int64(Date.now.timeIntervalSince1970 * 1000)
                var label = "", random = false
                func both(_ text: String, _ work: (any EditingCore) throws -> String) {
                    label = "\(name) Runde \(round): \(text)"; settle()
                    let (x, xe) = result { try work(a.core) }, (y, ye) = result { try work(b.core) }
                    check("Ergebnis", x ?? xe, y ?? ye, label)
                }
                func id(_ core: any EditingCore) throws -> Int64 { try core.deckID(path: path) }
                func content(_ count: Int) -> [String] { (0..<count).map { _ in (0..<(1 + roll(2))).map { _ in pick(words)! }.joined(separator: " ") + (roll(3) == 0 ? " \(round)" : "") } }
                func someTags() -> [String] { (0..<roll(4)).map { _ in pick(tagWords)! } }
                switch roll(20) {
                case 0, 1, 2:
                    let new = (0..<(1 + roll(5))).map { _ in (fields: content(roll(12) == 0 ? 9 : type.fields.count), tags: someTags()) }
                    both("anlegen \(type.name) in \(path) \(new)") { core in "\(try core.addNotes(new.map { NewNote(typeID: type.id, deckID: try id(core), fields: $0.fields, tags: $0.tags) }).count)" }
                case 3, 4, 5:
                    let changes = try notes.map { try a.core.note($0) }.map { old in Note(id: old.id, typeID: old.typeID, tags: roll(3) == 0 ? someTags() : old.tags, fields: roll(4) == 0 ? old.fields : content(old.fields.count)) }
                    both("ändern \(changes.map { "\($0.id) \($0.fields) \($0.tags)" })") { try $0.updateNotes(changes); return "" }
                case 6: let text = someTags().joined(separator: " "); both("Tags dazu \(text)") { try $0.tag(notes: notes, text, remove: false); return "" }
                case 7: // Karto bereinigt auch, was weg soll: „::b“ entfernt „blank::b“, Anki findet es so nicht.
                    let text = someTags().filter { !$0.hasPrefix("::") && !$0.hasSuffix("::") }.joined(separator: " "); if !text.isEmpty { both("Tags weg \(text)") { try $0.tag(notes: notes, text, remove: true); return "" } }
                case 8, 9: let days = ["0", "3", "45", "3!", "2-9", "9-2!", "x", "-1", "0!", "3 "][roll(10)]; random = days.contains("-") && days != "-1"; both("fällig \(days) \(some)") { try $0.setDue(some, days: days); return "" }
                case 10: if roll(3) == 0 { both("Notizen löschen") { try $0.removeNotes(Array(notes.prefix(4))); return "" } }
                case 11, 12, 13:
                    var new = type, what = ""
                    for _ in 0...roll(2) {
                        switch roll(11) {
                        case 0: new.fields[roll(new.fields.count)].name = ["Neu \(round)", new.fields[0].name, " Rand", "#a:{b}\"", "ü\u{308}", ""][roll(6)]; what += " Feld umbenannt"
                        case 1: new.fields.insert(.init(name: "Extra \(round)"), at: roll(new.fields.count + 1)); what += " Feld dazu"
                        case 2: new.fields.remove(at: roll(new.fields.count)); what += " Feld weg"; if new.fields.isEmpty { new.fields = [.init(name: "Rest")] }
                        case 3: new.fields.swapAt(0, new.fields.count - 1); what += " Felder getauscht"
                        case 4: new.css += "\n.x\(round) {}"; what += " CSS"
                        case 5: new.sortField = roll(new.fields.count); what += " Sortierfeld"
                        case 6: let i = roll(new.templates.count); new.templates[i].front = ["{{\(new.fields[0].name)}} \(round)", "{{#\(new.fields.last!.name)}}x{{/\(new.fields.last!.name)}} \(round)", "ohne \(round)", "{{Gibtsnicht}} \(round)", "{{#offen}}", "{{^\(new.fields[0].name)}}leer{{/\(new.fields[0].name)}} \(round)", "{{cloze:\(new.fields[0].name)}} \(round)", "{{Tags}} \(round)"][roll(8)]; what += " Vorderseite \(new.templates[i].front)"
                        case 7: let i = roll(new.templates.count); new.templates[i].back = ["{{FrontSide}} {{\(new.fields.last!.name)}}", "{{cloze:\(new.fields[0].name)}}", "{{/x}}", "nur Text"][roll(4)]; what += " Rückseite \(new.templates[i].back)"
                        case 8: if !new.cloze || roll(4) == 0 { new.templates.append(.init(name: "Karte", front: "{{text:\(new.fields.last!.name)}} \(round)", back: "{{FrontSide}}")); what += " Vorlage dazu" }
                        case 9: if new.templates.count > 1 { new.templates.remove(at: roll(new.templates.count)); what += " Vorlage weg" }
                        default: if new.templates.count > 1 { new.templates.swapAt(0, new.templates.count - 1); what += " Vorlagen getauscht" } else { new.name = [pick(types)!.name, "Typ \"\(round)\"", ""][roll(3)]; what += " Name" }
                        }
                    }
                    if roll(6) == 0 { new.fields[0].sticky.toggle(); what += " behalten" }
                    both("Typ \(type.name) ändern:\(what)") { try $0.saveNoteType(new); return self.rough(try $0.noteType(type.id)) }
                case 14: var copy = type; copy.name += " Kopie"; if roll(2) == 0 { copy.fields.append(.init(name: "Mehr")) }; both("Typ \(type.name) kopieren") { self.rough(try $0.noteType($0.addNoteType(copy, like: type.id))) }
                case 15: if roll(4) == 0, types.count > 2 { both("Typ \(type.name) löschen") { try $0.removeNoteType(type.id); return "" } }
                case 16: let presets = try a.core.presets(for: 1).all.map(\.config.id).sorted(), preset = pick(presets)!; both("Profil \(preset) für \(path)") { try $0.assignPreset(preset, to: [id($0), 1]); return "" }
                case 17: both("Suchstapel") { core in
                    let deck = try core.addSearchDeck(name: "Auswahl \(round)", search: core.searchTerm(deck: path), limit: 5_000, weakestFirst: false); try core.empty(deck); let n = try core.search("did:\(deck)", sort: nil, reverse: false).count
                    try core.refill(deck); return "\(n) \(try core.search("did:\(deck)", sort: nil, reverse: false).count)" }
                    random = true
                case 18: let image = base.appending(path: "Bild \(round).png"); try Data("bild\(round / 3)".utf8).write(to: image); both("Bild abdecken") { try $0.addOcclusion(image: image, shapes: "{{c1::image-occlusion:rect:left=.1:top=.2:width=.3:height=.4}}<br>\n{{c2::image-occlusion:rect:left=.5:top=.2:width=.3:height=.4}}<br>", header: "Kopf", deck: id($0)); return "" }
                default: let draft = Note(typeID: type.id, tags: ["a"], fields: content(type.fields.count)); both("Auskunft") { core in
                    let defaults = try core.addingDefaults()
                    return "\(defaults.deck) \(defaults.type) \(try core.recentTypes(core.searchTerm(deck: path), limit: 20).count) \(try core.gapNumbers(in: draft.fields))" }
                    for _ in 0..<12 {
                        var draft = Note(typeID: type.id, tags: ["a"], fields: content(type.fields.count)); if roll(4) == 0, let old = pick(notes) { draft = try a.core.note(old); if roll(2) == 0 { draft.id = 0 } }
                        check("Notiz prüfen", "\(String(describing: try a.core.problem(in: clean(draft))))", "\(String(describing: try b.core.problem(in: clean(draft))))", "\(name) \(type.name) \(draft.fields)")
                        let own = try a.core.noteType(draft.typeID)
                        func shown(_ core: any EditingCore) -> String { result { try core.render(draft, ordinal: 0, type: own) }.0.map { $0.question.contains("karto-empty") || $0.question.contains("docs.ankiweb") ? "leer" : decoded($0.question).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "leer" : decoded($0.question) + $0.css } ?? "Fehler" }
                        check("Vorschau", shown(a.core), shown(b.core), "\(type.name) \(draft.fields)")
                    }
                    label = ""
                }
                if label.isEmpty { continue }
                let now = Date.now
                func numbers(_ nodes: [DeckNode]) -> String { nodes.map { "\($0.name) \($0.new) \($0.learn) \($0.due) \($0.total)[\(numbers($0.children))]" }.joined(separator: "; ") }
                if !random { check("Stapelzahlen", numbers(try a.core.tree(at: now)), numbers(try b.core.tree(at: now)), label) }
                check("Typen und Tags", "\(try a.core.noteTypes().map { "\($0.name) \($0.count)" }) \(try a.core.tags())", "\(try b.core.noteTypes().map { "\($0.name) \($0.count)" }) \(try b.core.tags())", label)
                // Widerrufen und wiederholen ändert nichts am Ergebnis.
                if roll(3) == 0, !random { both("\(label), zurück und wieder") { core in guard !(try core.undoSteps().undo).isEmpty else { return "" }; try core.undo(); try core.redo(); return "" } }
                try a.core.close(); try b.core.close()
                let after = (try scheme(a), try scheme(b)); check("Umbau", "\(after.0 != scm)", "\(after.1 != scm)", label); scm = after.0
                var x = try Dateivergleich.dump(a.place.file, since: start, .init(positions: !random)), y = try Dateivergleich.dump(b.place.file, since: start, .init(positions: !random))
                // Zufällige Tage zählen nicht, nur dass gleich viele Karten und Einträge da sind.
                // Ankis Weg zum Bild abdecken geht über den gewählten Stapel, Karto lässt ihn stehen.
                if label.contains("Bild abdecken") { for key in ["Einstellungen"] { x[key]?.removeAll { $0.hasPrefix("curDeck") }; y[key]?.removeAll { $0.hasPrefix("curDeck") } } }
                if random { for key in ["Karten", "Verlauf"] { x[key] = ["\(x[key]!.count)"]; y[key] = ["\(y[key]!.count)"] } }
                same(x, y, label)
                if round % 10 == 9 {
                    let judge = try AnkiLearningCore(languages: ["en"]), copy = Side(base.appending(path: "richter-\(UUID().uuidString)"), judge); try FileManager.default.copyItem(at: b.root, to: copy.root)
                    try judge.open(copy.place); check("Datenbankprüfung", "[]", "\(try judge.client.checkDatabase().problems)", label); try judge.close(); try FileManager.default.removeItem(at: copy.root)
                }
                for file in ["collection.anki2", "collection.anki2-wal", "collection.anki2-shm"] { try? FileManager.default.removeItem(at: b.root.appending(path: file)) }
                try FileManager.default.copyItem(at: a.place.file, to: b.place.file)
                try a.core.open(a.place); try b.core.open(b.place)
            }
            let media = [a, b].map { (try? FileManager.default.contentsOfDirectory(atPath: $0.place.media.path).sorted()) ?? [] }; check("Medien", "\(media[0])", "\(media[1])", name)
            try a.core.close(); try b.core.close()
        }
    }

    /// Nach dem Widerrufen steht wieder genau dasselbe in der Datei.
    func testBearbeitenWiderrufen() throws {
        let (_, b) = try pair(names("mittel")[0]); try b.core.open(b.place)
        func copy() throws -> [String: [String]] {
            let file = base.appending(path: "kopie-\(UUID().uuidString).anki2"); try FileManager.default.copyItem(at: b.place.file, to: file)
            let log = b.root.appending(path: "collection.anki2-wal"); if FileManager.default.fileExists(atPath: log.path) { try FileManager.default.copyItem(at: log, to: URL(filePath: file.path + "-wal")) }
            try SQLiteFile(file, readOnly: false).run("pragma wal_checkpoint(truncate); pragma journal_mode = delete")
            return try Dateivergleich.dump(file, since: .max)
        }
        let cards = try b.core.search("", sort: "noteCrt", reverse: false), notes = try b.core.notes(of: Array(cards.prefix(60))), big = try b.core.noteTypes().max { $0.count < $1.count }!.id, type = try b.core.noteType(big)
        let csv = base.appending(path: "w.csv"); try (0..<50).map { "Wort \($0);B \($0);tag\($0 % 3)" }.joined(separator: "\n").write(to: csv, atomically: true, encoding: .utf8)
        func changed(_ change: (inout NoteType) -> Void) -> NoteType { var new = type; change(&new); return new }
        let steps: [(String, (any EditingCore) throws -> Void)] = [
            ("anlegen", { _ = try $0.addNotes([NewNote(typeID: big, deckID: 1, fields: type.fields.map { _ in "Neu" }, tags: ["ganz::neu"])]) }),
            ("ändern", { core in try core.updateNotes(notes.map { let n = try core.note($0); return Note(id: n.id, typeID: n.typeID, tags: ["anders"], fields: n.fields.map { $0 + " {{c7::x}}" }) }) }),
            ("Tags", { try $0.tag(notes: notes, "x y::z", remove: false) }), ("fällig", { try $0.setDue(Array(cards.prefix(90)), days: "4") }), ("löschen", { try $0.removeNotes(notes) }),
            ("Feld dazu", { try $0.saveNoteType(changed { $0.fields.insert(.init(name: "Z"), at: 0) }) }), ("Feld weg", { try $0.saveNoteType(changed { $0.fields.removeLast() }) }), ("Vorlage dazu", { try $0.saveNoteType(changed { $0.templates.append(.init(name: "R", front: "{{\(type.fields[1].name)}} r", back: "{{FrontSide}}")) }) }),
            ("CSS", { try $0.saveNoteType(changed { $0.css = "x" }) }), ("Typ kopieren", { _ = try $0.addNoteType(changed { $0.name = "K" }, like: big) }), ("Typ löschen", { try $0.removeNoteType(big) }),
            ("Profil", { try $0.assignPreset($0.presets(for: 1).all.map(\.config.id).max()!, to: $0.deckPaths().map($0.deckID)) }), ("Text", { core in _ = try core.importText(csv, core.inspect(text: csv, type: big), deck: 1, job: CoreJob()) })
        ]
        for (name, work) in steps {
            let before = try copy(); try work(b.core); let after = try copy()
            XCTAssertNotEqual(before, after, name)
            try b.core.undo(); same(before, try copy(), "\(name) widerrufen"); try b.core.redo(); same(after, try copy(), "\(name) wiederholt"); try b.core.undo(); same(before, try copy(), "\(name) nochmal widerrufen")
        }
        try b.core.close()
    }

    // MARK: Dateien

    static let texts: [(String, String)] = [
        ("komma", "Frage,Antwort\nZwei,\"mit, Komma\"\n"), ("strichpunkt", "a;b;tag1 tag2\nc;d;\n"), ("tab", "a\tb\nc\td\n"), ("senkrecht", "a|b\nc|d"), ("doppelpunkt", "a:b\nc:d"), ("leer", "a b\nc d"), ("eine Spalte", "nur\neins\n"),
        ("umbruch", "a;\"zwei\nZeilen\"\nb;\"mit \"\"Anführung\"\"\"\n"), ("html", "a;<b>fett</b>\nb;x<br>y"), ("kein html", "a < b;c & d\n\"'x'\";\"q\"\"\""), ("marke", "\u{feff}a;b\nc;d"), ("marke kopf", "\u{feff}#separator:tab\na\tb"),
        ("kopf", "#separator:Semicolon\n#html:true\n#tags:alle zwei\n#deck:Neuer Stapel::Kapitel\na;<i>b</i>\n"), ("kopf zeichen", "#separator:|\na|b;c"), ("spaltennamen", "#separator:comma\n#columns:Back,Front,Extra\nhinten,vorn,x"), ("typ spalte, eigen", "#separator:tab\n#notetype column:1\n#deck column:2\n#tags column:5\nBasic\tX::Y\tv\th\tt1 t2\nCloze\tX\t{{c1::l}}\tr\t\nFehlt\tX\ta\tb\t"),
        ("kennung", "#separator:tab\n#guid column:1\nabc\tv\th\nabc\tv2\th2\n\tv3\th3"), ("alte tags", "tags:eins zwei\na;b\nc;d"), ("kommentar", "# nur so\na;b\n#mitte\nc;d"), ("überhang", "#separator:,\n#html:false,,\na,<b>"), ("leere zeilen", "a;b\n\n\nc;d\n"), ("verschieden lang", "a;b;c;d\ne\nf;g"), ("leeres feld", ";b\n\"\";c\n <br> ;d\nx;"),
        ("behalten", "#if matches:keep current\na;b\nNeu 1;c"), ("beide", "#if matches:keep both\na;b\na;b2"), ("umfang", "#match scope:notetype + deck\na;b"), ("unbekannt", "#quatsch:1\n#deck:\n#notetype:Gibts Nicht\na;b"), ("doppelt", "gleich;1\ngleich;2\nGleich;3"), ("windows", "a;b\r\nc;d\r\n"), ("nichts", ""), ("nur kopf", "#separator:tab\n"), ("umlaute", "e\u{301}é;ü\u{308}\n解剖;東京"), ("steuer", "a\u{1};b\u{b}c\td")
    ]
    func testTexte() throws {
        let (a, b) = try pair("klein"); try a.core.open(a.place)
        // Etwas, das die Dateien wiederfinden.
        let basic = try a.core.noteTypes().first { ["Basic", "Einfach"].contains($0.name) }!.id, cloze = try a.core.noteTypes().first { ["Cloze", "Lückentext"].contains($0.name) }!.id
        _ = try a.core.addNotes([NewNote(typeID: basic, deckID: 1, fields: ["a", "alt"], tags: ["vorher"]), NewNote(typeID: basic, deckID: try a.core.addDeck(path: "Weit"), fields: ["<b>a</b>", "alt 2"]), NewNote(typeID: basic, deckID: 1, fields: ["c", "d"])])
        try a.core.close()
        let origin = base.appending(path: "ausgang.anki2"); try FileManager.default.copyItem(at: a.place.file, to: origin)
        // Steht der Stapel in einer Spalte, hielt die App mit Ankis Kern ihn bisher für ein Feld. Karto macht das richtig.
        for (name, text) in Self.texts where !name.hasSuffix("eigen") { for type in [nil, basic, cloze] { for target in [Int64(1), 0] {
            for side in [a, b] { for file in ["collection.anki2", "collection.anki2-wal", "collection.anki2-shm"] { try? FileManager.default.removeItem(at: side.root.appending(path: file)) }; try FileManager.default.copyItem(at: origin, to: side.place.file); try side.core.open(side.place) }
            let file = base.appending(path: "\(UUID().uuidString).csv"), label = "\(name), Typ \(type.map(String.init) ?? "offen"), Ziel \(target)", start = Int64(Date.now.timeIntervalSince1970 * 1000); try Data(text.utf8).write(to: file)
            settle()
            func run(_ core: any EditingCore) -> String {
                result { () -> String in
                    let plan = try core.inspect(text: file, type: type), seen = "\(plan.preview) \(plan.type) \(plan.deck)"
                    let counts = try core.importText(file, plan, deck: target == 0 ? plan.deck : target, job: CoreJob())
                    return "\(seen) neu \(counts.new) geändert \(counts.updated) gleich \(counts.same)"
                }.0 ?? "Fehler"
            }
            check("Text einlesen", run(a.core), run(b.core), label)
            try a.core.close(); try b.core.close()
            // Wann ein neuer Lerntag zuerst bemerkt wird, ist verschieden und ohne Folgen.
            func dump(_ side: Side) throws -> [String: [String]] { var d = try Dateivergleich.dump(side.place.file, since: start); d["Einstellungen"]?.removeAll { $0.hasPrefix("lastUnburied") }; return d }
            same(try dump(a), try dump(b), label)
        } } }
        for name in names("klein", "mittel") {
            let (a, b) = try pair(name); try a.core.open(a.place); try b.core.open(b.place)
            for deck in [nil] + (try a.core.deckPaths().prefix(12).map { Optional(try a.core.deckID(path: $0)) }) {
                let files = [a, b].map { $0.root.appending(path: "aus.txt") }
                try a.core.exportText(to: files[0], deck: deck, job: CoreJob()); try b.core.exportText(to: files[1], deck: deck, job: CoreJob())
                let x = try String(contentsOf: files[0], encoding: .utf8), y = try String(contentsOf: files[1], encoding: .utf8)
                check("Text ausgeben", x == y ? "" : String(x.prefix(600)), x == y ? "" : String(y.prefix(600)), "\(name) Stapel \(deck ?? 0)")
            }
            try a.core.close(); try b.core.close()
        }
    }

    /// Beide Kerne packen, beide lesen. In einer leeren Sammlung muss viermal dasselbe ankommen.
    func testPaketeAusgeben() throws {
        for name in names("klein", "mittel") {
            let (a, b) = try pair(name); try a.core.open(a.place)
            let cards = try a.core.search("", sort: "noteCrt", reverse: false), path = try a.core.deckPaths().sorted().first { $0.contains("::") } ?? "Default"
            try Data("eins".utf8).write(to: a.place.media.appending(path: "bild 1.png")); try Data("zwei".utf8).write(to: a.place.media.appending(path: "_stil.css")); try Data("drei".utf8).write(to: a.place.media.appending(path: "fremd.png"))
            for file in try FileManager.default.contentsOfDirectory(atPath: a.place.media.path) { try? FileManager.default.copyItem(at: a.place.media.appending(path: file), to: b.place.media.appending(path: file)) }
            let type = try a.core.noteTypes().first { $0.count > 0 }!.id; var styled = try a.core.noteType(type); styled.css += "\n@import url('_stil.css');"; try a.core.saveNoteType(styled)
            try a.core.updateNotes(a.core.notes(of: Array(cards.prefix(3))).map { let n = try a.core.note($0); return Note(id: n.id, typeID: n.typeID, tags: n.tags + ["marked", "Leech", "bleibt"], fields: n.fields.map { $0 + "<img src=\"bild 1.png\"><img src=\"fehlt.png\">" }) })
            try a.core.flag(Array(cards.prefix(9)), 2); _ = try a.core.addSearchDeck(name: "Auswahl", search: "deck:\"\(path)\" is:review", limit: 20, weakestFirst: false)
            let deck = try a.core.deckID(path: path), practice = try a.core.deckID(path: "Auswahl")
            try a.core.close(); try? FileManager.default.removeItem(at: b.place.file); try FileManager.default.copyItem(at: a.place.file, to: b.place.file)
            for target in [nil, deck, practice] { for progress in [true, false] { for options in [true, false] {
                let label = "\(name) Ziel \(target ?? 0) Lernstand \(progress) Optionen \(options)"
                let files = try [a, b].enumerated().map { i, side in
                    let file = base.appending(path: "p\(i)-\(UUID().uuidString).apkg"); try side.core.open(side.place); defer { try? side.core.close() }
                    try side.core.exportPackage(to: file, deck: target, progress: progress, options: options, media: true, job: CoreJob()); return file
                }
                let start = Int64(Date.now.timeIntervalSince1970 * 1000); var dumps: [[String: [String]]] = [], media: [[String]] = []
                for file in files { for own in [false, true] {
                    let core: any EditingCore = own ? KartoLearningCore() : try AnkiLearningCore(languages: ["en"]), side = Side(base.appending(path: UUID().uuidString), core)
                    try FileManager.default.createDirectory(at: side.place.media, withIntermediateDirectories: true); let empty = try AnkiLearningCore(languages: ["en"]); try empty.open(side.place); try empty.close()
                    try core.open(side.place); settle(); let counts = result { try core.importPackage(file, progress: progress, options: options) }; try core.close()
                    var dump = try Dateivergleich.dump(side.place.file, since: start); dump["Einstellungen"]?.removeAll { $0.hasPrefix("localOffset") || $0.hasPrefix("rollover") || $0.hasPrefix("lastUnburied") }; dump["Zahlen"] = ["\(counts)"]; dumps.append(dump); media.append(try FileManager.default.contentsOfDirectory(atPath: side.place.media.path).sorted())
                } }
                for i in 1..<4 { same(dumps[0], dumps[i], "\(label): \(["", "Anki schreibt, Karto liest", "Karto schreibt, Anki liest", "Karto schreibt, Karto liest"][i])"); check("Medien im Paket", "\(media[0])", "\(media[i])", label) }
            } } }
        }
    }

    // MARK: Zahlen

    func testZahlen() throws {
        for name in names("klein", "mittel", "gross") {
            let (a, b) = try pair(name); try a.core.open(a.place); try b.core.open(b.place)
            let cards = try a.core.search("", sort: "noteCrt", reverse: false)
            for core in [a.core, b.core] as [any EditingCore] { settle(); try core.suspend(Array(cards.prefix(30)), .suspend); try core.suspend(Array(cards.dropFirst(50).prefix(20)), .bury) }
            let searches = ["", "deck:\"Fach 001\"", "is:review", "deck:nichts", "tag:leech", "is:new", "rated:30", "prop:ivl>21", "flag:1", "is:suspended"]
            for days in [365, 30, 0] { for (i, (x, y)) in zip(try a.core.figures(searches, days: days), try b.core.figures(searches, days: days)).enumerated() {
                func list<T>(_ d: [Int: T]) -> String { d.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: ", ") }
                let label = "\(name) \(searches[i]) \(days)"
                check("Bestand", "\(x.counts)", "\(y.counts)", label); check("Tageszeit", "\(x.month) \(x.quarter) \(x.year)", "\(y.month) \(y.quarter) \(y.year)", label); check("Abstände", list(x.intervals), list(y.intervals), label)
                check("Antworten", list(x.study.answers) + list(x.study.milliseconds) + list(x.study.upcoming), list(y.study.answers) + list(y.study.milliseconds) + list(y.study.upcoming), label)
            } }
            for id in stride(from: 0, to: cards.count, by: max(1, cards.count / 150)).map({ cards[$0] }) {
                func text(_ f: CardFacts) -> String { "\(f.deck) \(f.type) \(f.added) \(f.reviews) \(f.lapses) \(f.interval) \(f.stability.map { String(format: "%.3g", $0) } ?? "-") \(f.difficulty.map { String(format: "%.3f", $0) } ?? "-") \(f.recall.map { String(format: "%.3f", $0) } ?? "-") \(f.log.map { "\($0.time) \($0.rating) \(Int($0.seconds.rounded()))" })" }
                check("Kartendetails", text(try a.core.facts(of: id)), text(try b.core.facts(of: id)), "\(name) \(id)")
            }
            let current = try a.core.presets(for: 1).all.first!.config.config.fsrsParams
            for search in ["", "-is:suspended", "deck:\"Fach 001\"", "deck:nichts"] { for steps in [0, 1, 3] { for start in [current, []] {
                let x = try a.core.optimize(search, current: start, relearnSteps: steps, job: CoreJob()), y = try b.core.optimize(search, current: start, relearnSteps: steps, job: CoreJob())
                let near = x.params.count == y.params.count && zip(x.params, y.params).allSatisfy { abs($0 - $1) <= 1e-3 * max(1, abs($0)) }
                check("Optimieren", "\(x.reviews) \(near ? "" : "\(x.params)")", "\(y.reviews) \(near ? "" : "\(y.params)")", "\(name) \(search) \(steps) \(start.count)")
            } } }
            try a.core.close(); try b.core.close()
        }
    }

    // MARK: Wartung

    func testReparieren() throws {
        let damage: [(String, String)] = [
            ("gesund", ""), ("Position", "update cards set due = 2000005 where type = 0"), ("fällig zu weit", "update cards set due = 200000 where queue = 2 and id % 3 = 0"), ("Komma", "update cards set ivl = 1.5 where id % 5 = 0"), ("odue", "update cards set odue = 7 where queue = 2"), ("ord", "update cards set ord = 40000 where id % 7 = 0"),
            ("ohne Notiz", "delete from notes where id % 9 = 0"), ("ohne Stapel", "update cards set did = 123456 where id % 4 = 0"), ("falscher Heimatstapel", "update cards set odid = 1, odue = 3 where id % 6 = 0"), ("ohne Typ", "delete from notetypes where id = (select mid from notes group by mid order by count(*) desc limit 1)"),
            ("doppelte Karte", "insert into cards select id + 5000000, nid, did, ord, mod, usn, type, queue, due, ivl, factor, reps, lapses, left, odue, odid, flags, data from cards where id % 8 = 0"), ("ohne Vorlage", "update cards set ord = 5 where id % 11 = 0"), ("Felder fehlen", "update notes set flds = 'nur eins' where id % 5 = 0"), ("Felder zu viel", "update notes set flds = flds || char(31) || 'mehr' || char(31) || 'noch' where id % 5 = 0"),
            ("Text", "update notes set flds = cast(x'61ff62' as text) || char(31) || 'b' where id = (select min(id) from notes)"), ("Verlauf", "update revlog set ivl = 3.7, time = -5 where id % 10 = 0"), ("Verlauf Art", "update revlog set type = 0, time = 0, ease = 0 where id % 50 = 0"), ("Oberstapel", "delete from decks where name not like '%' || char(31) || '%' and id <> 1"),
            ("Zukunft", "update notes set id = id + 99999999999 where id % 13 = 0; update cards set nid = nid + 99999999999 where nid % 13 = 0"), ("Prüfsumme", "update notes set csum = 1, sfld = 'x' where id % 3 = 0"), ("Tags", "insert or ignore into tags values ('verwaist', 0, 0, null); update notes set tags = ' neu::Wort a ' where id % 4 = 0"), ("lrt", "update cards set data = json_remove(data, '$.lrt') where data <> '' and id % 2 = 0"), ("Position weiter", "update config set val = '1' where key = 'nextPos'")
        ]
        for (name, sql) in damage {
            let (a, b) = try pair("klein")
            for side in [a, b] { if !sql.isEmpty { let db = try SQLiteFile(side.place.file, readOnly: false); try db.run(sql) } }
            let start = Int64(Date.now.timeIntervalSince1970 * 1000); settle()
            let client = (a.core as! AnkiLearningCore); try a.core.open(a.place); try b.core.open(b.place)
            let x = result { try client.client.checkDatabase().problems.count }, y = result { try b.core.repair().count }
            // An unlesbaren Zeichen scheitert Ankis Prüfung hier selbst. Dann zählt nur, dass danach alles in Ordnung ist.
            if x.0 != nil { check("Zahl der Meldungen", "\(x)", "\(y)", name) }
            check("Zweiter Lauf", "[]", "\(result { try b.core.repair() }.0 ?? ["Fehler"])", name)
            try a.core.close(); try b.core.close()
            func dump(_ side: Side) throws -> [String: [String]] { var d = try Dateivergleich.dump(side.place.file, since: start); d["Einstellungen"]?.removeAll { $0.hasPrefix("lastUnburied") }; return d }
            // Ein verlorener Typ behält bei Karto seine Kennung, Anki vergibt eine neue. Beides ist in Ordnung.
            if x.0 != nil, name != "ohne Typ" { same(try dump(a), try dump(b), name) }
            let judge = try AnkiLearningCore(languages: ["en"]); try judge.open(b.place); check("Datenbankprüfung", "[]", "\(try judge.client.checkDatabase().problems)", name); try judge.close()
        }
    }

    // MARK: Tempo

    func testTempoBearbeiten() throws {
        for name in names("mittel", "gross") {
            let (a, b) = try pair(name); try a.core.open(a.place); try b.core.open(b.place)
            let cards = try a.core.search("", sort: "noteCrt", reverse: false), notes = try a.core.notes(of: Array(cards.prefix(1_400))), thousand = Array(notes.prefix(1_000)), big = try a.core.noteTypes().max { $0.count < $1.count }!.id, type = try a.core.noteType(big)
            func time(_ what: String, runs: Int = 5, after: (Side) throws -> Void = { _ in }, _ work: (Side) throws -> Void) throws {
                var lines: [Double] = []
                for side in [a, b] { var values: [Double] = []; for _ in 0..<runs { let t = ContinuousClock.now; try work(side); values.append(t.duration(to: .now) / .microseconds(1) / 1000); try after(side) }; lines.append(values.sorted()[runs / 2]) }
                let slow = lines[1] > lines[0] * 1.1 && lines[1] - lines[0] > 5
                print("TEMPO \(name)|\(what)|\(String(format: "%.1f|%.1f", lines[0], lines[1]))|\(slow ? "ZU LANGSAM" : "ok")"); XCTAssertFalse(slow, "\(name) \(what)")
            }
            let undo: (Side) throws -> Void = { try $0.core.undo() }
            var k = 0
            try time("Notiz speichern", runs: 20) { side in k += 1; var n = try side.core.note(thousand[5]); n.fields[0] = "Neu \(k)"; try side.core.updateNotes([n]) }
            try time("1.000 Notizen speichern") { side in k += 1; try side.core.updateNotes(thousand.map { var n = try side.core.note($0); n.fields[0] = "N \(k) \($0)"; return n }) }
            try time("1.000 Notizen anlegen", after: undo) { side in _ = try side.core.addNotes((0..<1_000).map { i in NewNote(typeID: big, deckID: 1, fields: type.fields.map { _ in "Frage \(i)" }) }) }
            try time("1.000 Notizen taggen", after: undo) { side in k += 1; try side.core.tag(notes: thousand, "t\(k)", remove: false) }
            try time("200 Karten fällig", after: undo) { try $0.core.setDue(Array(cards.prefix(200)), days: "3") }
            try time("Vorschau", runs: 50) { _ = try $0.core.render(Note(typeID: big, fields: type.fields.map { _ in "Text" }), ordinal: 0, type: type) }
            try time("CSS ändern") { side in k += 1; var t = type; t.css += "\(k)"; try side.core.saveNoteType(t) }
            try time("Feld dazu", runs: 3, after: undo) { side in var t = type; t.fields.append(.init(name: "Z")); try side.core.saveNoteType(t) }
            try time("Kartendetails", runs: 30) { side in k += 1; _ = try side.core.facts(of: cards[(k * 37) % cards.count]) }
            let searches = [""] + (try a.core.deckPaths().prefix(6).map { try a.core.searchTerm(deck: $0) })
            try time("Analyse") { _ = try $0.core.figures(searches, days: 365) }
            try time("Paket mit Lernstand", runs: 3) { try $0.core.exportPackage(to: $0.root.appending(path: "t.apkg"), deck: nil, progress: true, options: true, media: false, job: CoreJob()) }
            try time("Text ausgeben") { try $0.core.exportText(to: $0.root.appending(path: "t.txt"), deck: nil, job: CoreJob()) }
            let csv = base.appending(path: "t.csv"); try (0..<10_000).map { "Wort \($0);Antwort \($0) mit etwas Text" }.joined(separator: "\n").write(to: csv, atomically: true, encoding: .utf8)
            try time("Text mit 10.000 Zeilen", runs: 3, after: undo) { side in _ = try side.core.importText(csv, side.core.inspect(text: csv, type: big), deck: 1, job: CoreJob()) }
            try time("Optimieren", runs: 3) { _ = try $0.core.optimize("-is:suspended", current: [], relearnSteps: 1, job: CoreJob()) }
            try time("Datenbank prüfen", runs: 3) { _ = try $0.core.repair() }
            try a.core.close(); try b.core.close()
        }
    }
}
#endif
