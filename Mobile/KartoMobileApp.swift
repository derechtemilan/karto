import AVFoundation
import SwiftUI

@main
struct KartoMobileApp: App {
    @AppStorage("appearance") private var appearance = "system"
    @Environment(\.scenePhase) private var phase
    @State private var library: Library?
    @State private var failure: String?
    @State private var flow = Flow()

    init() {
        // Ton der Karten soll auch bei stummgeschaltetem iPhone kommen, ohne Musik zu unterbrechen.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers])
        do {
            let library = try Library()
            _library = State(initialValue: library)
            Self.secure(library)
        }
        catch { _failure = State(initialValue: error.localizedDescription) }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let library {
                    HomeView().environment(library).environment(flow)
                        .onAppear { Sync.shared.background = { BackgroundLoad.start() }; Sync.shared.attach(library) }
                        .task(id: library.quietRevision) { if library.session == nil { await WidgetFeed.update(library) } }
                        // Nach einer Lernrunde gleich abgleichen.
                        .onChange(of: library.session == nil) { _, ended in if ended { Task { await Sync.shared.now(quiet: true) } } }
                        .alert("Welche Sammlung soll bleiben?", isPresented: Binding { Sync.shared.choosing } set: { Sync.shared.choosing = $0 }) {
                            Button("Aus \(Sync.shared.provider.name) übernehmen") { Task { await Sync.shared.now(choice: .cloud) } }
                            Button("Dieses iPhone behalten") { Task { await Sync.shared.now(choice: .device) } }
                            Button("Später", role: .cancel) {}
                        } message: { Text("Hier und in der Cloud liegen verschiedene Sammlungen. Die andere wird ersetzt, vorher legt Karto eine Sicherung an.") }
                } else {
                    ContentUnavailableView("Sammlung konnte nicht geöffnet werden", image: Glyph.box.name(filled: false), description: Text(failure ?? ""))
                }
            }
            .preferredColorScheme(["light": .light, "dark": .dark][appearance])
            .tint(.primary)
            .scrollIndicators(.hidden)
        }
        .onChange(of: phase) { old, new in
            guard let library else { return }
            library.keysBusy = new != .active
            if new == .background { backup(library); sync(); widgets(library) }
            // Über Nacht kann ein neuer Lerntag begonnen haben.
            if new == .active, old != .active, library.session == nil { library.reload(); if !Sync.shared.running { library.refreshExams() } }
            // Aus dem Hintergrund kommt iOS über „inactive“, nie direkt.
            if new == .active, old != .active { Task { await Sync.shared.refresh() } }
        }
    }

    /// Beim Verlassen noch abgleichen, auch mitten in einer Lernrunde. iOS lässt dafür etwa 30 Sekunden.
    private func sync() {
        guard Sync.shared.enabled, Sync.shared.dirty else { return }
        let app = UIApplication.shared
        var task = UIBackgroundTaskIdentifier.invalid
        task = app.beginBackgroundTask { app.endBackgroundTask(task) }
        Task {
            await Sync.shared.now(quiet: true, anytime: true)
            app.endBackgroundTask(task)
        }
    }

    /// Wer mitten in einer Lernrunde geht, soll im Widget trotzdem den neuen Stand sehen.
    private func widgets(_ library: Library) {
        guard library.session != nil else { return }
        let app = UIApplication.shared
        var task = UIBackgroundTaskIdentifier.invalid
        task = app.beginBackgroundTask { app.endBackgroundTask(task) }
        Task {
            await WidgetFeed.update(library)
            app.endBackgroundTask(task)
        }
    }

    /// Bis zur Umstellung schrieb Ankis Kern diese Sammlung. Bevor der eigene zum ersten Mal etwas ändert, entsteht einmal eine Sicherung.
    private static func secure(_ library: Library) {
        let key = "coreSecured"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        do {
            if !library.flatDecks.isEmpty || !library.flatArchive.isEmpty { try library.backup() }
            UserDefaults.standard.set(true, forKey: key)
        } catch { library.errorMessage = L("Sicherung: \(error.localizedDescription)") }
    }

    /// Der Kern legt höchstens alle halbe Stunde eine Sicherung an und räumt alte selbst auf.
    private func backup(_ library: Library) {
        guard library.busy == nil else { return }
        let app = UIApplication.shared
        var task = UIBackgroundTaskIdentifier.invalid
        task = app.beginBackgroundTask { app.endBackgroundTask(task) }
        Task { [folder = library.backupFolder] in
            try? await library.core.background { try $0.backup(to: folder, force: false) }
            app.endBackgroundTask(task)
        }
    }
}

/// Was über den Tabs liegt: Dateiauswahl und Import.
@MainActor @Observable
final class Flow {
    struct File: Identifiable { let url: URL; var id: String { url.path } }
    var picking = false
    var file: File?

    /// Holt die Datei in den eigenen Bereich, dort bleibt sie bis zum Ende des Imports lesbar.
    func take(_ url: URL) async throws {
        let copy = try await Task.detached {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let folder = FileManager.default.temporaryDirectory.appending(path: "import-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let target = folder.appending(path: url.lastPathComponent)
            // Über AirDrop geöffnete Dateien liegen bereits in der App und werden sonst nie gelöscht.
            if url.path.contains("/Documents/Inbox/") { try FileManager.default.moveItem(at: url, to: target) }
            else { try FileManager.default.copyItem(at: url, to: target) }
            return target
        }.value
        file = File(url: copy)
    }
    func drop(_ file: File) { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
}
