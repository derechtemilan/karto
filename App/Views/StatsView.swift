import AnkiCore
import Charts
import SwiftUI

/// Analyse: eine Hauptkarte mit der Aussage, der Rest kleiner darunter.
struct StatsView: View {
    @Environment(Library.self) private var library
    @State private var graphs: Anki_Stats_GraphsResponse?
    @State private var parts: [Part] = []
    @State private var deck: Int64 = 0
    @State private var days = 30
    @State private var grouping = Grouping.kind
    @State private var loading = false

    private enum Grouping: String { case kind = "Nach Art", deck = "Nach Stapel" }
    struct Part { let name: String; let color: Color; let graphs: Anki_Stats_GraphsResponse }

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: L("Analyse")) {
                DeckMenuButton(deck: $deck, all: L("Alle Stapel")).tip(L("Stapel filtern"))
                Switcher(options: [(30, L("30 Tage")), (90, L("90 Tage")), (365, L("Jahr"))], selection: $days).padding(.horizontal, 6)
            }
            ScrollView {
                if let graphs {
                    let stats = StudyStats(graphs, days: days)
                    VStack(alignment: .leading, spacing: 20) {
                        main(stats)
                        figures(stats)
                        Panel(radius: 16) { Activity(graphs: graphs).padding(20) }
                        Grid(horizontalSpacing: 20, verticalSpacing: 20) {
                            GridRow { forecast(graphs); stock(graphs) }
                            GridRow { hours(graphs); intervals(graphs) }
                        }
                    }
                    .opacity(loading ? 0.55 : 1)
                    .frame(maxWidth: 900).padding(.horizontal, Theme.gutter).padding(.vertical, 28).frame(maxWidth: .infinity)
                }
            }
        }
        .task(id: [Int64(library.revision), deck]) { await load() }
    }

    private func load() async {
        loading = true; defer { loading = false }
        func fetch(_ search: String) async throws -> Anki_Stats_GraphsResponse {
            var request = Anki_Stats_GraphsRequest(); request.days = 365; request.search = search
            return try await library.client.runAsync { [request] in try $0.graphs(request) }
        }
        do {
            let chosen = library.deck(deck)
            graphs = try await fetch(chosen.map { "deck:" + quoted($0.path) } ?? "")
            // Farbe hängt am Platz des Stapels in der Liste, nicht an seiner Größe. Ab dem siebten zusammengefasst.
            let children = (chosen?.children ?? (chosen == nil ? library.decks : [])).filter { $0.total > 0 && !$0.filtered }
            var result: [Part] = []
            for (i, child) in children.prefix(children.count > 6 ? 5 : 6).enumerated() {
                result.append(Part(name: child.name, color: Theme.series[i], graphs: try await fetch("deck:" + quoted(child.path))))
            }
            if children.count > 6 {
                result.append(Part(name: L("Andere"), color: .gray, graphs: try await fetch("(" + children.dropFirst(5).map { "deck:" + quoted($0.path) }.joined(separator: " or ") + ")")))
            }
            parts = result
        } catch is CancellationError {} catch { library.errorMessage = error.localizedDescription }
    }

    // MARK: Hauptkarte

    private func series(_ stats: StudyStats) -> [AnswerSeries] {
        if grouping == .deck, parts.count > 1 {
            return parts.map { part in AnswerSeries(name: part.name, color: part.color, values: StudyStats(part.graphs, days: days).buckets.map(\.total)) }
        }
        return [.init(name: L("Neu gelernt"), color: Theme.new, values: stats.buckets.map(\.new)),
                .init(name: L("Wiederholt"), color: Theme.due, values: stats.buckets.map(\.review)),
                .init(name: L("Nach Fehler"), color: Theme.learn, values: stats.buckets.map(\.again))]
    }

    private func main(_ stats: StudyStats) -> some View {
        let series = series(stats)
        return Panel(radius: 16) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(stats.answers, format: .number).font(.system(size: 32, weight: .medium))
                        Text(subtitle(stats)).font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if parts.count > 1 { Switcher(options: [(Grouping.kind, L("Nach Art")), (.deck, L("Nach Stapel"))], selection: $grouping) }
                }
                ShareBar(parts: series.map { ($0.name, $0.total, $0.color) })
                AnswerChart(dates: stats.buckets.map(\.date), series: series, weekly: days > 90).frame(height: 190)
            }
            .padding(20)
        }
    }
    private func subtitle(_ stats: StudyStats) -> String {
        let span = days == 365 ? L("Antworten in einem Jahr") : L("Antworten in \(days) Tagen")
        guard let before = stats.before, before >= 20 else { return span }
        let change = Double(stats.answers - before) / Double(before)
        if abs(change) < 0.01 { return span + L(", so viele wie davor") }
        return span + L(", \(abs(change).formatted(.percent.precision(.fractionLength(0)))) \(change > 0 ? L("mehr") : L("weniger")) als davor")
    }

    private func figures(_ stats: StudyStats) -> some View {
        Panel(radius: 16) {
            HStack(spacing: 0) {
                figure(stats.retention.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "–", L("Behalten"))
                Hairline(vertical: true)
                figure(stats.minutes.asDuration, L("Lernzeit"))
                Hairline(vertical: true)
                figure((Double(stats.answers) / Double(days)).formatted(.number.precision(.fractionLength(0...1))), L("Pro Tag"))
                Hairline(vertical: true)
                figure("\(Int(stats.secondsPerAnswer.rounded())) s", L("Pro Antwort"))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
    private func figure(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 18, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.horizontal, 20).padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: Kleine Diagramme

    private func block(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        Panel(radius: 16) {
            VStack(alignment: .leading, spacing: 14) {
                Text(title).font(.system(size: 14, weight: .medium))
                content().frame(height: 130)
            }
            .padding(20)
        }
    }
    private func forecast(_ g: Anki_Stats_GraphsResponse) -> some View {
        let today = Calendar.current.startOfDay(for: .now)
        let bars = (0..<30).map { i in
            let date = Calendar.current.date(byAdding: .day, value: i, to: today)!
            return SmallBars.Bar(label: date.formatted(.dateTime.day().month(.abbreviated)), name: i == 0 ? L("Heute") : date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)), value: Int(g.futureDue.futureDue[Int32(i)] ?? 0))
        }
        return block(L("Fällig in den nächsten 30 Tagen")) { SmallBars(bars: bars, unit: (Word.card(1), Word.card(2)), marks: [0, 7, 14, 21, 28]) }
    }
    private func stock(_ g: Anki_Stats_GraphsResponse) -> some View {
        let c = g.cardCounts.excludingInactive
        return block(L("Kartenbestand")) {
            VStack(alignment: .leading) {
                ShareBar(parts: [(L("Neu"), Int(c.newCards), Theme.new), (Word.learning, Int(c.learn + c.relearn), Theme.learn), (L("Jung"), Int(c.young), Theme.due.opacity(0.5)),
                                 (L("Reif"), Int(c.mature), Theme.due), (L("Pausiert"), Int(c.suspended + c.buried), .gray.opacity(0.6))], compact: true)
                Spacer(minLength: 0)
            }
        }
    }
    private func hours(_ g: Anki_Stats_GraphsResponse) -> some View {
        let source = days == 30 ? g.hours.oneMonth : days == 90 ? g.hours.threeMonths : g.hours.oneYear
        let bars = (0..<24).map { SmallBars.Bar(label: "\($0)", name: L("\($0) bis \($0 + 1) Uhr"), value: Int(source[safe: $0]?.total ?? 0)) }
        return block(L("Tageszeit")) { SmallBars(bars: bars, unit: (L("Antwort"), L("Antworten")), marks: [0, 6, 12, 18]) }
    }
    private func intervals(_ g: Anki_Stats_GraphsResponse) -> some View {
        let limits = [(1, "1 T", L("Bis 1 Tag")), (7, "1 W", L("Bis 1 Woche")), (30, "1 M", L("Bis 1 Monat")), (90, "3 M", L("Bis 3 Monate")), (180, "6 M", L("Bis 6 Monate")), (365, "1 J", L("Bis 1 Jahr")), (Int.max, "> 1 J", L("Über 1 Jahr"))]
        var lower = 0
        let bars = limits.map { limit, label, name -> SmallBars.Bar in
            defer { lower = limit }
            return .init(label: label, name: name, value: g.intervals.intervals.reduce(0) { Int($1.key) > lower && Int($1.key) <= limit ? $0 + Int($1.value) : $0 })
        }
        return block(L("Abstand bis zur nächsten Wiederholung")) { SmallBars(bars: bars, unit: (Word.card(1), Word.card(2)), marks: Array(0..<7)) }
    }
}

