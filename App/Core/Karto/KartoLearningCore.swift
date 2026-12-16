import Foundation
import KartoCore

/// Kartos eigener Kern hinter der Schnittstelle, siehe PLAN-KERN.md. Kommt ganz ohne Ankis Kern aus.
final class KartoLearningCore: LearningCore, @unchecked Sendable {
    let name = "karto"
    let engine = KartoEngine()
    private let lock = NSRecursiveLock()
    private(set) var place: CollectionPlace?
    /// So heißt der Stapel für zusätzliche Runden.
    var sessionName = L("Zusätzliche Runde")

    private func locked<T>(_ work: () throws -> T) rethrows -> T { lock.lock(); defer { lock.unlock() }; return try work() }
    /// Ruft den Kern auf und übersetzt seine Fehler in Sätze für den Nutzer.
    func run(_ method: String, _ input: some Encodable = Nothing()) throws { try named { try engine.run(method, input) } }
    func call<T: Decodable>(_ method: String, _ input: some Encodable = Nothing(), as type: T.Type = T.self) throws -> T { try named { try engine.call(method, input, as: type) } }
    /// `free` arbeitet ohne die Sperre, für einen zweiten Kern daneben.
    func named<T>(free: Bool = false, _ work: () throws -> T) throws -> T {
        do { return free ? try work() : try locked(work) } catch let error as KartoCoreError {
            let text: String? = switch error.code {
            case "noCards": L("Dafür gibt es gerade keine Karten.")
            case "corrupt": L("Die Datei ist beschädigt oder kein Lernkarten-Paket.")
            case "cancelled": L("Abgebrochen")
            case "tooNew": L("Die Datei stammt aus einer neueren Version.")
            case "clock": L("Die Datei enthält Daten aus der Zukunft. Prüfe die Uhrzeit des Geräts.")
            case "invalid": L("Das geht so nicht: \(error.message)")
            default: nil
            }
            throw text.map { KartoCoreError(code: error.code, message: $0) } ?? error
        }
    }
    struct Nothing: Encodable {}
    private struct NewID: Decodable { let id: Int64 }

    // MARK: Sammlung

    func open(_ place: CollectionPlace) throws {
        try locked {
            struct New: Encodable { let path, language: String }
            if FileManager.default.fileExists(atPath: place.file.path) { try run("open", ["path": place.file.path]) }
            else { try run("create", New(path: place.file.path, language: Language.current)) }
            self.place = place
        }
    }
    func close() throws { try locked { guard place != nil else { return }; place = nil; try run("close") } }
    func backup(to folder: URL, force: Bool) throws {
        struct Input: Encodable { let folder: String, force: Bool }
        try run("backup", Input(folder: folder.path, force: force))
    }
    func exportCollection(to file: URL, media: Bool) throws {
        struct Input: Encodable { let target, collection: String, media: String? }
        try locked {
            guard let place else { throw KartoCoreError.closed }
            try close()
            try run("exportCollection", Input(target: file.path, collection: place.file.path, media: media ? place.media.path : nil))
        }
    }
    func replaceCollection(_ place: CollectionPlace, with file: URL) throws { try run("replaceCollection", ["file": file.path, "collection": place.file.path, "media": place.media.path]) }
    func inspect(package: URL) throws -> PackageSummary {
        struct Found: Decodable { struct Deck: Decodable { let id: Int64, name: String, total: Int }; let decks: [Deck], cards, notes, media: Int, hasProgress: Bool }
        // Eigener Zugriff: Die offene Sammlung bleibt davon unberührt.
        let found = try KartoEngine().call("inspect", ["file": package.path], as: Found.self)
        return PackageSummary(decks: found.decks.map { .init(id: $0.id, name: $0.name, total: $0.total) }, cards: found.cards, notes: found.notes, media: found.media, hasProgress: found.hasProgress)
    }
    func importPackage(_ file: URL, progress: Bool, options: Bool) throws -> ImportCounts {
        struct Input: Encodable { let file, media: String, progress, options: Bool }
        struct Counts: Decodable { let new, updated, same: Int }
        return try locked {
            guard let place else { throw KartoCoreError.closed }
            let counts = try call("importPackage", Input(file: file.path, media: place.media.path, progress: progress, options: options), as: Counts.self)
            return ImportCounts(new: counts.new, updated: counts.updated, same: counts.same)
        }
    }

