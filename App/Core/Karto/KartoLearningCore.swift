import AnkiCore
import Foundation
import KartoCore

/// Kartos eigener Kern hinter der Schnittstelle. Prototyp aus Etappe 2 von PLAN-KERN.md.
///
/// Lernen, Zahlen, Karten zeigen und Widerrufen laufen ganz über `KartoCore`. Was er noch nicht kann, erledigt Ankis Kern:
/// `KartoCore` schließt dafür kurz die Sammlung und öffnet sie danach wieder. Beide halten die Datei nie gleichzeitig.
/// Solange Ankis Kern hier steckt, darf diese Fassung nur auf das eigene Gerät.
final class KartoLearningCore: LearningCore, @unchecked Sendable {
    private let engine = KartoEngine()
    let anki: AnkiLearningCore
    private let lock = NSRecursiveLock()
    private var place: CollectionPlace?
    /// Wie oft Ankis Kern einspringen musste. Für Messungen.
    private(set) var detours = 0

    init(languages: [String]) throws { anki = try AnkiLearningCore(languages: languages) }

    private func locked<T>(_ work: () throws -> T) rethrows -> T { lock.lock(); defer { lock.unlock() }; return try work() }

    /// Lässt Ankis Kern an die Sammlung. `leavesClosed`, wenn er sie dabei selbst schließt.
    private func detour<T>(leavesClosed: Bool = false, _ work: (AnkiLearningCore) throws -> T) throws -> T {
        try locked {
            guard let place else { throw KartoCoreError.closed }
            detours += 1
            try engine.run("close")
            let result = Result { try anki.open(place); return try work(anki) }
            if !leavesClosed || (try? result.get()) == nil { try? anki.close() }
            if !leavesClosed { try engine.run("open", ["path": place.file.path]) } else { self.place = nil }
            return try result.get()
        }
    }

    /// Ankis Kern unmittelbar, für das, was die Schnittstelle nicht kennt.
    func withAnki<T>(_ work: (AnkiCoreBackendClient) throws -> T) throws -> T { try detour { try work($0.client) } }

    // MARK: Sammlung

    func open(_ place: CollectionPlace) throws {
        try locked {
            // Eine neue Sammlung oder ein älterer Stand braucht einmal Ankis Kern.
            do {
                guard FileManager.default.fileExists(atPath: place.file.path) else { throw KartoCoreError.closed }
                try engine.run("open", ["path": place.file.path])
            } catch {
                try anki.open(place); try anki.close()
                try engine.run("open", ["path": place.file.path])
            }
            self.place = place
        }
    }
    func close() throws { try locked { guard place != nil else { return }; place = nil; try engine.run("close") } }
    func backup(to folder: URL, force: Bool) throws { try detour { try $0.backup(to: folder, force: force) } }
    func exportCollection(to file: URL, media: Bool) throws { try detour(leavesClosed: true) { try $0.exportCollection(to: file, media: media) } }
    func replaceCollection(_ place: CollectionPlace, with file: URL) throws { try anki.replaceCollection(place, with: file) }
    func inspect(package: URL) throws -> PackageSummary { try anki.inspect(package: package) }
    func importPackage(_ file: URL, progress: Bool, options: Bool) throws -> ImportCounts { try detour { try $0.importPackage(file, progress: progress, options: options) } }

    // MARK: Stapel

