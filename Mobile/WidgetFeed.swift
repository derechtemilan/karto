import AnkiCore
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
        let coming = try? await library.client.runAsync { client -> [WidgetSnapshot.Day] in
            // Der Tag wechselt zur eingestellten Uhrzeit, nicht um Mitternacht.
            let next = Date(timeIntervalSince1970: TimeInterval(try client.schedTimingToday().nextDayAt))
            return try (0..<count).map { offset in
                let start = Calendar.current.date(byAdding: .day, value: offset - 1, to: next)!
                var request = Anki_Decks_DeckTreeRequest()
                request.now = Int64((offset == 0 ? Date.now : start).timeIntervalSince1970)
                let decks = try client.deckTree(request).children.filter { $0.deckID != hidden }
                let new = decks.reduce(0) { $0 + Int($1.newCount) }, learn = decks.reduce(0) { $0 + Int($1.learnCount) }, due = decks.reduce(0) { $0 + Int($1.reviewCount) }
                // Wiederholungen zuerst, wie auf der Startseite.
                let first = decks.filter { $0.newCount + $0.learnCount + $0.reviewCount > 0 }
                    .sorted { ($0.learnCount + $0.reviewCount, $0.newCount) > ($1.learnCount + $1.reviewCount, $1.newCount) }
                    .prefix(3).map { WidgetSnapshot.Deck(name: $0.name, left: Int($0.newCount + $0.learnCount + $0.reviewCount)) }
                return .init(start: start, new: new, learn: learn, due: due, minutes: StudyStats.minutes(new: new, learn: learn, due: due, seconds: pace), decks: first)
            }
        }
        guard let coming else { return nil }
        return WidgetSnapshot(days: coming, answers: (0..<365).map { graphs.answers(on: -$0) }, retention: stats.retention)
    }
}
