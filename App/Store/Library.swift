#if os(macOS)
import AppKit
#endif
import Observation
import SwiftUI

#if os(macOS)
enum Route: Hashable {
    case today, cards, stats, settings
    /// Übersicht, Kartenliste und Optionen eines Stapels.
    case deck(Int64), manage(Int64), options(Int64)
    case tag(String)
    case compose, anki

    /// Seiten mit Zurück-Knopf.
    var isDetail: Bool { switch self { case .settings, .manage, .options, .compose, .anki: true; default: false } }
    var deckID: Int64? { switch self { case .deck(let id), .manage(let id), .options(let id): id; default: nil } }
}

enum Sheet: Identifiable {
    case importFile(URL)
    case export(deck: Int64?)
    case customStudy(Int64)
    case exam(Int64)
    case shelf(file: Int, page: Int)
    case folder(Int64)
    case pip(Int64)
    case pipCard(UUID, Int)
    case noteTypes(Int64? = nil)
    case occlusion(deck: Int64?)
    case newDeck(parent: Int64?)
    case deckText(Int64)
    case editNote(Int64)
    case profile, login, update
    var id: String { String(describing: self) }
}

#endif

struct Deck: Identifiable, Hashable {
    let id: Int64
    let name: String
    let path: String
    let level: Int
    let new: Int, learn: Int, due: Int, total: Int
    let filtered: Bool
    var children: [Deck]?
    var ready: Int { new + learn + due }
}

struct NoteTypeInfo: Identifiable, Hashable, Sendable { let id: Int64; let name: String; let count: Int }

/// Zustand der App. Spricht über `core` mit dem Lernkern.
@MainActor @Observable
final class Library {
    let core: any AppCore
    let root: URL
    var place: CollectionPlace { CollectionPlace(root: root) }
    var mediaFolder: URL { root.appending(path: "collection.media") }
    var backupFolder: URL { root.appending(path: "Backups") }

    private(set) var decks: [Deck] = []
    private(set) var flatDecks: [Deck] = []
    /// Archivierte Stapel. In `decks` und `flatDecks` kommen sie nicht vor.
    private(set) var archive: [Deck] = []
    private(set) var archiveRoot: Deck?
    private(set) var flatArchive: [Deck] = []
    private(set) var tags: [String] = []
    private(set) var noteTypes: [NoteTypeInfo] = []
    private(set) var undoLabel = ""
    private(set) var redoLabel = ""
    /// Steigt nach jeder Änderung, damit Listen neu suchen.
    private(set) var revision = 0
    /// Prüfungstermine, siehe Exams.swift.
    var examBook = ExamBook()
    /// Siehe StudyTime.swift.
    var studyTime = StudyTime()

    var session: ReviewSession?
    var errorMessage: String?
    var toast: String?
    var busy: String?
    #if os(macOS)
    /// Läuft gerade etwas Langes, das sich abbrechen lässt.
    var job: CoreJob?
    #endif

    #if os(macOS)
    private(set) var route = Route.today
    var settingsPage = SettingsPage.appearance
    var sheet: Sheet?
    var confirmation: Confirmation?
    var question: Question?
    /// Bereich der Stapeloptionen, zu dem gesprungen werden soll.
    var optionsJump: Setting.Section?
    /// Offene Karte der Seite „Neue Karte“. Bleibt erhalten, wenn man zwischendurch woanders hinsieht.
    var draft = NoteDraft()
    /// Steigt, wenn der Agent in die Felder geschrieben hat. Der offene Editor lädt sie dann neu.
    var draftRevision = 0
    var hasModal: Bool { sheet != nil || confirmation != nil || question != nil || errorMessage != nil }
    /// true, solange Tasten der Seite darunter ruhen müssen.
    var keysBusy: Bool { typing || renaming != nil || showPalette || hasModal || Menus.shared.owner != nil || agent.popup != nil || PictureStage.shared.picture != nil }
    var showAgent = false
    var showPalette = false
    var selection = Set<Int64>()
    /// true, wenn der Nutzer die Auswahl selbst getroffen hat.
    var picked = false
    /// true, solange im Eingabefeld des Agenten getippt wird. Dann ruhen die Tasten der Lernansicht.
    var typing = false
    /// Stapel, dessen Name gerade in der Seitenleiste bearbeitet wird.
    var renaming: Int64?
    /// In der Seitenleiste markierte Stapel, siehe DeckSelection.swift.
    var marked = Set<Int64>()
    /// Zeile, von der aus die Umschalttaste markiert.
    @ObservationIgnored var markAnchor: Int64?
    /// Steigt, wenn das Eingabefeld des Agenten den Fokus bekommen soll.
    var composing = 0
    private struct Stop { let route: Route; let session: ReviewSession? }
    /// Seiten, zu denen „Zurück“ führt, samt angefangener Lernrunde.
    private var trail: [Stop] = []
    /// true, solange eine Lernrunde offen oder nur unterbrochen ist.
    var studying: Bool { session != nil || trail.contains { $0.session != nil } }
    var sidebarOpen = UserDefaults.standard.object(forKey: "sidebarOpen") as? Bool ?? true {
        didSet { UserDefaults.standard.set(sidebarOpen, forKey: "sidebarOpen") }
    }
    let agent: AgentStore
    let shelf: Shelf
    let pip: PipStore
    #else
    /// true, solange ein Menü oder Blatt über der Karte liegt. Dann ruht das automatische Aufdecken.
    var keysBusy = false
    var studying: Bool { session != nil }
    #endif