    private struct Node: Decodable { let id: Int64, name: String, level, new, learn, due, total: Int, filtered: Bool, children: [Node] }
    private struct Nodes: Decodable { let items: [Node]; init(from decoder: any Decoder) throws { items = try [Node](from: decoder) } }
    func tree(at date: Date) throws -> [DeckNode] {
        func node(_ n: Node) -> DeckNode { DeckNode(id: n.id, name: n.name.components(separatedBy: "::").last ?? n.name, level: n.level, new: n.new, learn: n.learn, due: n.due, total: n.total, filtered: n.filtered, children: n.children.map(node)) }
        return try locked { try engine.call("tree", ["at": Int64(date.timeIntervalSince1970)], as: Nodes.self) }.items.map(node)
    }
    private struct Timing: Decodable { let day: Int, nextDay: Int64 }
    func today() throws -> StudyDayInfo { let t = try locked { try engine.call("timing", as: Timing.self) }; return StudyDayInfo(number: t.day, next: Date(timeIntervalSince1970: TimeInterval(t.nextDay))) }
    func deckPaths() throws -> [String] { try locked { try engine.call("deckPaths", as: [String: [String]].self) }["paths"] ?? [] }
    func deckID(path: String) throws -> Int64 { try detour { try $0.deckID(path: path) } }
    func addDeck(path: String) throws -> Int64 { try detour { try $0.addDeck(path: path) } }
    func renameDeck(_ id: Int64, to path: String) throws { try detour { try $0.renameDeck(id, to: path) } }
    func removeDecks(_ ids: [Int64]) throws { try detour { try $0.removeDecks(ids) } }
    func moveDecks(_ ids: [Int64], under parent: Int64) throws { try detour { try $0.moveDecks(ids, under: parent) } }
    func details(of deck: Int64) throws -> DeckDetails {
        struct Stored: Decodable { struct Today: Decodable { let limit, day: Int }; let filtered: Bool, preset: Int64?, newLimit: Int?, newToday, reviewToday: Today?, text: String, search: String? }
        let d = try locked { try engine.call("details", ["deck": deck], as: Stored.self) }
        return DeckDetails(newLimit: d.newLimit, newToday: d.newToday.map { .init(limit: $0.limit, day: $0.day) }, reviewToday: d.reviewToday.map { .init(limit: $0.limit, day: $0.day) },
                           text: d.text, preset: d.preset, search: d.search, filtered: d.filtered)
    }
    func describe(_ deck: Int64, _ text: String) throws { try detour { try $0.describe(deck, text) } }
    func setTodayLimits(_ deck: Int64, new: Int?, review: Int?, day: Int) throws { try detour { try $0.setTodayLimits(deck, new: new, review: review, day: day) } }
    func allowMoreNew(_ deck: Int64, by count: Int, day: Int) throws { try detour { try $0.allowMoreNew(deck, by: count, day: day) } }
    func startedToday(_ deck: Int64) throws -> Int { try locked { try engine.call("startedToday", ["deck": deck], as: [String: Int].self) }["new"] ?? 0 }

    // MARK: Optionen

