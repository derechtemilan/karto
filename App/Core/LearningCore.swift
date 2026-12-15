import Foundation

/// Was Karto von einem Lernkern braucht. Die App spricht nur hierüber mit ihm und kennt den Kern dahinter nicht.
///
/// Alle Aufrufe sind synchron und dürfen von jedem Thread kommen. Langes gehört über `background` vom Hauptthread weg.
protocol LearningCore: AnyObject, Sendable {
    // Sammlung
    func open(_ place: CollectionPlace) throws
    func close() throws
    func backup(to folder: URL, force: Bool) throws
    /// Schreibt alles in eine Datei. Danach ist die Sammlung geschlossen.
    func exportCollection(to file: URL, media: Bool) throws
    /// Ersetzt die geschlossene Sammlung.
    func replaceCollection(_ place: CollectionPlace, with file: URL) throws
    func inspect(package: URL) throws -> PackageSummary
    func importPackage(_ file: URL, progress: Bool, options: Bool) throws -> ImportCounts

    // Stapel
    /// Stapel mit Zahlen für einen Zeitpunkt.
    func tree(at date: Date) throws -> [DeckNode]
    /// Dasselbe für mehrere Zeitpunkte, der früheste zuerst.
    func trees(at dates: [Date]) throws -> [[DeckNode]]
    func today() throws -> StudyDayInfo
    func deckPaths() throws -> [String]
    func deckID(path: String) throws -> Int64
    func addDeck(path: String) throws -> Int64
    func renameDeck(_ id: Int64, to path: String) throws
    func removeDecks(_ ids: [Int64]) throws
    func moveDecks(_ ids: [Int64], under parent: Int64) throws
    func details(of deck: Int64) throws -> DeckDetails
    func describe(_ deck: Int64, _ text: String) throws
    /// Tageslimits, die nur heute gelten. `nil` nimmt sie weg.
    func setTodayLimits(_ deck: Int64, new: Int?, review: Int?, day: Int) throws
    /// Erlaubt heute zusätzliche neue Karten.
    func allowMoreNew(_ deck: Int64, by count: Int, day: Int) throws
    /// Heute schon begonnene neue Karten, mit Unterstapeln.
    func startedToday(_ deck: Int64) throws -> Int

    // Optionen
    func presets(for deck: Int64) throws -> PresetList
    func savePreset(_ change: PresetChange) throws
    func timeRules() throws -> TimeRules
    func setTimeRules(_ rules: TimeRules) throws
    func value(_ key: String) throws -> Data?
    func setValue(_ key: String, _ json: Data, undoable: Bool) throws

    // Lernen
    func select(deck: Int64) throws
    func next() throws -> StudyQueue
    func answer(_ card: NextCard, _ rating: Rating, at: Date, milliseconds: Int) throws
    func finished() throws -> FinishedInfo
    func unbury(deck: Int64) throws
    func render(card: Int64) throws -> RenderedCard
    /// HTML, das eine getippte Antwort mit der erwarteten vergleicht.
    func compare(expected: String, typed: String) throws -> String
    /// Legt eine zusätzliche Runde an und nennt den Stapel, in dem sie liegt. Bei zusätzlichen Karten ist das der Stapel selbst.
    func startExtra(_ mode: StudyMode, amount: Int, deck: Int64) throws -> Int64
    func addSearchDeck(name: String, search: String, limit: Int, weakestFirst: Bool) throws -> Int64

    // Karten
    func search(_ query: String, sort: String?, reverse: Bool) throws -> [Int64]
    func searchTerm(deck path: String) throws -> String
    func card(_ id: Int64) throws -> Card
    func note(_ id: Int64) throws -> Note
    func tags() throws -> [String]
    func noteTypes() throws -> [NoteTypeInfo]
    func addPlainNotes(_ notes: [[String]], deck: Int64) throws
    func suspend(_ cards: [Int64], _ mode: SuspendMode) throws
    func restore(_ cards: [Int64]) throws
    func flag(_ cards: [Int64], _ flag: Int) throws
    func move(cards: [Int64], to deck: Int64) throws
    func deleteNotes(of cards: [Int64]) throws
    func reset(_ cards: [Int64]) throws
    func graphs(_ search: String, days: Int) throws -> StudyGraphs

    // Widerrufen
    func undoSteps() throws -> (undo: String, redo: String)
    func undo() throws
    func redo() throws
    /// Beginnt einen Schritt, in dem folgende Änderungen mit `mergeStep` zusammengefasst werden.
    func beginStep(_ name: String) throws -> UInt32
    func mergeStep(_ step: UInt32) throws

