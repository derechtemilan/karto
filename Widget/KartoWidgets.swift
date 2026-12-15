import SwiftUI
import WidgetKit

@main
struct KartoWidgets: WidgetBundle {
    var body: some Widget { LeftWidget(); StatsWidget(); OverviewWidget() }
}

struct Entry: TimelineEntry { let date: Date; let snapshot: WidgetSnapshot? }

/// Ein Eintrag je Tag. Die App rechnet die nächsten Tage voraus und stößt das Widget an, sobald sich etwas ändert.
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now, snapshot: current().first?.snapshot ?? (context.isPreview ? .sample : nil)))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let entries = current()
        completion(Timeline(entries: entries.isEmpty ? [Entry(date: .now, snapshot: nil)] : entries, policy: .never))
    }
    private func current() -> [Entry] {
        guard let snapshot = WidgetSnapshot.read(), !snapshot.days.isEmpty else { return [] }
        let today = snapshot.days.lastIndex { $0.start <= .now } ?? 0
        return snapshot.days.indices.dropFirst(today).map { Entry(date: $0 == today ? .now : snapshot.days[$0].start, snapshot: snapshot.seen(from: $0)) }
    }
}

struct LeftWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "left", provider: Provider()) { entry in
            Filled(entry: entry) { LeftView(snapshot: $0) }.containerBackground(Look.green, for: .widget)
        }
        .configurationDisplayName("Karten übrig").description("Wie viele Karten heute noch warten.").supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct StatsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "stats", provider: Provider()) { entry in
            Filled(entry: entry) { StatsView(snapshot: $0) }.containerBackground(Look.surface, for: .widget)
        }
        .configurationDisplayName("Analyse").description("Aktivität, Serie und wie viel du behältst.").supportedFamilies([.systemMedium])
    }
}

struct OverviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "overview", provider: Provider()) { entry in
            Filled(entry: entry) { OverviewView(snapshot: $0) }.containerBackground(Look.surface, for: .widget)
        }
        .configurationDisplayName("Überblick").description("Karten für heute und deine Analyse zusammen.").supportedFamilies([.systemLarge])
    }
}

/// Vor dem ersten Öffnen der App gibt es noch keine Zahlen.
private struct Filled<Content: View>: View {
    let entry: Entry
    @ViewBuilder let content: (WidgetSnapshot) -> Content
    var body: some View {
        if let snapshot = entry.snapshot { content(snapshot) }
        else { Text("Öffne Karto einmal, dann stehen hier deine Zahlen.").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
    }
}

extension WidgetSnapshot {
    /// Für die Vorschau in der Widget-Auswahl.
    static let sample = WidgetSnapshot(
        days: [.init(start: Calendar.current.startOfDay(for: .now), new: 20, learn: 4, due: 17, minutes: 9, decks: [.init(name: L("Spanisch"), left: 23), .init(name: L("Biologie"), left: 12), .init(name: L("Hauptstädte"), left: 6)])],
        answers: (0..<200).map { day in day % 11 == 7 || day > 160 ? 0 : 12 + (day * 37) % 41 }, retention: 0.92)
}