    func presets(for deck: Int64) throws -> PresetList { try locked { try engine.call("presets", ["deck": deck], as: StoredPresets.self) }.list }
    func savePreset(_ change: PresetChange) throws {
        try detour { anki in
            // Ankis Kern braucht das Profil so, wie er es gespeichert hat. Ein neues Profil übernimmt den Rest vom bisherigen.
            let known = try anki.presets(for: change.deck)
            var preset = change.preset
            preset.original = (known.all.first { $0.config.id == preset.id } ?? known.all.first { $0.config.id == known.current })?.config.original ?? known.defaults.original
            try anki.savePreset(PresetChange(deck: change.deck, preset: preset, limits: change.limits, newIgnoresReviews: change.newIgnoresReviews, parentLimits: change.parentLimits,
                                             fsrs: change.fsrs, children: change.children, removed: change.removed))
        }
    }
    func timeRules() throws -> TimeRules {
        func number(_ key: String) throws -> Int? { try value(key).flatMap { try? JSONDecoder().decode(Int.self, from: $0) } }
        return TimeRules(dayStart: try number("rollover") ?? 4, learnAheadMinutes: (try number("collapseTime") ?? 1200) / 60)
    }
    func setTimeRules(_ rules: TimeRules) throws { try detour { try $0.setTimeRules(rules) } }
    func value(_ key: String) throws -> Data? {
        let data = try locked { try engine.raw("configGet", ["key": key]) }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any], let value = object["value"], !(value is NSNull) else { return nil }
        return try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
    }
    func setValue(_ key: String, _ json: Data, undoable: Bool) throws {
        if undoable { return try detour { try $0.setValue(key, json, undoable: true) } }
        struct Input: Encodable { let key: String, value: AnyJSON }
        try locked { try engine.run("configSet", Input(key: key, value: JSONDecoder().decode(AnyJSON.self, from: json))) }
    }

    // MARK: Lernen

    func select(deck: Int64) throws { try locked { try engine.run("select", ["deck": deck]) } }

    private struct Queue: Decodable { struct Item: Decodable { let card: StoredCard, labels: [Label], token: UInt64 }; let new, learn, due: Int, card: Item? }
    private struct Label: Decodable { let value: Double, unit: String }
    func next() throws -> StudyQueue {
        let queue = try locked { try engine.call("next", as: Queue.self) }
        return StudyQueue(new: queue.new, learn: queue.learn, due: queue.due, card: queue.card.map { NextCard(card: $0.card.card, intervals: $0.labels.map(Self.text), ticket: $0.token) })
    }
    /// Beschriftung der Knöpfe, so wie die App sie bisher zeigt.
    private static func text(_ label: Label) -> String {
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
                // Dazwischen war Ankis Kern an der Sammlung, etwa für die Widgets. Liegt dieselbe Karte unverändert obenauf, gilt die Antwort trotzdem.
                guard let top = try next().card, top.card == card.card, let fresh = top.ticket as? UInt64 else { throw error }
                try send(fresh)
            }
        }
    }
    func finished() throws -> FinishedInfo {
        struct Info: Decodable { let userBuried, programBuried: Int }
        let info = try locked { try engine.call("finished", as: Info.self) }
        return FinishedInfo(buried: info.userBuried + info.programBuried > 0)
    }
    func unbury(deck: Int64) throws { try locked { try engine.run("unbury", ["deck": deck]) } }
    func render(card: Int64) throws -> RenderedCard {
        do { return try locked { try engine.call("render", ["card": card], as: StoredRendering.self) }.card }
        catch let error as KartoCoreError where error.code == "unsupported" { return try detour { try $0.render(card: card) } }
    }
    func compare(expected: String, typed: String) throws -> String { try anki.compare(expected: expected, typed: typed) }
    func startExtra(_ mode: StudyMode, amount: Int, deck: Int64) throws -> Int64 { try detour { try $0.startExtra(mode, amount: amount, deck: deck) } }
    func addSearchDeck(name: String, search: String, limit: Int, weakestFirst: Bool) throws -> Int64 { try detour { try $0.addSearchDeck(name: name, search: search, limit: limit, weakestFirst: weakestFirst) } }

    // MARK: Karten

    func search(_ query: String, sort: String?, reverse: Bool) throws -> [Int64] { try detour { try $0.search(query, sort: sort, reverse: reverse) } }
    func searchTerm(deck path: String) throws -> String { try detour { try $0.searchTerm(deck: path) } }
    func card(_ id: Int64) throws -> Card { try locked { try engine.call("card", ["id": id], as: StoredCard.self) }.card }
    func note(_ id: Int64) throws -> Note {
        struct Stored: Decodable { let id, type: Int64, tags, fields: [String] }
        let note = try locked { try engine.call("note", ["id": id], as: Stored.self) }
        return Note(id: note.id, typeID: note.type, tags: note.tags, fields: note.fields)
    }
    func tags() throws -> [String] { try locked { try engine.call("tags", as: [String: [String]].self) }["tags"] ?? [] }
    func noteTypes() throws -> [NoteTypeInfo] {
        struct Stored: Decodable { struct Item: Decodable { let id: Int64, name: String, count: Int }; let types: [Item] }
        return try locked { try engine.call("noteTypes", as: Stored.self) }.types.map { NoteTypeInfo(id: $0.id, name: $0.name, count: $0.count) }
    }
    func addPlainNotes(_ notes: [[String]], deck: Int64) throws { try detour { try $0.addPlainNotes(notes, deck: deck) } }
    private struct CardsMode: Encodable { let cards: [Int64]; var mode: String?, flag: Int? }
    func suspend(_ cards: [Int64], _ mode: SuspendMode) throws { try locked { try engine.run("suspend", CardsMode(cards: cards, mode: mode == .suspend ? "suspend" : "buryUser")) } }
    func restore(_ cards: [Int64]) throws { try locked { try engine.run("restore", CardsMode(cards: cards)) } }
    func flag(_ cards: [Int64], _ flag: Int) throws { try locked { try engine.run("flag", CardsMode(cards: cards, flag: flag)) } }
    func move(cards: [Int64], to deck: Int64) throws { try detour { try $0.move(cards: cards, to: deck) } }
    func deleteNotes(of cards: [Int64]) throws { try detour { try $0.deleteNotes(of: cards) } }
    func reset(_ cards: [Int64]) throws { try detour { try $0.reset(cards) } }
    func graphs(_ search: String, days: Int) throws -> StudyGraphs { try detour { try $0.graphs(search, days: days) } }

    // MARK: Widerrufen

    func undoSteps() throws -> (undo: String, redo: String) {
        let steps = try locked { try engine.call("undoStatus", as: [String: String].self) }
        func name(_ key: String?) -> String { ["answer": L("Antwort"), "flag": L("Markierung"), "suspend": L("Aussetzen"), "bury": L("Bis morgen zurückstellen"), "restore": L("Wieder lernen")][key ?? ""] ?? key ?? "" }
        return (name(steps["undo"]), name(steps["redo"]))
    }
    func undo() throws { try locked { try engine.run("undo") } }
    func redo() throws { try locked { try engine.run("redo") } }
    // Zusammengefasste Schritte gehören zu Änderungen, die noch über Ankis Kern laufen. Widerrufen lassen sie sich im Prototyp nicht.
    func beginStep(_ name: String) throws -> UInt32 { 0 }
    func mergeStep(_ step: UInt32) throws {}
}

