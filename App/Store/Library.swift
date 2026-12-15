import AnkiCore
#if os(macOS)
import AppKit
#endif
import Observation
import SwiftUI

typealias DeckID = Anki_Decks_DeckId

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
    case noteTypes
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

struct NoteTypeInfo: Identifiable, Hashable { let id: Int64; let name: String; let count: Int }

/// Einzige Stelle der App, die mit Ankis Kern spricht.
@MainActor @Observable
final class Library {
    let client: AnkiCoreBackendClient
    let root: URL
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
    private(set) var route = Route.today
    var settingsPage = SettingsPage.appearance
    var sheet: Sheet?
    var confirmation: Confirmation?
    var question: Question?
    /// Bereich der Stapeloptionen, zu dem gesprungen werden soll.
    var optionsJump: Setting.Section?
    /// Offene Karte der Seite „Neue Karte“. Bleibt erhalten, wenn man zwischendurch woanders hinsieht.
    var draft = NoteDraft()
    var hasModal: Bool { sheet != nil || confirmation != nil || question != nil || errorMessage != nil }
    /// true, solange Tasten der Seite darunter ruhen müssen.
    var keysBusy: Bool { typing || renaming != nil || showPalette || hasModal || Menus.shared.owner != nil || agent.popup != nil }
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
    #else
    /// true, solange ein Menü oder Blatt über der Karte liegt. Dann ruht das automatische Aufdecken.
    var keysBusy = false
    var studying: Bool { session != nil }
    #endif

    init(root custom: URL? = nil) throws {
        let env = ProcessInfo.processInfo.environment["KARTO_HOME"]
        root = custom ?? env.map { URL(filePath: $0) } ?? URL.applicationSupportDirectory.appending(path: "Karto")
        client = try AnkiCoreBackendClient(preferredLangs: Language.anki)
        #if os(macOS)
        agent = AgentStore(folder: root)
        shelf = Shelf(folder: root.appending(path: "Ablage"))
        #endif
        try open()
        reload()
        refreshExams()
        loadStudyTime()
    }

    private func open() throws {
        for folder in [root, mediaFolder, backupFolder] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        var request = Anki_Collection_OpenCollectionRequest()
        request.collectionPath = root.appending(path: "collection.anki2").path
        request.mediaFolderPath = mediaFolder.path
        request.mediaDbPath = root.appending(path: "collection.media.db2").path
        let isNew = !FileManager.default.fileExists(atPath: request.collectionPath)
        try client.openCollection(request)
        if isNew {
            var fsrs = Anki_Config_SetConfigJsonRequest(); fsrs.key = "fsrs"; fsrs.valueJson = Data("true".utf8)
            try client.setConfigJsonNoUndo(fsrs)
        }
    }