// MARK: Bausteine

struct AnswerSeries: Identifiable { let name: String; let color: Color; let values: [Int]; var id: String { name }; var total: Int { values.reduce(0, +) } }

/// Anteile eines Ganzen mit Legende, die zugleich die Werte trägt.
struct ShareBar: View {
    let parts: [(name: String, value: Int, color: Color)]
    var compact = false
    var body: some View {
        let total = parts.reduce(0) { $0 + $1.value }, visible = parts.filter { $0.value > 0 }
        VStack(alignment: .leading, spacing: 14) {
            GeometryReader { box in
                let room = box.size.width - CGFloat(max(0, visible.count - 1)) * 2
                HStack(spacing: 2) {
                    if visible.isEmpty { Theme.line }
                    ForEach(visible, id: \.name) { part in
                        part.color.frame(width: max(3, room * Double(part.value) / Double(max(1, total))))
                            .tip("\(part.name): \(part.value.formatted())", (Double(part.value) / Double(max(1, total))).formatted(.percent.precision(.fractionLength(0))))
                    }
                }
            }
            .frame(height: 8).clipShape(.capsule)
            let columns = compact ? [GridItem(.adaptive(minimum: 84), alignment: .leading)] : [GridItem(.adaptive(minimum: 110, maximum: 170), alignment: .leading)]
            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                ForEach(parts, id: \.name) { part in
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Circle().fill(part.color).frame(width: 7, height: 7)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(part.name).font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(1)
                            Text(part.value, format: .number).font(.system(size: 13.5))
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Gestapelter Verlauf. Beim Hover zeigt eine Linie den Tag mit allen Werten.
private struct AnswerChart: View {
    let dates: [Date]
    let series: [AnswerSeries]
    let weekly: Bool
    @State private var hover: Date?

    private var index: Int? {
        guard let hover else { return nil }
        return dates.indices.min { abs(dates[$0].timeIntervalSince(hover)) < abs(dates[$1].timeIntervalSince(hover)) }
    }

    var body: some View {
        // Reihenfolge von unten nach oben, jede Fläche sitzt auf der vorherigen.
        let layers = stacked()
        Chart {
            ForEach(layers, id: \.series.id) { layer in
                ForEach(dates.indices, id: \.self) { i in
                    AreaMark(x: .value("Tag", dates[i]), yStart: .value("Unten", layer.low[i]), yEnd: .value("Oben", layer.high[i]), series: .value("Art", layer.series.name))
                        .foregroundStyle(layer.series.color.opacity(0.22)).accessibilityHidden(true)
                }
                ForEach(dates.indices, id: \.self) { i in
                    LineMark(x: .value("Tag", dates[i]), y: .value("Antworten", layer.high[i]), series: .value("Art", layer.series.name))
                        .foregroundStyle(layer.series.color).lineStyle(.init(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                        .accessibilityLabel("\(layer.series.name), \(dates[i].formatted(date: .abbreviated, time: .omitted))").accessibilityValue("\(layer.series.values[i])")
                }
            }
            if let index {
                RuleMark(x: .value("Tag", dates[index])).foregroundStyle(.primary.opacity(0.3)).lineStyle(.init(lineWidth: 1))
                    .annotation(position: .top, spacing: 0, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) { readout(index) }
                    .accessibilityHidden(true)
            }
        }
        .chartXSelection(value: $hover)
        .chartLegend(.hidden)
        .chartYScale(domain: 0...max(5, layers.last?.high.max() ?? 0))
        .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in AxisGridLine().foregroundStyle(Theme.line); AxisValueLabel().foregroundStyle(Color.secondary) } }
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) { _ in AxisValueLabel(format: weekly ? .dateTime.month(.abbreviated) : .dateTime.day().month(.abbreviated)).foregroundStyle(Color.secondary) } }
    }

    private struct Layer { let series: AnswerSeries; let low: [Int]; let high: [Int] }
    private func stacked() -> [Layer] {
        var base = Array(repeating: 0, count: dates.count)
        return series.filter { $0.total > 0 }.map { item in
            let high = zip(base, item.values).map(+)
            defer { base = high }
            return Layer(series: item, low: base, high: high)
        }
    }

    private func readout(_ i: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(weekly ? L("Woche bis \(dates[i].formatted(.dateTime.day().month(.abbreviated)))") : dates[i].formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).foregroundStyle(.secondary)
            ForEach(series.filter { $0.total > 0 }.reversed()) { item in
                HStack(spacing: 6) {
                    Capsule().fill(item.color).frame(width: 9, height: 2)
                    Text(item.values[i], format: .number).fontWeight(.medium).monospacedDigit()
                    Text(item.name).foregroundStyle(.secondary)
                }
            }
        }
        .font(.system(size: 12)).fixedSize().padding(10)
        .background(Theme.surface, in: .rect(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.line))
        .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
    }
}

/// Schlichte Säulen in einer Farbe, jede mit eigenem Hinweis.
private struct SmallBars: View {
    struct Bar { let label: String, name: String; let value: Int }
    let bars: [Bar]
    let unit: (one: String, many: String)
    let marks: [Int]
    @State private var hover: Int?

