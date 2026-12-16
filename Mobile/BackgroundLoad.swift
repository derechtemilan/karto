import BackgroundTasks
import UIKit

/// Lässt das Laden vieler Bilder weiterlaufen, wenn man Karto verlässt. iOS zeigt dazu selbst den Fortschritt an, auch auf dem Sperrbildschirm.
/// Beendet iOS es vorzeitig, ist nichts verloren: Beim nächsten Öffnen geht es mit den fehlenden Dateien weiter.
@MainActor
enum BackgroundLoad {
    private static let prefix = (Bundle.main.bundleIdentifier ?? "app.karto.ios") + ".bilder."

    static func start() {
        let id = prefix + UUID().uuidString
        BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { task in
            guard let task = task as? BGContinuedProcessingTask else { return task.setTaskCompleted(success: false) }
            MainActor.assumeIsolated { follow(task) }
        }
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: L("Karto lädt deine Bilder"), subtitle: L("Lernen kannst du schon"))
        request.strategy = .fail
        do { try BGTaskScheduler.shared.submit(request) } catch { bridge() }
    }

    private static func follow(_ task: BGContinuedProcessingTask) {
        let work = Task {
            while let state = Sync.shared.pictures, !Task.isCancelled {
                task.progress.totalUnitCount = Int64(max(1, state.all)); task.progress.completedUnitCount = Int64(state.done)
                task.updateTitle(L("Karto lädt deine Bilder"), subtitle: L("\(state.done) von \(state.all)"))
                try? await Task.sleep(for: .seconds(1))
            }
            guard !Task.isCancelled else { return }
            // Der kurze Abgleich danach gehört noch dazu.
            await Sync.shared.settle()
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = { work.cancel(); task.setTaskCompleted(success: false) }
    }

    /// Ohne diese Anzeige bleiben nach dem Verlassen etwa 30 Sekunden.
    private static func bridge() {
        let app = UIApplication.shared
        var id = UIBackgroundTaskIdentifier.invalid
        id = app.beginBackgroundTask { app.endBackgroundTask(id) }
        Task {
            while Sync.shared.pictures != nil { try? await Task.sleep(for: .seconds(1)) }
            await Sync.shared.settle()
            app.endBackgroundTask(id)
        }
    }
}