    // MARK: Stapel

    private struct Node: Decodable { let id: Int64, name: String, level, new, learn, due, total: Int, filtered: Bool, children: [Node] }
    private struct Nodes: Decodable { let items: [Node]; init(from decoder: any Decoder) throws { items = try [Node](from: decoder) } }
    func tree(at date: Date) throws -> [DeckNode] {
        try call("tree", ["at": Int64(date.timeIntervalSince1970)], as: Nodes.self).items.map(Self.node)
    }
    func trees(at dates: [Date]) throws -> [[DeckNode]] { try call("trees", ["at": dates.map { Int64($0.timeIntervalSince1970) }], as: [Nodes].self).map { $0.items.map(Self.node) } }
    private static func node(_ n: Node) -> DeckNode { DeckNode(id: n.id, name: n.name.components(separatedBy: "::").last ?? n.name, level: n.level, new: n.new, learn: n.learn, due: n.due, total: n.total, filtered: n.filtered, children: n.children.map(node))
    }
    private struct Timing: Decodable { let day: Int, nextDay: Int64 }
    func today() throws -> StudyDayInfo { let t = try call("timing", as: Timing.self); return StudyDayInfo(number: t.day, next: Date(timeIntervalSince1970: TimeInterval(t.nextDay))) }
    func deckPaths() throws -> [String] { try call("deckPaths", as: [String: [String]].self)["paths"] ?? [] }
    func deckID(path: String) throws -> Int64 { try call("deckID", ["path": path], as: NewID.self).id }
    func addDeck(path: String) throws -> Int64 { try call("addDeck", ["path": path], as: NewID.self).id }
    func renameDeck(_ id: Int64, to path: String) throws { struct Input: Encodable { let deck: Int64, path: String }; try run("renameDeck", Input(deck: id, path: path)) }
    func removeDecks(_ ids: [Int64]) throws { try run("removeDecks", ["decks": ids]) }
    func moveDecks(_ ids: [Int64], under parent: Int64) throws { struct Input: Encodable { let decks: [Int64], parent: Int64 }; try run("moveDecks", Input(decks: ids, parent: parent)) }
    func details(of deck: Int64) throws -> DeckDetails {
        struct Stored: Decodable { struct Today: Decodable { let limit, day: Int }; let filtered: Bool, preset: Int64?, newLimit: Int?, newToday, reviewToday: Today?, text: String, search: String? }
        let d = try call("details", ["deck": deck], as: Stored.self)
        return DeckDetails(newLimit: d.newLimit, newToday: d.newToday.map { .init(limit: $0.limit, day: $0.day) }, reviewToday: d.reviewToday.map { .init(limit: $0.limit, day: $0.day) },
                           text: d.text, preset: d.preset, search: d.search, filtered: d.filtered)
    }
    func describe(_ deck: Int64, _ text: String) throws { struct Input: Encodable { let deck: Int64, text: String }; try run("describe", Input(deck: deck, text: text)) }
    func setTodayLimits(_ deck: Int64, new: Int?, review: Int?, day: Int) throws { 
        struct Input: Encodable { let deck: Int64, new, review: Int?, day: Int }
        try run("setTodayLimits", Input(deck: deck, new: new, review: review, day: day))
    }
    func allowMoreNew(_ deck: Int64, by count: Int, day: Int) throws { struct Input: Encodable { let deck: Int64, by, day: Int }; try run("allowMoreNew", Input(deck: deck, by: count, day: day)) }
    func startedToday(_ deck: Int64) throws -> Int { try call("startedToday", ["deck": deck], as: [String: Int].self)["new"] ?? 0 }

    // MARK: Optionen