    // Sync
    /// Kennung des Kerns. Vor dem ersten Abgleich mit einem anderen Kern entsteht eine Sicherung.
    var name: String { get }
    /// Die Sammlung an `place` muss offen sein.
    func link(with copy: SyncCopy, place: CollectionPlace) throws -> any SyncLink
}

extension LearningCore {
    func trees(at dates: [Date]) throws -> [[DeckNode]] { try dates.map(tree) }
    /// Arbeitet abseits des Hauptthreads.
    func background<T: Sendable>(_ work: @escaping @Sendable (any LearningCore) throws -> T) async throws -> T {
        try await Task.detached(priority: .userInitiated) { try work(self) }.value
    }
}

/// Wo eine Sammlung liegt.
struct CollectionPlace: Sendable {
    let root: URL
    var file: URL { root.appending(path: "collection.anki2") }
    var media: URL { root.appending(path: "collection.media") }
    var mediaIndex: URL { root.appending(path: "collection.media.db2") }
}

struct DeckNode: Sendable {
    let id: Int64, name: String, level: Int
    let new: Int, learn: Int, due: Int, total: Int, filtered: Bool
    let children: [DeckNode]
}

/// Der laufende Lerntag, gezählt ab dem Anlegen der Sammlung, und wann der nächste beginnt.
struct StudyDayInfo: Sendable { let number: Int; let next: Date }

struct DeckDetails: Sendable {
    struct Today: Sendable { let limit: Int, day: Int }
    /// Eigenes Limit des Stapels, sonst gilt das Profil.
    var newLimit: Int?
    var newToday: Today?, reviewToday: Today?
    var text = ""
    var preset: Int64?
    /// Suche eines Auswahlstapels, sonst `nil`.
    var search: String?
    var filtered = false
}

struct TimeRules: Equatable, Sendable { var dayStart = 4; var learnAheadMinutes = 20 }

enum Rating: Int, Sendable { case again = 1, hard, good, easy }
enum SuspendMode: Sendable { case suspend, bury }

struct Card: Equatable, Sendable {
    var id: Int64 = 0, noteID: Int64 = 0, deckID: Int64 = 0
    /// Heimatstapel, solange die Karte in einem Auswahlstapel liegt, sonst 0.
    var homeDeckID: Int64 = 0
    var ordinal = 0
    var modified: Int64 = 0
    /// 0 neu, 1 lernen, 2 wiederholen, 3 nach Fehler.
    var kind = 0
    /// Wie `kind`, dazu -1 ausgesetzt, unter -1 zurückgestellt.
    var queue = 0
    var due = 0, homeDue = 0, interval = 0
    var reps = 0, lapses = 0, flags = 0
}

struct Note: Equatable, Sendable { var id: Int64 = 0, typeID: Int64 = 0; var tags: [String] = [], fields: [String] = [] }

/// Karte, die als Nächstes dran ist, mit dem, was der Kern zum Beantworten braucht.
struct NextCard: Sendable {
    let card: Card
    /// Abstände für Nochmal, Schwer, Gut und Einfach, fertig beschriftet.
    let intervals: [String]
    let ticket: any Sendable
}
struct StudyQueue: Sendable { let new: Int, learn: Int, due: Int; let card: NextCard? }
struct FinishedInfo: Sendable { let buried: Bool }

struct RenderedCard: Equatable, Sendable {
    enum Sound: Equatable, Sendable { case file(String), speech(text: String, language: String, speed: Float) }
    var question = ""
    var answer = ""
    var css = ""
    var ordinal = 0
    var questionAudio: [Sound] = []
    var answerAudio: [Sound] = []
    /// Erwartete Antwort, falls die Vorlage eine Eingabe verlangt.
    var expected: String?
}

struct PackageSummary: Sendable {
    struct Deck: Identifiable, Sendable { let id: Int64, name: String, total: Int }
    let decks: [Deck], cards: Int, notes: Int, media: Int, hasProgress: Bool
}
struct ImportCounts: Sendable { let new: Int, updated: Int, same: Int }

/// Antworten und Aussichten, aus denen Statistik, Aktivität und Widgets entstehen.
struct StudyGraphs: Sendable {
    struct Day: Sendable { var learn = 0, relearn = 0, young = 0, mature = 0, filtered = 0; var total: Int { learn + relearn + young + mature + filtered } }
    struct Recall: Sendable { var passed = 0, failed = 0 }
    /// Antworten je Tag, 0 ist heute, -1 gestern.
    var answers: [Int: Day] = [:]
    /// Lernzeit je Tag in Millisekunden.
    var milliseconds: [Int: Int] = [:]
    /// Fällige Karten je Tag, 0 ist heute, 1 morgen.
    var upcoming: [Int: Int] = [:]
    var month = Recall(), year = Recall()

