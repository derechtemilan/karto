import Foundation
import WidgetKit

/// Rechnet aus, was die Widgets zeigen, und stößt sie an.
@MainActor
enum WidgetFeed {
    private static let days = 8

    static func update(_ library: Library) async {
        guard library.busy == nil, let snapshot = await snapshot(library) else { return }
        if (try? snapshot.write()) == true { WidgetCenter.shared.reloadAllTimelines() }
    }

    static func snapshot(_ library: Library) async -> WidgetSnapshot? {
        guard let graphs = await library.graphs() else { return nil }
        let stats = StudyStats(graphs, days: 30), pace = stats.pace, count = days, hidden = library.archiveRoot?.id
        let coming = try? await library.core.background { core -> [WidgetSnapshot.Day] in
            // Der Tag wechselt zur eingestellten Uhrzeit, nicht um Mitternacht.
            let next = try core.today().next
            let starts = (0..<count).map { Calendar.current.date(byAdding: .day, value: $0 - 1, to: next)! }
            return zip(starts, try core.trees(at: [.now] + starts.dropFirst())).map { start, all in
                let decks = all.filter { $0.id != hidden }
                let new = decks.reduce(0) { $0 + $1.new }, learn = decks.reduce(0) { $0 + $1.learn }, due = decks.reduce(0) { $0 + $1.due }
                // Wiederholungen zuerst, wie auf der Startseite.
                let first = decks.filter { $0.new + $0.learn + $0.due > 0 }
                    .sorted { ($0.learn + $0.due, $0.new) > ($1.learn + $1.due, $1.new) }
                    .prefix(3).map { WidgetSnapshot.Deck(name: $0.name, left: $0.new + $0.learn + $0.due) }
                return .init(start: start, new: new, learn: learn, due: due, minutes: StudyStats.minutes(new: new, learn: learn, due: due, seconds: pace), decks: first)
            }
        }
        guard let coming else { return nil }
        return WidgetSnapshot(days: coming, answers: (0..<365).map { graphs.answers(on: -$0) }, retention: stats.retention)
    }
}
