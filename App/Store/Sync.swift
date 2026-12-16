import Foundation
import Observation

/// Sync über den eigenen Speicher des Nutzers: iCloud oder Google Drive.
///
/// Mit abgeglichen werden Karten, Stapel, Optionen, Lernstand und alle Antworten, also auch die Statistik.
/// Darstellung, Agent-Chats und Verbrauch bleiben auf dem Gerät.
@MainActor @Observable
final class Sync {
    static let shared = Sync()

    var enabled: Bool { didSet { defaults.set(enabled, forKey: "syncEnabled"); if !enabled { stopPictures() }; if enabled, !oldValue { Task { await now() } } } }
    var provider: CloudProvider {
        didSet {
            guard provider != oldValue else { return }
            defaults.set(provider.rawValue, forKey: "syncProvider")
            stopPictures()
            choosing = false; problem = nil; warning = nil; loadLast()
            if enabled { Task { await now() } }
        }
    }
    var media: Bool { didSet { defaults.set(media, forKey: "syncMedia"); if !media { stopPictures() } } }

    private(set) var running = false
    private(set) var problem: String?
    private(set) var warning: String?
    private(set) var last: Date?
    /// Viele Bilder und Töne kommen nach den Karten, ohne dass man darauf warten muss.
    private(set) var pictures: (done: Int, all: Int)?
    /// Bittet das System, das Laden auch im Hintergrund weiterlaufen zu lassen. Gesetzt auf dem iPhone, siehe `BackgroundLoad`.
    @ObservationIgnored var background: (@MainActor () -> Void)?
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// Ab so vielen neuen Dateien kommen die Karten zuerst.
    private static let patience = 20
    /// Cloud und Gerät passen nicht zusammen. Der Nutzer entscheidet, welche Sammlung bleibt.
    var choosing = false
    let google: GoogleDrive

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private weak var library: Library?
    @ObservationIgnored private var syncedRevision = -1
    @ObservationIgnored private var timer: Task<Void, Never>?

    /// Zum Testen: ein gewöhnlicher Ordner statt iCloud oder Google Drive.
    private var testFolder: URL? { ProcessInfo.processInfo.environment["KARTO_SYNC_FOLDER"].map { URL(filePath: $0) } }

    private init() {
        enabled = defaults.bool(forKey: "syncEnabled")
        provider = defaults.string(forKey: "syncProvider").flatMap(CloudProvider.init(rawValue:)) ?? .iCloud
        media = defaults.object(forKey: "syncMedia") as? Bool ?? true
        let home = Home.folder
        google = GoogleDrive(home: home)
    }

