import Foundation

#if os(macOS)
/// Der Kern, den die App auf diesem Gerät braucht. Auf dem Mac kann er auch bearbeiten.
typealias AppCore = EditingCore

/// Was nur der Mac braucht: Notizen und Notiztypen bearbeiten, Dateien schreiben, alle Zahlen, Wartung.
/// Der Kern dahinter ist austauschbar, deshalb stehen hier nur Kartos eigene Typen.
protocol EditingCore: LearningCore {
    // Notizen
    @discardableResult func addNotes(_ notes: [NewNote]) throws -> [Int64]
    /// Ändert Felder und Tags. Unveränderte Notizen werden nicht geschrieben.
    func updateNotes(_ notes: [Note]) throws
    func removeNotes(_ ids: [Int64]) throws
    func problem(in note: Note) throws -> NoteProblem?
    func gapNumbers(in fields: [String]) throws -> [Int]
    /// Stapel und Typ, mit denen eine neue Karte anfangen soll.
    func addingDefaults() throws -> (deck: Int64, type: Int64)
    func tag(notes: [Int64], _ tags: String, remove: Bool) throws
    func notes(of cards: [Int64]) throws -> [Int64]
    func cards(of notes: [Int64]) throws -> [Int64]
    /// Typ je Karte der neuesten Karten einer Suche.
    func recentTypes(_ search: String, limit: Int) throws -> [Int64]
    /// `days` ist eine Zahl oder ein Bereich wie „3-7“.
    func setDue(_ cards: [Int64], days: String) throws

    // Medien
    /// Legt die Datei in den Medienordner und nennt den Namen, den sie dort hat.
    func addMedia(_ file: URL, name: String) throws -> String
    /// `shapes` sind die abgedeckten Flächen als Lückentext.
    func addOcclusion(image: URL, shapes: String, header: String, deck: Int64) throws

    // Stapel
    func refill(_ deck: Int64) throws
    func empty(_ deck: Int64) throws
    func assignPreset(_ preset: Int64, to decks: [Int64]) throws

    // Notiztypen
    func noteType(_ id: Int64) throws -> NoteType
    func saveNoteType(_ type: NoteType) throws
    /// Legt eine Kopie an. Was `NoteType` nicht nennt, kommt vom Original.
    func addNoteType(_ type: NoteType, like original: Int64) throws -> Int64
    func removeNoteType(_ id: Int64) throws
    /// Zeigt eine Notiz, die so noch nicht gespeichert ist.
    func render(_ note: Note, ordinal: Int, type: NoteType) throws -> RenderedCard

    // Zahlen
    /// Eine Auswertung je Suche.
    func figures(_ searches: [String], days: Int) throws -> [Figures]
    func facts(of card: Int64) throws -> CardFacts
    /// Passt die FSRS-Werte an die Antworten der gefundenen Karten an. `reviews` ist 0, wenn es zu wenige gibt.
    func optimize(_ search: String, current: [Float], relearnSteps: Int, job: CoreJob) throws -> (params: [Float], reviews: Int)

    // Dateien
    func inspect(text file: URL, type: Int64?) throws -> TextPlan
    func importText(_ file: URL, _ plan: TextPlan, deck: Int64, job: CoreJob) throws -> ImportCounts
    /// `deck` nil heißt: alles.
    func exportText(to file: URL, deck: Int64?, job: CoreJob) throws
    func exportPackage(to file: URL, deck: Int64?, progress: Bool, options: Bool, media: Bool, job: CoreJob) throws
    /// Schreibt die ganze Sammlung in eine Datei. Anders als `exportCollection` darf sie danach geschlossen sein, muss aber nicht.
    func exportAll(to file: URL, media: Bool, job: CoreJob) throws
    /// Setzt alle Karten auf neu, ohne Spur im Verlauf. Nur für Kopien.
    func resetAll() throws