extension KartoCoreError { static let closed = KartoCoreError(code: "closed", message: "Die Sammlung ist geschlossen") }

// MARK: Formen der Antworten

private struct StoredCard: Decodable {
    let id, note, deck, home: Int64, ord: Int, modified: Int64, type, queue, due, homeDue, interval, reps, lapses, flags: Int
    var card: Card { Card(id: id, noteID: note, deckID: deck, homeDeckID: home, ordinal: ord, modified: modified, kind: type, queue: queue, due: due, homeDue: homeDue, interval: interval, reps: reps, lapses: lapses, flags: flags) }
}

private struct StoredRendering: Decodable {
    struct Sound: Decodable { struct Speech: Decodable { let text, lang: String, speed: Float? }; let file: String?, tts: Speech?
        var sound: RenderedCard.Sound { tts.map { .speech(text: $0.text, language: $0.lang, speed: $0.speed ?? 1) } ?? .file(file ?? "") } }
    let question, answer, css: String, ord: Int, questionAudio, answerAudio: [Sound], expected: String?
    var card: RenderedCard { RenderedCard(question: question, answer: answer, css: css, ordinal: ord, questionAudio: questionAudio.map(\.sound), answerAudio: answerAudio.map(\.sound), expected: expected) }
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

private struct StoredConfig: Decodable {
    let learnSteps, relearnSteps, fsrsParams, easyDaysPercentages: [Float]
    let newPerDay, reviewsPerDay, maximumReviewInterval, minimumLapseInterval, graduatingIntervalGood, graduatingIntervalEasy, leechThreshold, capAnswerTimeToSecs: UInt32
    let initialEase, easyMultiplier, hardMultiplier, lapseMultiplier, intervalMultiplier, desiredRetention, secondsToShowQuestion, secondsToShowAnswer: Float
    let newCardInsertOrder, leechAction, newMix, interdayLearningMix, newCardSortOrder, reviewOrder, newCardGatherPriority, questionAction, answerAction: Int
    let disableAutoplay, showTimer, skipQuestionWhenReplayingAnswer, buryNew, buryReviews, buryInterdayLearning, stopTimerOnAnswer, waitForAudio: Bool
    let paramSearch: String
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