    func presets(for deck: Int64) throws -> PresetList { try call("presets", ["deck": deck], as: StoredPresets.self).list }
    func savePreset(_ change: PresetChange) throws {
        struct Item: Encodable { let id: Int64, name: String, config: StoredConfig }
        struct Limits: Encodable { let new, review, newToday, reviewToday: UInt32? }
        struct Input: Encodable { let deck: Int64, preset: Item, limits: Limits, newIgnoresReviews, parentLimits, fsrs, children: Bool, removed: [Int64] }
        let limits = change.limits
        try run("savePreset", Input(deck: change.deck, preset: Item(id: change.preset.id, name: change.preset.name, config: StoredConfig(change.preset.config)),
                                    limits: Limits(new: limits.new, review: limits.review, newToday: limits.newToday, reviewToday: limits.reviewToday),
                                    newIgnoresReviews: change.newIgnoresReviews, parentLimits: change.parentLimits, fsrs: change.fsrs, children: change.children, removed: change.removed))
    }
    func timeRules() throws -> TimeRules {
        func number(_ key: String) throws -> Int? { try value(key).flatMap { try? JSONDecoder().decode(Int.self, from: $0) } }
        return TimeRules(dayStart: try number("rollover") ?? 4, learnAheadMinutes: (try number("collapseTime") ?? 1200) / 60)
    }
    func setTimeRules(_ rules: TimeRules) throws { try run("setTimeRules", ["dayStart": rules.dayStart, "learnAheadMinutes": rules.learnAheadMinutes]) }
    func value(_ key: String) throws -> Data? {
        let data = try locked { try engine.raw("configGet", ["key": key]) }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any], let value = object["value"], !(value is NSNull) else { return nil }
        return try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
    }
    func setValue(_ key: String, _ json: Data, undoable: Bool) throws {
        struct Input: Encodable { let key: String, value: AnyJSON, undoable: Bool }
        try run("configSet", Input(key: key, value: JSONDecoder().decode(AnyJSON.self, from: json), undoable: undoable))
    }

    // MARK: Lernen

    func select(deck: Int64) throws { try run("select", ["deck": deck]) }

    private struct Queue: Decodable { struct Item: Decodable { let card: StoredCard, labels: [Label], token: UInt64 }; let new, learn, due: Int, card: Item? }
    private struct Label: Decodable { let value: Double, unit: String }
    func next() throws -> StudyQueue {
        let queue = try call("next", as: Queue.self)
        return StudyQueue(new: queue.new, learn: queue.learn, due: queue.due, card: queue.card.map { NextCard(card: $0.card.card, intervals: $0.labels.map(Self.text), ticket: $0.token) })
    }
    /// Beschriftung der Knöpfe, so wie die App sie bisher zeigt.
    private static func text(_ label: Label) -> String {
        // Beim Üben ohne Wertung ist die Karte damit für diese Runde fertig.
        if label.value == 0 { return Language.current == "de" ? "(Ende)" : "(end)" }
        let value = label.value, number = value.formatted(.number.precision(.fractionLength(0...1)).grouping(.never).locale(Locale(identifier: Language.current == "de" ? "de_DE" : "en_US_POSIX")))
        guard Language.current == "de" else { return number + ["s": "s", "m": "m", "h": "h", "d": "d", "mo": "mo", "y": "y"][label.unit, default: label.unit] }
        return "\(number)\u{a0}" + (["s": "Sek", "m": "Min", "h": "Std", "d": value == 1 ? "Tag" : "Tage", "mo": "Mon", "y": value == 1 ? "Jahr" : "Jahre"][label.unit] ?? label.unit)
    }
    func answer(_ card: NextCard, _ rating: Rating, at: Date, milliseconds: Int) throws {
        guard let token = card.ticket as? UInt64 else { throw KartoCoreError.closed }
        struct Input: Encodable { let card: Int64, token: UInt64, rating: Int, at: Int64, taken: Int }
        func send(_ token: UInt64) throws { try engine.run("answer", Input(card: card.card.id, token: token, rating: rating.rawValue, at: Int64(at.timeIntervalSince1970 * 1000), taken: milliseconds)) }
        try locked {
            do { try send(token) } catch let error as KartoCoreError where error.code == "modified" {
                // Dazwischen hat sich die Sammlung geändert. Liegt dieselbe Karte unverändert obenauf, gilt die Antwort trotzdem.
                guard let top = try next().card, top.card == card.card, let fresh = top.ticket as? UInt64 else { throw error }
                try send(fresh)
            }
        }
    }
    func finished() throws -> FinishedInfo {
        struct Info: Decodable { let userBuried, programBuried: Int }
        let info = try call("finished", as: Info.self)
        return FinishedInfo(buried: info.userBuried + info.programBuried > 0)
    }
    func unbury(deck: Int64) throws { try run("unbury", ["deck": deck]) }
    func render(card: Int64) throws -> RenderedCard { try call("render", ["card": card], as: StoredRendering.self).card }
    func compare(expected: String, typed: String) throws -> String { try call("compare", ["expected": expected, "typed": typed], as: [String: String].self)["html"] ?? "" }
    func startExtra(_ mode: StudyMode, amount: Int, deck: Int64) throws -> Int64 {
        struct Input: Encodable { let mode: String, amount: Int, deck: Int64, sessionName: String }
        let name = switch mode { case .new: "new"; case .review: "review"; case .forgot: "forgot"; case .ahead: "ahead"; case .all: "all" }
        return try call("extra", Input(mode: name, amount: amount, deck: deck, sessionName: sessionName), as: [String: Int64].self)["deck"] ?? deck
    }
    func addSearchDeck(name: String, search: String, limit: Int, weakestFirst: Bool) throws -> Int64 {
        struct Input: Encodable { let name, search: String, limit, order: Int }
        return try call("searchDeck", Input(name: name, search: search, limit: limit, order: weakestFirst ? 8 : 0), as: [String: Int64].self)["deck"] ?? 0
    }

    // MARK: Karten

    func search(_ query: String, sort: String?, reverse: Bool) throws -> [Int64] { 
        struct Input: Encodable { let query: String, sort: String?, reverse: Bool }
        return try call("search", Input(query: query, sort: sort, reverse: reverse), as: [String: [Int64]].self)["ids"] ?? []
    }
    func searchTerm(deck path: String) throws -> String { try call("searchTerm", ["path": path], as: [String: String].self)["text"] ?? "" }
    func card(_ id: Int64) throws -> Card { try call("card", ["id": id], as: StoredCard.self).card }
    func note(_ id: Int64) throws -> Note {
        struct Stored: Decodable { let id, type: Int64, tags, fields: [String] }
        let note = try call("note", ["id": id], as: Stored.self)
        return Note(id: note.id, typeID: note.type, tags: note.tags, fields: note.fields)
    }
    func tags() throws -> [String] { try call("tags", as: [String: [String]].self)["tags"] ?? [] }
    func noteTypes() throws -> [NoteTypeInfo] {
        struct Stored: Decodable { struct Item: Decodable { let id: Int64, name: String, count: Int }; let types: [Item] }
        return try call("noteTypes", as: Stored.self).types.map { NoteTypeInfo(id: $0.id, name: $0.name, count: $0.count) }
    }
    func addPlainNotes(_ notes: [[String]], deck: Int64) throws { struct Input: Encodable { let deck: Int64, notes: [[String]] }; try run("addNotes", Input(deck: deck, notes: notes)) }
    private struct CardsMode: Encodable { let cards: [Int64]; var mode: String?, flag: Int? }
    func suspend(_ cards: [Int64], _ mode: SuspendMode) throws { try run("suspend", CardsMode(cards: cards, mode: mode == .suspend ? "suspend" : "buryUser")) }
    func restore(_ cards: [Int64]) throws { try run("restore", CardsMode(cards: cards)) }
    func flag(_ cards: [Int64], _ flag: Int) throws { try run("flag", CardsMode(cards: cards, flag: flag)) }
    func move(cards: [Int64], to deck: Int64) throws { struct Input: Encodable { let cards: [Int64], deck: Int64 }; try run("moveCards", Input(cards: cards, deck: deck)) }
    func deleteNotes(of cards: [Int64]) throws { try run("deleteNotes", ["cards": cards]) }
    func reset(_ cards: [Int64]) throws { try run("reset", ["cards": cards]) }
    func graphs(_ search: String, days: Int) throws -> StudyGraphs { 
        struct Input: Encodable { let search: String, days: Int }
        return try call("graphs", Input(search: search, days: days), as: StoredGraphs.self).graphs
    }

    // MARK: Widerrufen

    func undoSteps() throws -> (undo: String, redo: String) {
        let steps = try call("undoStatus", as: [String: String].self)
        // Eigene Schritte bringen ihren Namen mit, die übrigen nennt der Kern mit einer Kennung.
        let names = ["answer": L("Antwort"), "flag": L("Markierung"), "suspend": L("Aussetzen"), "bury": L("Bis morgen zurückstellen"), "restore": L("Wieder lernen"),
                     "addDeck": L("Stapel anlegen"), "renameDeck": L("Stapel umbenennen"), "removeDecks": L("Stapel löschen"), "moveDecks": L("Stapel verschieben"), "updateDeck": L("Stapel ändern"),
                     "options": L("Optionen"), "timeRules": L("Optionen"), "addNotes": L("Karten anlegen"), "deleteNotes": L("Karten löschen"), "reset": L("Lernstand zurücksetzen"),
                     "moveCards": L("Karten verschieben"), "extra": L("Zusätzliche Runde"), "searchDeck": L("Zusätzliche Runde"), "config": L("Einstellung"),
                     "createNotes": L("Karten anlegen"), "updateNotes": L("Karte bearbeiten"), "tags": L("Tags ändern"), "setDue": L("Fälligkeit setzen"), "occlusion": L("Bild abdecken"),
                     "refill": L("Neu aufbauen"), "empty": L("Leeren"), "typeSave": L("Notiztyp ändern"), "typeAdd": L("Notiztyp anlegen"), "typeRemove": L("Notiztyp löschen"), "import": L("Importieren")]
        func name(_ key: String?) -> String { key.map { names[$0] ?? $0 } ?? "" }
        return (name(steps["undo"]), name(steps["redo"]))
    }
    func undo() throws { try run("undo") }
    func redo() throws { try run("redo") }
    func beginStep(_ name: String) throws -> UInt32 { try call("beginStep", ["name": name], as: [String: UInt32].self)["step"] ?? 0 }
    func mergeStep(_ step: UInt32) throws { try run("mergeStep", ["step": step]) }
    func link(with copy: SyncCopy, place: CollectionPlace) throws -> any SyncLink { KartoSyncLink(engine: engine, place: place, copy: copy) }
}