    init(root custom: URL? = nil) throws {
        root = custom ?? Home.folder
        core = try Cores.make()
        #if os(macOS)
        agent = AgentStore(folder: root)
        shelf = Shelf(folder: root.appending(path: "Ablage"))
        pip = PipStore(root: root)
        #endif
        try open()
        reload()
        refreshExams()
        loadStudyTime()
        #if os(macOS)
        pip.start(self)
        #endif
    }

    private func open() throws {
        for folder in [root, mediaFolder, backupFolder] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let isNew = !FileManager.default.fileExists(atPath: place.file.path)
        try core.open(place)
        if isNew { try core.setValue("fsrs", Data("true".utf8), undoable: false) }
    }

    func close() {
        #if os(macOS)
        pip.stop()
        #endif
        try? core.close()
    }
    func reopen() {
        do { try? core.close(); try open(); reload(); refreshExams() } catch { errorMessage = error.localizedDescription }
    }

    #if os(macOS)
    // MARK: Ansicht

    /// Öffnet die Übersicht eines Stapels.
    func open(_ deck: Deck) {
        go(.deck(deck.id))
    }
    func go(_ target: Route) {
        clearMarks()
        if target.isDetail, let session {
            // Optionen, Kartenliste und Co. unterbrechen das Lernen nur. „Zurück“ führt wieder genau zu dieser Karte.
            session.pause(); self.session = nil
            trail.append(.init(route: route, session: session))
        } else {
            session?.end()
            guard target != route else { return }
            if target.isDetail { trail.removeAll { $0.route == target }; trail.append(.init(route: route, session: nil)) } else { trail = [] }
        }
        selection = []; picked = false
        route = target
    }
    /// Zurück zur Seite, von der aus geöffnet wurde.
    func back() {
        session?.end()
        selection = []; picked = false
        let stop = trail.popLast(), target = stop?.route ?? .today, gone = target.deckID.map { deck($0) == nil } == true
        route = gone ? .today : target
        if !gone, let paused = stop?.session { session = paused; paused.resume() }
    }
    func compose(in deck: Int64?) {
        if let deck, self.deck(deck)?.filtered == false { draft.deck = deck }
        go(.compose)
    }

    #endif

    // MARK: Zustand

    func reload() {
        do {
            let all = try core.tree(at: .now).map { Self.deck($0, parent: "") }
            let root = (try? core.value(Self.archiveKey)).flatMap { Int64(String(decoding: $0, as: UTF8.self)) }
            archiveRoot = all.first { $0.id == root }
            decks = all.filter { $0.id != root }
            flatDecks = decks.flatMap(Self.flatten)
            flatArchive = (archiveRoot?.children ?? []).flatMap(Self.flatten)
            archive = Self.archived(in: archiveRoot, active: flatDecks)
            tags = try core.tags()
            noteTypes = try core.noteTypes()
            examBook = loadExams()
            (undoLabel, redoLabel) = try core.undoSteps()
            examBook = loadExams()
            revision += 1
            #if os(macOS)
            if !marked.isEmpty { marked = marked.filter { deck($0) != nil } }
            if let id = route.deckID, deck(id) == nil { trail = []; go(.today) }
            #endif
        } catch { errorMessage = error.localizedDescription }
    }

    private static func deck(_ node: DeckNode, parent: String) -> Deck {
        let path = parent.isEmpty ? node.name : parent + "::" + node.name
        let children = node.children.map { deck($0, parent: path) }
        return Deck(id: node.id, name: node.name, path: path, level: node.level, new: node.new, learn: node.learn, due: node.due,
                    total: node.total, filtered: node.filtered, children: children.isEmpty ? nil : children)
    }
    private static func flatten(_ deck: Deck) -> [Deck] { [deck] + (deck.children ?? []).flatMap(flatten) }

    func deck(_ id: Int64) -> Deck? { flatDecks.first { $0.id == id } ?? flatArchive.first { $0.id == id } }
    #if os(macOS)
    var currentDeckID: Int64? { if let session { session.deckID } else { route.deckID } }
    #endif
    var totalReady: Int { decks.reduce(0) { $0 + $1.ready } }

    /// Führt eine Änderung aus, meldet Fehler und lädt danach neu.
    @discardableResult
    func change<T>(_ message: String? = nil, _ work: (any AppCore) throws -> T) -> T? {
        do {
            let result = try work(core)
            reload()
            if let message { toast = message }
            return result
        } catch { errorMessage = error.localizedDescription; return nil }
    }