    var body: some View {
        let top = max(1, bars.map(\.value).max() ?? 1)
        GeometryReader { box in
            let slot = box.size.width / CGFloat(bars.count), thick = min(22, max(3, slot - (slot > 14 ? 6 : 2))), plot = box.size.height - 20
            ZStack(alignment: .topLeading) {
                Hairline().offset(y: plot)
                ForEach(bars.indices, id: \.self) { i in
                    let height = bars[i].value == 0 ? 0 : max(3, (plot - 16) * Double(bars[i].value) / Double(top))
                    UnevenRoundedRectangle(topLeadingRadius: min(4, thick / 2), topTrailingRadius: min(4, thick / 2))
                        .fill(Theme.due.opacity(hover == nil || hover == i ? 1 : 0.45))
                        .frame(width: thick, height: height)
                        .frame(width: slot, height: plot, alignment: .bottom)
                        .contentShape(.rect).onHover { hover = $0 ? i : hover == i ? nil : hover }
                        .tip("\(bars[i].value.formatted()) \(bars[i].value == 1 ? unit.one : unit.many)", bars[i].name)
                        .offset(x: CGFloat(i) * slot)
                        .accessibilityElement().accessibilityLabel(bars[i].name).accessibilityValue("\(bars[i].value) \(unit.many)")
                }
                // Nur der höchste Wert ist beschriftet, der Rest steht im Hinweis.
                if let peak = bars.indices.max(by: { bars[$0].value < bars[$1].value }), bars[peak].value > 0 {
                    Text(bars[peak].value, format: .number).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize()
                        .position(x: min(max(10, (CGFloat(peak) + 0.5) * slot), box.size.width - 10), y: 7)
                }
                ForEach(marks.filter { $0 < bars.count }, id: \.self) { i in
                    Text(bars[i].label).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize()
                        .position(x: min(max(min(18, slot * 2), (CGFloat(i) + 0.5) * slot), box.size.width - 14), y: plot + 12)
                }
            }
        }
    }
}