extension KartoCoreError { static let closed = KartoCoreError(code: "closed", message: "Die Sammlung ist geschlossen") }

// MARK: Formen der Antworten

private struct StoredCard: Decodable {
    let id, note, deck, home: Int64, ord: Int, modified: Int64, type, queue, due, homeDue, interval, reps, lapses, flags: Int
    var card: Card { Card(id: id, noteID: note, deckID: deck, homeDeckID: home, ordinal: ord, modified: modified, kind: type, queue: queue, due: due, homeDue: homeDue, interval: interval, reps: reps, lapses: lapses, flags: flags) }
}

struct StoredRendering: Decodable {
    struct Sound: Decodable { struct Speech: Decodable { let text, lang: String, speed: Float? }; let file: String?, tts: Speech?
        var sound: RenderedCard.Sound { tts.map { .speech(text: $0.text, language: $0.lang, speed: $0.speed ?? 1) } ?? .file(file ?? "") } }
    let question, answer, css: String, ord: Int, questionAudio, answerAudio: [Sound], expected: String?
    /// Der Kern meldet leere Karten und unbekannte Felder als Kennung, den Satz dazu kennt nur die App.
    private static func worded(_ html: String) -> String {
        html.replacing(/<div class="karto-empty">([^<]*)<\/div>/) { match in
            let text = switch match.1 {
            case "front": L("Die Vorderseite dieser Karte ist leer.")
            case "cloze": L("Diese Karte hat keine Lücke mehr.")
            default: L("Die Vorlage nennt ein Feld, das es nicht gibt: \(String(match.1.drop { $0 != ":" }.dropFirst()))")
            }
            return "<div class=\"karto-empty\">\(text)</div>"
        }
    }
    var card: RenderedCard { RenderedCard(question: Self.worded(question), answer: Self.worded(answer), css: css, ordinal: ord, questionAudio: questionAudio.map(\.sound), answerAudio: answerAudio.map(\.sound), expected: expected) }
}