    func changeSlow<T: Sendable>(_ title: String, reloading: Bool = true, _ work: @escaping @Sendable (any AppCore) throws -> T) async -> T? {
        busy = title
        defer { busy = nil }
        await Sync.shared.settle()
        do {
            let result = try await core.background(work)
            if reloading { reload() }
            return result
        } catch is CancellationError { toast = L("Abgebrochen"); return nil } catch { errorMessage = error.localizedDescription; return nil }
    }

    func undo() {
        guard !undoLabel.isEmpty else { return }
        let label = undoLabel
        change(L("Rückgängig: \(label)")) { try $0.undo() }
        session?.undone()
    }
    func redo() {
        guard !redoLabel.isEmpty else { return }
        change { try $0.redo() }
        session?.load()
    }

    // MARK: Stapel

    #if os(macOS)
    /// Nach dem Lernen steht man wieder auf der Übersicht.
    func study(_ id: Int64) { go(.deck(id)); refreshExams(); session = ReviewSession(library: self, deckID: id) }

    func createDeck(_ name: String) {
        if let id = change(nil, { try $0.addDeck(path: name) }) { go(.deck(id)) }
    }
    /// Ändert nur den eigenen Namen, der Stapel bleibt, wo er ist.
    func renameDeck(_ id: Int64, title: String) {
        let title = title.trimmingCharacters(in: .whitespaces)
        guard let deck = deck(id), !title.isEmpty, title != deck.name else { return }
        renameDeck(id, to: (deck.path.components(separatedBy: "::").dropLast() + [title]).joined(separator: "::"))
    }
    #else
    func study(_ id: Int64) { refreshExams(); session = ReviewSession(library: self, deckID: id) }
    #endif
    func renameDeck(_ id: Int64, to name: String) {
        change { try $0.renameDeck(id, to: name) }
    }
    func deleteDeck(_ id: Int64) {
        change(L("Stapel gelöscht")) { try $0.removeDecks([id]) }
    }
    func moveDeck(_ id: Int64, under parent: Int64) {
        guard id != parent else { return }
        change { try $0.moveDecks([id], under: parent) }
    }

    // MARK: Karten

    func search(_ query: String, sort: String, reverse: Bool) throws -> [Int64] { try core.search(query, sort: sort, reverse: reverse) }
    func card(_ id: Int64) -> Card? { try? core.card(id) }
    func note(_ id: Int64) -> Note? { try? core.note(id) }
    func noteIDs(for cards: some Sequence<Int64>) -> [Int64] {
        #if os(macOS)
        (try? core.notes(of: Array(cards))) ?? []
        #else
        Array(Set(cards.compactMap { card($0)?.noteID }))
        #endif
    }
    func suspend(_ ids: [Int64], mode: SuspendMode = .suspend) { change { try $0.suspend(ids, mode) } }
    func restore(_ ids: [Int64]) { change { try $0.restore(ids) } }
    func flag(_ ids: [Int64], _ flag: Int) { change { try $0.flag(ids, flag) } }
    func move(_ ids: [Int64], to deck: Int64) { change(L("\(ids.count) verschoben")) { try $0.move(cards: ids, to: deck) } }
    func delete(cards ids: [Int64]) {
        change(L("Gelöscht")) { try $0.deleteNotes(of: ids) }
        #if os(macOS)
        selection.subtract(ids)
        #endif
    }
    func reset(_ ids: [Int64]) { change(L("Zurückgesetzt")) { try $0.reset(ids) } }

    // MARK: Sicherung

    func backup(force: Bool = true) throws {
        try core.backup(to: backupFolder, force: force)
        #if os(macOS)
        try shelf.backup(to: backupFolder)
        #endif
    }

    func importCollection(_ url: URL) async {
        busy = L("Sammlung wird ersetzt")
        defer { busy = nil }
        await Sync.shared.settle()
        do {
            try backup()
            try core.close()
            do { try await core.background { [place] in try $0.replaceCollection(place, with: url) } }
            catch { errorMessage = error.localizedDescription }
            try open()
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    #if os(macOS)
    /// Ohne eigene Anki-Sammlung auf diesem Mac geht es gleich zur Dateiauswahl.
    func startImport() { if AnkiProfile.exists { go(.anki) } else { pickImport() } }
    func openFile(_ url: URL) { sheet = .importFile(url) }
    func pickImport() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["apkg", "colpkg", "csv", "txt", "tsv"].compactMap { .init(filenameExtension: $0) }
        if panel.runModal() == .OK, let url = panel.url { openFile(url) }
    }
    #endif
}

func quoted(_ text: String) -> String {
    "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
}

extension String {
    var plain: String {
        replacingOccurrences(of: "</?(b|i|u|em|strong|span|sub|sup|font|a|code|mark)(\\s[^>]*)?>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&ndash;", with: "–").replacingOccurrences(of: "&mdash;", with: "—")
            .replacingOccurrences(of: "&rarr;", with: "→").replacingOccurrences(of: "&larr;", with: "←")
            .replacingOccurrences(of: "&times;", with: "×").replacingOccurrences(of: "&minus;", with: "−")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
