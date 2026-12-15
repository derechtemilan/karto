import AnkiCore
import Charts
import SwiftUI

struct StatsPage: View {
    @Environment(Library.self) private var library
    @State private var graphs: Anki_Stats_GraphsResponse?
    @State private var days = 30
    @State private var picked: Date?

    var body: some View {
        NavigationStack {
            Group {
                if let graphs, !graphs.reviews.count.isEmpty { content(graphs) }
                else if graphs != nil { ContentUnavailableView("Noch keine Antworten", image: Glyph.pie.name(filled: false), description: Text("Nach der ersten Lernrunde steht hier dein Fortschritt.")) }
                else { ProgressView() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemGroupedBackground))
            .safeAreaBar(edge: .top) { Header(L("Statistik")) }
            .navigationTitle("Statistik").toolbarVisibility(.hidden, for: .navigationBar)
        }
        .task(id: library.quietRevision) { if library.session == nil { await load() } }
    }
    private func load() async {
        var fresh = await library.graphs()
        // Im Archiv liegende Karten stehen nicht mehr an. Gelernt wurden sie trotzdem, der Rückblick behält sie.
        if !library.activeScope.isEmpty, let coming = await library.graphs(library.activeScope)?.futureDue { fresh?.futureDue = coming }
        graphs = fresh
    }

    private func content(_ graphs: Anki_Stats_GraphsResponse) -> some View {
        let stats = StudyStats(graphs, days: days)
        return ScrollView {
            VStack(spacing: 16) {
                Picker("Zeitraum", selection: $days) { Text("30 Tage").tag(30); Text("90 Tage").tag(90); Text("Jahr").tag(365) }.pickerStyle(.segmented)
                box { hero(stats) }
                HStack(spacing: 12) {
                    tile(stats.retention.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "–", L("Behalten"))
                    tile(Self.short(stats.minutes), L("Lernzeit"))
                    tile((Double(stats.answers) / Double(days)).formatted(.number.precision(.fractionLength(0...1))), L("Pro Tag"))
                }
                .fixedSize(horizontal: false, vertical: true)
                box { ActivityGrid(graphs: graphs) }
                box { forecast(graphs) }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
        }
    }

    private func box(@ViewBuilder _ content: () -> some View) -> some View {
        content().padding(Wallet.inset).frame(maxWidth: .infinity, alignment: .leading).background(Color(uiColor: .secondarySystemGroupedBackground), in: Wallet.shape)
    }
    /// Kurz genug für eine Kachel: „79 Min“, „5,4 Std“, „128 Std“.
    private static func short(_ minutes: Int) -> String {
        guard minutes >= 120 else { return L("\(minutes) Min") }
        let hours = Double(minutes) / 60
        return hours.formatted(.number.precision(.fractionLength(hours < 100 ? 0...1 : 0...0))) + L(" Std")
    }
    private func tile(_ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
            Text(name).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: Hauptkarte

    private func bucket(_ stats: StudyStats) -> StudyStats.Bucket? {
        picked.flatMap { day in stats.buckets.min { abs($0.date.timeIntervalSince(day)) < abs($1.date.timeIntervalSince(day)) } }
    }
    private func headline(_ stats: StudyStats) -> (value: String, label: String) {
        guard let bucket = bucket(stats) else { return (stats.answers.formatted(), days == 365 ? L("Antworten in einem Jahr") : L("Antworten in \(days) Tagen")) }
        return (bucket.total.formatted(), days > 90 ? L("Woche bis \(bucket.date.formatted(.dateTime.day().month(.wide)))") : bucket.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
    }

    private func hero(_ stats: StudyStats) -> some View {
        let head = headline(stats)
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 1) {
                Text(head.value).font(.title.weight(.semibold)).contentTransition(.numericText())
                Text(head.label).font(.subheadline).foregroundStyle(.secondary)
            }
            chart(stats)
            HStack(spacing: 14) { legend(L("Neu gelernt"), Theme.new); legend(L("Wiederholt"), Theme.due); legend(L("Nach Fehler"), Theme.learn) }
        }
    }
    private func legend(_ name: String, _ color: Color) -> some View {
        HStack(spacing: 5) { Circle().fill(color).frame(width: 7, height: 7); Text(name) }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
    }
    private func chart(_ stats: StudyStats) -> some View {
        let unit: Calendar.Component = days > 90 ? .weekOfYear : .day, focus = bucket(stats)?.date
        return Chart(stats.buckets) { bucket in
            ForEach([(L("Wiederholt"), bucket.review, Theme.due), (L("Neu gelernt"), bucket.new, Theme.new), (L("Nach Fehler"), bucket.again, Theme.learn)], id: \.0) { name, value, color in
                BarMark(x: .value("Tag", bucket.date, unit: unit), y: .value("Antworten", value)).foregroundStyle(color.opacity(focus == nil || focus == bucket.date ? 1 : 0.35)).accessibilityLabel(name)
            }
        }
        .chartXSelection(value: $picked)
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { AxisValueLabel(format: days == 365 ? .dateTime.month(.abbreviated) : .dateTime.day().month(.abbreviated)) } }
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisGridLine().foregroundStyle(.primary.opacity(0.08)); AxisValueLabel() } }
        .frame(height: 170)
    }

    private func forecast(_ graphs: Anki_Stats_GraphsResponse) -> some View {
        let today = Calendar.current.startOfDay(for: .now)
        let bars = (0..<14).map { (date: Calendar.current.date(byAdding: .day, value: $0, to: today)!, count: Int(graphs.futureDue.futureDue[Int32($0)] ?? 0)) }
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("Kommende 2 Wochen").font(.headline)
                Spacer()
                Text(bars.reduce(0) { $0 + $1.count }.asCards).font(.subheadline).foregroundStyle(.secondary)
            }
            Chart(bars, id: \.date) { bar in
                BarMark(x: .value("Tag", bar.date, unit: .day), y: .value("Karten", max(Double(bar.count), 0)), width: .ratio(0.55)).foregroundStyle(Theme.due.opacity(0.85)).cornerRadius(4)
                    .annotation(position: .top, spacing: 3) { if bar.count > 0 { Text(bar.count, format: .number).font(.caption2.monospacedDigit()).foregroundStyle(.secondary) } }
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 3)) { AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
            .chartYAxis(.hidden)
            .frame(height: 120)
        }
    }
}