struct StoredGraphs: Decodable {
    let answers: [String: [Int]], milliseconds, upcoming: [String: Int], month, year: [Int]
    var graphs: StudyGraphs {
        func byDay<T, U>(_ values: [String: T], _ map: (T) -> U) -> [Int: U] { .init(uniqueKeysWithValues: values.compactMap { key, value in Int(key).map { ($0, map(value)) } }) }
        func recall(_ v: [Int]) -> StudyGraphs.Recall { v.count == 2 ? .init(passed: v[0], failed: v[1]) : .init() }
        return StudyGraphs(answers: byDay(answers) { (v: [Int]) -> StudyGraphs.Day in v.count == 5 ? .init(learn: v[0], relearn: v[1], young: v[2], mature: v[3], filtered: v[4]) : .init() },
                           milliseconds: byDay(milliseconds) { $0 }, upcoming: byDay(upcoming) { $0 }, month: recall(month), year: recall(year))
    }
}

private struct StoredPresets: Decodable {
    struct Item: Decodable { let id: Int64, name: String, uses: Int, config: StoredConfig }
    struct Limits: Decodable { let new, review, newToday, reviewToday: UInt32? }
    let all: [Item], current: Int64, limits: Limits, newIgnoresReviews, parentLimits, fsrs: Bool
    var list: PresetList {
        let entries = all.map { PresetList.Entry(config: Preset(id: $0.id, name: $0.name, config: $0.config.config), uses: $0.uses) }
        return PresetList(all: entries, current: current, defaults: entries.first { $0.config.id == 1 }?.config ?? Preset(),
                          limits: DeckLimits(new: limits.new, review: limits.review, newToday: limits.newToday, reviewToday: limits.reviewToday),
                          newIgnoresReviews: newIgnoresReviews, parentLimits: parentLimits, fsrs: fsrs)
    }
}