    // Wartung
    /// Ob es etwas zu reparieren gibt. Kann der Kern das nicht vorher sagen, ist es `true`.
    func needsRepair() throws -> Bool
    /// Prüft und repariert die Datenbank. Nennt, was behoben wurde.
    func repair() throws -> [String]
}

extension EditingCore {
    /// Arbeitet abseits des Hauptthreads.
    func background<T: Sendable>(_ work: @escaping @Sendable (any EditingCore) throws -> T) async throws -> T {
        try await Task.detached(priority: .userInitiated) { try work(self) }.value
    }
}

/// Fortschritt einer langen Arbeit und der Wunsch, sie abzubrechen.
final class CoreJob: @unchecked Sendable {
    private let lock = NSLock()
    private var ask: (() -> Double)?, stop: (() -> Void)?, stopped = false
    /// Anteil von 0 bis 1, nil, solange er nicht bekannt ist.
    var progress: Double? { lock.withLock { ask }?() }
    var cancelled: Bool { lock.withLock { stopped } }
    func cancel() { lock.withLock { stopped = true; return stop }?() }
    /// Verbindet die Arbeit mit dem Kern, der sie gerade ausführt.
    func run<T>(progress: @escaping () -> Double, cancel: @escaping () -> Void, _ work: () throws -> T) throws -> T {
        lock.withLock { ask = progress; stop = cancel }
        defer { lock.withLock { ask = nil; stop = nil } }
        if cancelled { throw CancellationError() }
        do { return try work() } catch { if cancelled { throw CancellationError() }; throw error }
    }
}

struct NewNote: Sendable { var typeID: Int64, deckID: Int64, fields: [String]; var tags: [String] = [] }
enum NoteProblem: Sendable { case empty, missingGap, typeWithoutGap, fieldWithoutGap, duplicate }

struct NoteType: Equatable, Sendable, Identifiable {
    struct Field: Equatable, Sendable {
        /// Platz in der gespeicherten Fassung, nil bei neuen.
        var ord: Int?
        var name = ""
        var sticky = false, locked = false
        var font = "Arial", size = 20
    }
    struct Template: Equatable, Sendable { var ord: Int?; var name = "", front = "", back = "" }
    var id: Int64 = 0, name = ""
    var cloze = false, occlusion = false
    var css = "", sortField = 0
    var fields: [Field] = [], templates: [Template] = []
    /// Ob Sichern Felder oder Vorlagen umbaut. Der Sync muss sich danach für eine Seite entscheiden.
    func rebuilds(_ old: NoteType) -> Bool {
        sortField != old.sortField || fields.map(\.ord) != old.fields.map(\.ord) || templates.map(\.ord) != old.templates.map(\.ord)
    }
}

/// Alle Zahlen für die Analyse.
struct Figures: Sendable {
    struct Counts: Equatable, Sendable { var new = 0, learn = 0, relearn = 0, young = 0, mature = 0, suspended = 0, buried = 0 }
    var study = StudyGraphs()
    var counts = Counts()
    /// Antworten je Stunde des Tages in 30, 90 und 365 Tagen.
    var month: [Int] = [], quarter: [Int] = [], year: [Int] = []
    /// Karten je Abstand in Tagen.
    var intervals: [Int: Int] = [:]
}

struct CardFacts: Equatable, Sendable {
    struct Answer: Equatable, Sendable { let time: Int64, rating: Int, seconds: Double }
    var deck = "", type = ""
    var added: Int64 = 0
    var reviews = 0, lapses = 0, interval = 0
    var stability: Double?, difficulty: Double?, recall: Double?
    /// Die neueste zuerst.
    var log: [Answer] = []
}

/// Wie eine Textdatei gelesen wird. `ticket` braucht der Kern beim Importieren wieder.
struct TextPlan: Sendable { let preview: [[String]], type: Int64, deck: Int64; let ticket: any Sendable }
#else
typealias AppCore = LearningCore
#endif