    /// Startet den Sync beim Öffnen und danach alle zehn Minuten, wenn sich etwas geändert hat.
    func attach(_ library: Library) {
        guard self.library !== library else { return }
        self.library = library
        loadLast()
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            await self?.now(quiet: true)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(600))
                guard let self, let library = self.library, library.revision != self.syncedRevision else { continue }
                await self.now(quiet: true)
            }
        }
    }

    /// Warum der Sync gerade nicht laufen kann.
    var unavailable: String? {
        if testFolder != nil { return nil }
        #if KARTO_TESTFASSUNG
        // Die Testfassung rührt die echte Cloud nicht an. Geprüft wird gegen einen Ordner.
        return L("In dieser Testfassung ausgeschaltet")
        #else
        switch provider {
        case .iCloud: return ICloud.available ? nil : L("Auf diesem Gerät ist iCloud nicht angemeldet")
        case .googleDrive:
            if !GoogleDrive.configured { return L("Google Drive ist in Karto noch nicht eingerichtet") }
            return google.connected ? nil : L("Google-Konto verbinden")
        }
        #endif
    }

    /// Hat sich seit dem letzten Sync etwas geändert?
    var dirty: Bool { library.map { $0.revision != syncedRevision } ?? false }

    /// Eine Zeile zum Stand, für die Einstellungen.
    var summary: String {
        if let problem { return problem }
        if enabled, let reason = unavailable { return reason }
        if running { return L("Wird synchronisiert") }
        if let pictures { return L("Bilder und Audio: \(pictures.done) von \(pictures.all)") }
        if let warning { return warning }
        guard let last else { return enabled ? L("Noch nicht synchronisiert") : L("Aus") }
        return L("Zuletzt \(last.formatted(.relative(presentation: .named)))")
    }

    /// Automatischer Abgleich, wenn sich etwas geändert hat oder der letzte länger her ist.
    func refresh(olderThan seconds: TimeInterval = 120, anytime: Bool = false) async {
        guard dirty || (last.map { Date.now.timeIntervalSince($0) > seconds } ?? true) else { return }
        await now(quiet: true, anytime: anytime)
    }

    /// Gleicht ab. `quiet` für automatische Läufe: kein Hinweis, und nicht während einer Lernrunde, außer bei `anytime`.
    func now(choice: SyncChoice? = nil, quiet: Bool = false, anytime: Bool = false) async {
        // Import, Export und Zurückspielen schließen die Sammlung. Dazwischen darf kein Abgleich laufen.
        guard enabled, !running, let library, library.busy == nil, unavailable == nil else { return }
        if quiet, !anytime, library.session != nil { return }
        running = true; problem = nil
        if !quiet { library.busy = L("Wird synchronisiert") }
        defer {
            running = false
            if library.busy == L("Wird synchronisiert") { library.busy = nil }
        }
        do {
            let (store, key) = try await makeStore()
            let run = SyncRun(core: library.core, store: store, place: library.place, media: media && loading == nil, provider: key, patience: Self.patience)
            let start = Date.now.timeIntervalSince1970
            var state = run.loadState()
            let remote = try await run.look()
            if run.verify(remote, &state) {
                // Der letzte Stand von hier ist in der Cloud untergegangen. Alles seit dem letzten sicheren Sync geht noch einmal mit.
                try run.remark(state)
            }
            if choice != nil || state.core ?? "anki" != library.core.name { try library.backup() }
            let seen = library.revision
            func merge(_ choice: SyncChoice?) async throws -> SyncRun.Outcome {
                let (outcome, next) = try await Task.detached { [state] in
                    var state = state
                    let outcome = try await run.merge(remote, &state, choice: choice, start: start)
                    return (outcome, state)
                }.value
                state = next
                return outcome
            }
            var outcome = try await merge(choice)
            if case .needsChoice = outcome, let safe = run.safeChoice(remote, state) {
                try library.backup()
                outcome = try await merge(safe)
            }
            switch outcome {
            case .needsChoice:
                choosing = true
                if quiet { library.toast = L("Sync wartet auf deine Entscheidung") }
            case .done(_, let note):
                choosing = false
                warning = note
                // Was während des Abgleichs dazukam, ist noch nicht übertragen.
                let edited = library.revision != seen
                library.reload()
                last = state.last.map { Date(timeIntervalSince1970: $0) }
                syncedRevision = edited ? -1 : library.revision
                // Ein Termin vom anderen Gerät gilt auch hier sofort.
                library.refreshExams()
                if !quiet, library.busy == L("Wird synchronisiert") { library.busy = nil; library.toast = L("Synchronisiert") }
                if state.waiting ?? 0 > 0 { loadPictures(run) }
            }
        } catch {
            problem = error.localizedDescription
            if !quiet { library.errorMessage = L("Sync: \(error.localizedDescription)") }
        }
    }

    /// Baut Notiztypen um. Der Sync kann das nicht zusammenführen, danach gilt eine Seite ganz.
    /// Darum vorher abgleichen und sichern und das Ergebnis gleich übertragen. Ohne Netz geht es beim nächsten Abgleich mit.
    func rebuild(_ work: @MainActor () -> Void) async {
        guard let library else { return work() }
        await settle()
        await now()
        guard !choosing else { library.toast = L("Sync wartet auf deine Entscheidung"); return }
        if problem != nil { library.errorMessage = nil }
        do { try library.backup() } catch { library.errorMessage = error.localizedDescription; return }
        guard let (_, key) = try? await makeStore() else { return work() }
        let run = SyncRun(core: library.core, store: FolderStore(folder: library.root), place: library.place, media: false, provider: key)
        work()
        var state = run.loadState()
        guard state.basis != nil, let local = try? run.local() else { return }
        state.rebuilt = local.schema
        try? run.save(state)
        await now(quiet: true, anytime: true)
    }

    /// Holt offene Bilder und Töne neben dem Lernen. Danach übernimmt sie ein kurzer Abgleich.
    /// Bricht es ab, macht der nächste Abgleich dort weiter.
    private func loadPictures(_ run: SyncRun) {
        guard loading == nil else { return }
        pictures = (0, run.loadState().waiting ?? 0)
        loading = Task { [weak self] in
            var complete = false
            do {
                let remote = try await run.look()
                try await run.fetchMedia(remote) { done, all in Task { @MainActor in self?.arrived(done, all) } }
                complete = true
            } catch {
                if !Task.isCancelled { self?.problem = error.localizedDescription }
            }
            guard let self, !Task.isCancelled else { return }
            self.loading = nil; self.pictures = nil
            guard complete else { return }
            await self.settle()
            await self.now(quiet: true, anytime: true)
        }
        background?()
    }
    private func arrived(_ done: Int, _ all: Int) {
        guard let pictures, loading != nil, done >= pictures.done || all != pictures.all else { return }
        self.pictures = (done, all)
    }
    private func stopPictures() { loading?.cancel(); loading = nil; pictures = nil }

    /// Wartet, bis ein laufender Abgleich fertig ist.
    func settle() async {
        while running { try? await Task.sleep(for: .milliseconds(100)) }
    }

    /// Entfernt die Kopie in der Cloud und schaltet den Sync aus. Die Karten auf den Geräten bleiben.
    func deleteCloudCopy() async {
        guard !running, let library else { return }
        stopPictures()
        enabled = false
        running = true; problem = nil
        defer { running = false }
        do {
            let (store, key) = try await makeStore()
            for item in try await store.list() { try await store.delete(item.name) }
            let folder = library.root.appending(path: "Sync")
            for name in ["zustand-\(key).json", "server-\(key)"] { try? FileManager.default.removeItem(at: folder.appending(path: name)) }
            last = nil; choosing = false; warning = nil
            library.toast = L("Kopie in der Cloud gelöscht")
        } catch {
            problem = error.localizedDescription
            library.errorMessage = L("Löschen: \(error.localizedDescription)")
        }
    }

    private func makeStore() async throws -> (any CloudStore, String) {
        if let testFolder { return (FolderStore(folder: testFolder), "ordner") }
        switch provider {
        case .iCloud:
            guard let folder = await Task.detached(operation: { ICloud.folder() }).value else { throw CloudError.noICloud }
            return (FolderStore(folder: folder, coordinated: true), provider.rawValue)
        case .googleDrive:
            guard google.connected else { throw CloudError.notConnected }
            let google = self.google
            return (DriveStore(token: { try await google.accessToken() }), provider.rawValue)
        }
    }

    private func loadLast() {
        guard let library else { return }
        let key = testFolder == nil ? provider.rawValue : "ordner"
        let file = library.root.appending(path: "Sync/zustand-\(key).json")
        let state = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(SyncState.self, from: $0) }
        last = state?.last.map { Date(timeIntervalSince1970: $0) }
    }
}
