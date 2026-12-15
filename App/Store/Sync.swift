import Foundation
import Observation

/// Sync über den eigenen Speicher des Nutzers: iCloud oder Google Drive.
///
/// Mit abgeglichen werden Karten, Stapel, Optionen, Lernstand und alle Antworten, also auch die Statistik.
/// Darstellung, Agent-Chats und Verbrauch bleiben auf dem Gerät.
@MainActor @Observable
final class Sync {
    static let shared = Sync()

    var enabled: Bool { didSet { defaults.set(enabled, forKey: "syncEnabled"); if enabled, !oldValue { Task { await now() } } } }
    var provider: CloudProvider {
        didSet {
            guard provider != oldValue else { return }
            defaults.set(provider.rawValue, forKey: "syncProvider")
            choosing = false; problem = nil; warning = nil; loadLast()
            if enabled { Task { await now() } }
        }
    }
    var media: Bool { didSet { defaults.set(media, forKey: "syncMedia") } }

    private(set) var running = false
    private(set) var problem: String?
    private(set) var warning: String?
    private(set) var last: Date?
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
        let home = ProcessInfo.processInfo.environment["KARTO_HOME"].map { URL(filePath: $0) } ?? URL.applicationSupportDirectory.appending(path: "Karto")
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
        #if KARTO_KERN
        // Den Sync bekommt der eigene Kern erst in Etappe 6. Bis dahin rührt die Testfassung die Cloud nicht an.
        return L("In dieser Testfassung ausgeschaltet")
        #else
        if testFolder != nil { return nil }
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
        #if !KARTO_KERN
        if quiet, !anytime, library.session != nil { return }
        running = true; problem = nil
        if !quiet { library.busy = L("Wird synchronisiert") }
        defer {
            running = false
            if library.busy == L("Wird synchronisiert") { library.busy = nil }
        }
        do {
            let (store, key) = try await makeStore()
            let run = library.syncRun(store: store, media: media, provider: key)
            let start = Date.now.timeIntervalSince1970
            var state = run.loadState()
            let remote = try await run.look()
            if run.verify(remote, &state) {
                // Der letzte Stand von hier ist in der Cloud untergegangen. Alles seit dem letzten sicheren Sync geht noch einmal mit.
                library.close()
                do { try SyncRun.remark(run.collection, since: state.confirmedTime) } catch { library.reopen(); throw error }
                library.reopen()
            }
            if choice != nil { try library.backup() }
            let seen = library.revision
            let (outcome, next) = try await Task.detached { [state] in
                var state = state
                let outcome = try await run.merge(remote, &state, choice: choice, start: start)
                return (outcome, state)
            }.value
            state = next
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
            }
        } catch {
            problem = error.localizedDescription
            if !quiet { library.errorMessage = L("Sync: \(error.localizedDescription)") }
        }
        #endif
    }

    /// Wartet, bis ein laufender Abgleich fertig ist.
    func settle() async {
        while running { try? await Task.sleep(for: .milliseconds(100)) }
    }

    /// Entfernt die Kopie in der Cloud und schaltet den Sync aus. Die Karten auf den Geräten bleiben.
    func deleteCloudCopy() async {
        guard !running, let library else { return }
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