    func answers(on day: Int) -> Int { answers[day]?.total ?? 0 }
    /// Tage in Folge. Heute zählt erst mit, wenn schon gelernt wurde.
    var streak: Int {
        var day = answers(on: 0) > 0 ? 0 : -1, n = 0
        while answers(on: day) > 0 { n += 1; day -= 1 }
        return n
    }
}

// MARK: Optionen

/// Lernprofil: Optionen, die sich mehrere Stapel teilen.
struct Preset: Equatable, Sendable, Identifiable {
    var id: Int64 = 0, name = ""
    var config = DeckConfig()
    /// Wie der Kern das Profil gespeichert hat. Was Karto nicht kennt, geht so beim Sichern nicht verloren.
    var original = Data()
}

struct PresetList: Sendable {
    struct Entry: Sendable { let config: Preset, uses: Int }
    var all: [Entry] = []
    var current: Int64 = 0
    var defaults = Preset()
    var limits = DeckLimits()
    var newIgnoresReviews = false, parentLimits = false, fsrs = false
}

/// Limits nur für einen Stapel. `nil` heißt: Es gilt das Profil.
struct DeckLimits: Equatable, Sendable { var new: UInt32?, review: UInt32?, newToday: UInt32?, reviewToday: UInt32? }

struct PresetChange: Sendable {
    let deck: Int64, preset: Preset, limits: DeckLimits
    let newIgnoresReviews: Bool, parentLimits: Bool, fsrs: Bool, children: Bool, removed: [Int64]
}

/// Die Zahlen der Auswahlwerte stehen so in der Sammlung.
struct DeckConfig: Hashable, Sendable {
    enum InsertOrder: Int, Sendable { case due, random }
    enum Gather: Int, Sendable { case deck, lowestPosition, highestPosition, randomNotes, randomCards, deckThenRandomNotes }
    enum NewSort: Int, Sendable { case template, noSort, templateThenRandom, randomNoteThenTemplate, randomCard }
    enum ReviewOrder: Int, Sendable { case day, dayThenDeck, deckThenDay, intervalsAscending, intervalsDescending, easeAscending, easeDescending, retrievabilityAscending, random, added, reverseAdded, retrievabilityDescending, relativeOverdueness }
    enum ReviewMix: Int, Sendable { case mixWithReviews, afterReviews, beforeReviews }
    enum LeechAction: Int, Sendable { case suspend, tagOnly }
    enum AnswerAction: Int, Sendable { case buryCard, answerAgain, answerGood, answerHard, showReminder }
    enum QuestionAction: Int, Sendable { case showAnswer, showReminder }

    var learnSteps: [Float] = [], relearnSteps: [Float] = []
    var newPerDay: UInt32 = 0, reviewsPerDay: UInt32 = 0
    var initialEase: Float = 0, easyMultiplier: Float = 0, hardMultiplier: Float = 0, lapseMultiplier: Float = 0, intervalMultiplier: Float = 0
    var maximumReviewInterval: UInt32 = 0, minimumLapseInterval: UInt32 = 0, graduatingIntervalGood: UInt32 = 0, graduatingIntervalEasy: UInt32 = 0
    var newCardInsertOrder = InsertOrder.due, newCardGatherPriority = Gather.deck, newCardSortOrder = NewSort.template
    var newMix = ReviewMix.mixWithReviews, reviewOrder = ReviewOrder.day, interdayLearningMix = ReviewMix.mixWithReviews
    var leechAction = LeechAction.suspend, leechThreshold: UInt32 = 0
    var disableAutoplay = false, skipQuestionWhenReplayingAnswer = false
    var capAnswerTimeToSecs: UInt32 = 0, showTimer = false, stopTimerOnAnswer = false
    var secondsToShowQuestion: Float = 0, secondsToShowAnswer: Float = 0
    var questionAction = QuestionAction.showAnswer, answerAction = AnswerAction.buryCard, waitForAudio = false
    var buryNew = false, buryReviews = false, buryInterdayLearning = false
    var desiredRetention: Float = 0
    var easyDaysPercentages: [Float] = []
    /// Auf dein Gedächtnis angepasste FSRS-Werte und die Suche, aus der sie entstehen.
    var fsrsParams: [Float] = [], paramSearch = ""
}