    func close() { try? client.closeCollection(.init()) }
    func reopen() {
        do { try? client.closeCollection(.init()); try open(); reload(); refreshExams() } catch { errorMessage = error.localizedDescription }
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
            var request = Anki_Decks_DeckTreeRequest()
            request.now = Int64(Date.now.timeIntervalSince1970)
            let tree = try client.deckTree(request)
            let all = tree.children.map { Self.deck($0, parent: "") }
            var key = Anki_Generic_String(); key.val = Self.archiveKey
            let root = (try? client.getConfigJson(key)).flatMap { Int64(String(decoding: $0.json, as: UTF8.self)) }
            archiveRoot = all.first { $0.id == root }
            decks = all.filter { $0.id != root }
            flatDecks = decks.flatMap(Self.flatten)
            flatArchive = (archiveRoot?.children ?? []).flatMap(Self.flatten)
            archive = Self.archived(in: archiveRoot, active: flatDecks)
            tags = try client.allTags().vals
            noteTypes = try client.getNotetypeNamesAndCounts().entries.map { .init(id: $0.id, name: $0.name, count: Int($0.useCount)) }
            examBook = loadExams()
            let undo = try client.getUndoStatus()
            undoLabel = undo.undo; redoLabel = undo.redo
            examBook = loadExams()
            revision += 1
            #if os(macOS)
            if !marked.isEmpty { marked = marked.filter { deck($0) != nil } }
            if let id = route.deckID, deck(id) == nil { trail = []; go(.today) }
            #endif
        } catch { errorMessage = error.localizedDescription }
    }

    private static func deck(_ node: Anki_Decks_DeckTreeNode, parent: String) -> Deck {
        let path = parent.isEmpty ? node.name : parent + "::" + node.name
        let children = node.children.map { deck($0, parent: path) }
        return Deck(id: node.deckID, name: node.name, path: path, level: Int(node.level),
                    new: Int(node.newCount), learn: Int(node.learnCount), due: Int(node.reviewCount),
                    total: Int(node.totalIncludingChildren), filtered: node.filtered,
                    children: children.isEmpty ? nil : children)
    }
    private static func flatten(_ deck: Deck) -> [Deck] { [deck] + (deck.children ?? []).flatMap(flatten) }

    func deck(_ id: Int64) -> Deck? { flatDecks.first { $0.id == id } ?? flatArchive.first { $0.id == id } }
    #if os(macOS)
    var currentDeckID: Int64? { if let session { session.deckID } else { route.deckID } }
    #endif
    var totalReady: Int { decks.reduce(0) { $0 + $1.ready } }

    /// Führt eine Änderung aus, meldet Fehler und lädt danach neu.
    @discardableResult
    func perform<T>(_ message: String? = nil, _ work: (AnkiCoreBackendClient) throws -> T) -> T? {
        do {
            let result = try work(client)
            reload()
            if let message { toast = message }
            return result
        } catch { errorMessage = error.localizedDescription; return nil }
    }

    func performSlow<T: Sendable>(_ title: String, reloading: Bool = true, _ work: @escaping @Sendable (AnkiCoreBackendClient) throws -> T) async -> T? {
        busy = title
        defer { busy = nil }
        await Sync.shared.settle()
        do {
            let result = try await client.runAsync(work)
            if reloading { reload() }
            return result
        } catch { errorMessage = error.localizedDescription; return nil }
    }

    func undo() {
        guard !undoLabel.isEmpty else { return }
        let label = undoLabel
        perform(L("Rückgängig: \(label)")) { _ = try $0.undo() }
        session?.undone()
    }
    func redo() {
        guard !redoLabel.isEmpty else { return }
        perform { _ = try $0.redo() }
        session?.load()
    }

    // MARK: Stapel

    #if os(macOS)
    /// Nach dem Lernen steht man wieder auf der Übersicht.
    func study(_ id: Int64) { go(.deck(id)); refreshExams(); session = ReviewSession(library: self, deckID: id) }

    func createDeck(_ name: String) {
        let id = perform { client -> Int64 in
            var deck = try client.newDeck()
            deck.name = name
            return try client.addDeck(deck).id
        }
        if let id { go(.deck(id)) }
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
        perform { var r = Anki_Decks_RenameDeckRequest(); r.deckID = id; r.newName = name; _ = try $0.renameDeck(r) }
    }
    func deleteDeck(_ id: Int64) {
        perform(L("Stapel gelöscht")) { var r = Anki_Decks_DeckIds(); r.dids = [id]; _ = try $0.removeDecks(r) }
    }
    func moveDeck(_ id: Int64, under parent: Int64) {
        guard id != parent else { return }
        perform { var r = Anki_Decks_ReparentDecksRequest(); r.deckIds = [id]; r.newParent = parent; _ = try $0.reparentDecks(r) }
    }

    // MARK: Karten

    func search(_ query: String, sort: String, reverse: Bool) throws -> [Int64] {
        var request = Anki_Search_SearchRequest()
        request.search = query
        request.order.builtin.column = sort
        request.order.builtin.reverse = reverse
        return try client.searchCards(request).ids
    }
    func card(_ id: Int64) -> Anki_Cards_Card? {
        var request = Anki_Cards_CardId(); request.cid = id
        return try? client.getCard(request)
    }
    func note(_ id: Int64) -> Anki_Notes_Note? {
        var request = Anki_Notes_NoteId(); request.nid = id
        return try? client.getNote(request)
    }
    func noteType(_ id: Int64) -> Anki_Notetypes_Notetype? {
        var request = Anki_Notetypes_NotetypeId(); request.ntid = id
        return try? client.getNotetype(request)
    }
    func noteIDs(for cards: some Sequence<Int64>) -> [Int64] {
        Array(Set(cards.compactMap { card($0)?.noteID }))
    }
    func suspend(_ ids: [Int64], mode: Anki_Scheduler_BuryOrSuspendCardsRequest.Mode = .suspend) {
        perform { var r = Anki_Scheduler_BuryOrSuspendCardsRequest(); r.cardIds = ids; r.mode = mode; _ = try $0.buryOrSuspendCards(r) }
    }
    func restore(_ ids: [Int64]) {
        perform { var r = Anki_Cards_CardIds(); r.cids = ids; _ = try $0.restoreBuriedAndSuspendedCards(r) }
    }
    func flag(_ ids: [Int64], _ flag: Int) {
        perform { var r = Anki_Cards_SetFlagRequest(); r.cardIds = ids; r.flag = UInt32(flag); _ = try $0.setFlag(r) }
    }
    func move(_ ids: [Int64], to deck: Int64) {
        perform(L("\(ids.count) verschoben")) { var r = Anki_Cards_SetDeckRequest(); r.cardIds = ids; r.deckID = deck; _ = try $0.setDeck(r) }
    }
    func delete(cards ids: [Int64]) {
        perform(L("Gelöscht")) { var r = Anki_Notes_RemoveNotesRequest(); r.cardIds = ids; _ = try $0.removeNotes(r) }
        #if os(macOS)
        selection.subtract(ids)
        #endif
    }
    func reset(_ ids: [Int64]) {
        perform(L("Zurückgesetzt")) {
            var r = Anki_Scheduler_ScheduleCardsAsNewRequest()
            r.cardIds = ids; r.log = true; r.restorePosition = true
            _ = try $0.scheduleCardsAsNew(r)
        }
    }
    func setDue(_ ids: [Int64], days: String) {
        perform(L("Fälligkeit gesetzt")) { var r = Anki_Scheduler_SetDueDateRequest(); r.cardIds = ids; r.days = days; _ = try $0.setDueDate(r) }
    }
    func tag(_ ids: [Int64], _ tags: String, remove: Bool = false) {
        let notes = noteIDs(for: ids)
        perform {
            var r = Anki_Tags_NoteIdsAndTagsRequest(); r.noteIds = notes; r.tags = tags
            _ = remove ? try $0.removeNoteTags(r) : try $0.addNoteTags(r)
        }
    }

    func addMedia(_ data: Data, name: String) -> String? {
        var request = Anki_Media_AddMediaFileRequest()
        request.desiredName = name; request.data = data
        do { return try client.addMediaFile(request).val } catch { errorMessage = error.localizedDescription; return nil }
    }

    /// Jeder Bereich (relativ zur Bildgröße) wird eine Karte.
    func addOcclusion(image: URL, masks: [CGRect], hideAll: Bool, header: String, deck: Int64) -> Void? {
        func f(_ v: CGFloat) -> String { String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), v) }
        let text = masks.enumerated().map { i, r in
            "{{c\(i + 1)::image-occlusion:rect:left=\(f(r.minX)):top=\(f(r.minY)):width=\(f(r.width)):height=\(f(r.height))\(hideAll ? ":oi=1" : "")}}<br>"
        }.joined(separator: "\n")
        return perform(L("Karten erstellt")) { client in
            func find() throws -> Int64? {
                try client.getNotetypeNames().entries.first { entry in
                    var id = Anki_Notetypes_NotetypeId(); id.ntid = entry.id
                    return try client.getNotetype(id).config.originalStockKind == .imageOcclusion
                }?.id
            }
            if try find() == nil { _ = try client.addImageOcclusionNotetype() }
            var target = DeckID(); target.did = deck
            _ = try client.setCurrentDeck(target)
            var request = Anki_ImageOcclusion_AddImageOcclusionNoteRequest()
            request.imagePath = image.path; request.occlusions = text; request.header = header
            request.notetypeID = try find() ?? 0
            _ = try client.addImageOcclusionNote(request)
        }
    }

    // MARK: Sicherung

    func backup(force: Bool = true) throws {
        var request = Anki_Collection_CreateBackupRequest()
        request.backupFolder = backupFolder.path; request.force = force; request.waitForCompletion = true
        _ = try client.createBackup(request)
        #if os(macOS)
        try shelf.backup(to: backupFolder)
        #endif
    }

    func importCollection(_ url: URL) async {
        let request: Anki_ImportExport_ImportCollectionPackageRequest = {
            var r = Anki_ImportExport_ImportCollectionPackageRequest()
            r.colPath = root.appending(path: "collection.anki2").path
            r.backupPath = url.path
            r.mediaFolder = mediaFolder.path
            r.mediaDb = root.appending(path: "collection.media.db2").path
            return r
        }()
        busy = L("Sammlung wird ersetzt")
        defer { busy = nil }
        await Sync.shared.settle()
        do {
            try backup()
            try client.closeCollection(.init())
            do { try await client.runAsync { try $0.importCollectionPackage(request) } }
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
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