private struct StoredConfig: Codable {
    let learnSteps, relearnSteps, fsrsParams, easyDaysPercentages: [Float]
    let newPerDay, reviewsPerDay, maximumReviewInterval, minimumLapseInterval, graduatingIntervalGood, graduatingIntervalEasy, leechThreshold, capAnswerTimeToSecs: UInt32
    let initialEase, easyMultiplier, hardMultiplier, lapseMultiplier, intervalMultiplier, desiredRetention, secondsToShowQuestion, secondsToShowAnswer: Float
    let newCardInsertOrder, leechAction, newMix, interdayLearningMix, newCardSortOrder, reviewOrder, newCardGatherPriority, questionAction, answerAction: Int
    let disableAutoplay, showTimer, skipQuestionWhenReplayingAnswer, buryNew, buryReviews, buryInterdayLearning, stopTimerOnAnswer, waitForAudio: Bool
    let paramSearch: String
    init(_ c: DeckConfig) {
        learnSteps = c.learnSteps; relearnSteps = c.relearnSteps; fsrsParams = c.fsrsParams; easyDaysPercentages = c.easyDaysPercentages; newPerDay = c.newPerDay
        reviewsPerDay = c.reviewsPerDay; maximumReviewInterval = c.maximumReviewInterval; minimumLapseInterval = c.minimumLapseInterval; graduatingIntervalGood = c.graduatingIntervalGood; graduatingIntervalEasy = c.graduatingIntervalEasy
        leechThreshold = c.leechThreshold; capAnswerTimeToSecs = c.capAnswerTimeToSecs; initialEase = c.initialEase; easyMultiplier = c.easyMultiplier; hardMultiplier = c.hardMultiplier
        lapseMultiplier = c.lapseMultiplier; intervalMultiplier = c.intervalMultiplier; desiredRetention = c.desiredRetention; secondsToShowQuestion = c.secondsToShowQuestion; secondsToShowAnswer = c.secondsToShowAnswer
        newCardInsertOrder = c.newCardInsertOrder.rawValue; leechAction = c.leechAction.rawValue; newMix = c.newMix.rawValue; interdayLearningMix = c.interdayLearningMix.rawValue; newCardSortOrder = c.newCardSortOrder.rawValue
        reviewOrder = c.reviewOrder.rawValue; newCardGatherPriority = c.newCardGatherPriority.rawValue; questionAction = c.questionAction.rawValue; answerAction = c.answerAction.rawValue; disableAutoplay = c.disableAutoplay
        showTimer = c.showTimer; skipQuestionWhenReplayingAnswer = c.skipQuestionWhenReplayingAnswer; buryNew = c.buryNew; buryReviews = c.buryReviews; buryInterdayLearning = c.buryInterdayLearning
        stopTimerOnAnswer = c.stopTimerOnAnswer; waitForAudio = c.waitForAudio; paramSearch = c.paramSearch
    }
    var config: DeckConfig {
        var c = DeckConfig()
        c.learnSteps = learnSteps; c.relearnSteps = relearnSteps; c.fsrsParams = fsrsParams; c.easyDaysPercentages = easyDaysPercentages
        c.newPerDay = newPerDay; c.reviewsPerDay = reviewsPerDay; c.maximumReviewInterval = maximumReviewInterval; c.minimumLapseInterval = minimumLapseInterval
        c.graduatingIntervalGood = graduatingIntervalGood; c.graduatingIntervalEasy = graduatingIntervalEasy; c.leechThreshold = leechThreshold; c.capAnswerTimeToSecs = capAnswerTimeToSecs
        c.initialEase = initialEase; c.easyMultiplier = easyMultiplier; c.hardMultiplier = hardMultiplier; c.lapseMultiplier = lapseMultiplier; c.intervalMultiplier = intervalMultiplier
        c.desiredRetention = desiredRetention; c.secondsToShowQuestion = secondsToShowQuestion; c.secondsToShowAnswer = secondsToShowAnswer
        c.newCardInsertOrder = .init(rawValue: newCardInsertOrder) ?? .due; c.leechAction = .init(rawValue: leechAction) ?? .suspend
        c.newMix = .init(rawValue: newMix) ?? .mixWithReviews; c.interdayLearningMix = .init(rawValue: interdayLearningMix) ?? .mixWithReviews
        c.newCardSortOrder = .init(rawValue: newCardSortOrder) ?? .template; c.reviewOrder = .init(rawValue: reviewOrder) ?? .day; c.newCardGatherPriority = .init(rawValue: newCardGatherPriority) ?? .deck
        c.questionAction = .init(rawValue: questionAction) ?? .showAnswer; c.answerAction = .init(rawValue: answerAction) ?? .buryCard
        c.disableAutoplay = disableAutoplay; c.showTimer = showTimer; c.skipQuestionWhenReplayingAnswer = skipQuestionWhenReplayingAnswer
        c.buryNew = buryNew; c.buryReviews = buryReviews; c.buryInterdayLearning = buryInterdayLearning; c.stopTimerOnAnswer = stopTimerOnAnswer; c.waitForAudio = waitForAudio
        c.paramSearch = paramSearch
        return c
    }
}

/// Beliebiges JSON unverändert weiterreichen.
enum AnyJSON: Codable {
    case null, bool(Bool), integer(Int64), number(Double), text(String), list([AnyJSON]), object([String: AnyJSON])
    init(from decoder: any Decoder) throws {
        let box = try decoder.singleValueContainer()
        if box.decodeNil() { self = .null } else if let v = try? box.decode(Bool.self) { self = .bool(v) } else if let v = try? box.decode(Int64.self) { self = .integer(v) }
        else if let v = try? box.decode(Double.self) { self = .number(v) } else if let v = try? box.decode(String.self) { self = .text(v) }
        else if let v = try? box.decode([AnyJSON].self) { self = .list(v) } else { self = .object(try box.decode([String: AnyJSON].self)) }
    }
    func encode(to encoder: any Encoder) throws {
        var box = encoder.singleValueContainer()
        switch self { case .null: try box.encodeNil(); case .bool(let v): try box.encode(v); case .integer(let v): try box.encode(v); case .number(let v): try box.encode(v)
        case .text(let v): try box.encode(v); case .list(let v): try box.encode(v); case .object(let v): try box.encode(v) }
    }
}
