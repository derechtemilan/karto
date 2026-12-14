import AnkiCore
import Charts
import SwiftUI

struct StatsView: View {
    @Environment(Library.self) private var library
    @State private var graphs: Anki_Stats_GraphsResponse?
    @State private var deck: Int64 = 0
    @State private var days = 30

    var body: some View {
        ScrollView {
            if let graphs {
                VStack(alignment: .leading, spacing: 32) {
                    figures(graphs)
                    reviews(graphs)
                    HStack(alignment: .top, spacing: 32) { forecast(graphs); states(graphs) }
                    HStack(alignment: .top, spacing: 32) { hours(graphs); intervals(graphs) }
                }
                .frame(maxWidth: 960).padding(Theme.gutter).frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Statistik")
        .toolbar {
            ToolbarItemGroup {
                Picker("Stapel", selection: $deck) {
                    Text("Alle Stapel").tag(Int64(0))
                    ForEach(library.flatDecks) { Text($0.path.replacingOccurrences(of: "::", with: " / ")).tag($0.id) }
                }
                Picker("Zeitraum", selection: $days) { Text("30 Tage").tag(30); Text("90 Tage").tag(90); Text("1 Jahr").tag(365) }.pickerStyle(.segmented)
            }
            StandardToolbar()
        }
        .task(id: [Int64(library.revision), deck]) {
            var request = Anki_Stats_GraphsRequest()
            request.days = 365
            request.search = library.deck(deck).map { "deck:" + quoted($0.path) } ?? ""
            do { graphs = try await library.client.runAsync { [request] in try $0.graphs(request) } }
            catch { library.errorMessage = error.localizedDescription }
        }
    }

    private func figures(_ g: Anki_Stats_GraphsResponse) -> some View {
        let range = (1 - days)...0
        let answers = range.reduce(0) { $0 + sum(g.reviews.count[Int32($1)]) }
        let minutes = range.reduce(0) { $0 + sum(g.reviews.time[Int32($1)]) } / 60_000
        let r = days > 90 ? g.trueRetention.year : g.trueRetention.month
        let passed = Int(r.youngPassed + r.maturePassed), all = passed + Int(r.youngFailed + r.matureFailed)
        return HStack(spacing: 48) {
            figure(answers.formatted(), "Antworten")
            figure(minutes >= 120 ? "\(minutes / 60) h" : "\(minutes) min", "Lernzeit")
            figure(all == 0 ? "–" : (Double(passed) / Double(all)).formatted(.percent.precision(.fractionLength(0))), "Behalten")
            figure((Double(answers) / Double(days)).formatted(.number.precision(.fractionLength(0...1))), "Pro Tag")
        }
    }
    private func figure(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(label).foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
    }
    private func sum(_ r: Anki_Stats_GraphsResponse.ReviewCountsAndTimes.Reviews?) -> Int {
        guard let r else { return 0 }
        return Int(r.learn) + Int(r.relearn) + Int(r.young) + Int(r.mature) + Int(r.filtered)
    }

    private struct Bar: Identifiable { let id = UUID(); let x: Int; let y: Int; let kind: String }

    private func reviews(_ g: Anki_Stats_GraphsResponse) -> some View {
        let step = days > 90 ? 7 : 1
        var bars: [Bar] = []
        for bucket in 0..<(days / step) {
            var learn = 0, review = 0
            for offset in 0..<step { if let r = g.reviews.count[Int32(-(bucket * step + offset))] { learn += Int(r.learn + r.relearn); review += Int(r.young + r.mature + r.filtered) } }
            bars += [Bar(x: -bucket * step, y: review, kind: "Wiederholt"), Bar(x: -bucket * step, y: learn, kind: "Gelernt")]
        }
        return block("Antworten") {
            Chart(bars) { BarMark(x: .value("Tag", date($0.x), unit: step == 1 ? .day : .weekOfYear), y: .value("Karten", $0.y)).foregroundStyle(by: .value("Art", $0.kind)) }
                .chartForegroundStyleScale(["Wiederholt": Theme.accent, "Gelernt": Theme.learn])
                .frame(height: 200)
        }
    }
    private func forecast(_ g: Anki_Stats_GraphsResponse) -> some View {
        let bars = (0..<30).map { Bar(x: $0, y: Int(g.futureDue.futureDue[Int32($0)] ?? 0), kind: "") }
        return block("Vorschau 30 Tage") {
            Chart(bars) { BarMark(x: .value("Tag", date($0.x), unit: .day), y: .value("Fällig", $0.y)).foregroundStyle(Theme.accent) }.frame(height: 170)
        }
    }
    private func states(_ g: Anki_Stats_GraphsResponse) -> some View {
        let c = g.cardCounts.excludingInactive
        let parts: [(String, Int, Color)] = [("Neu", Int(c.newCards), Theme.new), ("Lernen", Int(c.learn + c.relearn), Theme.learn), ("Jung", Int(c.young), Theme.accent.opacity(0.5)),
                                             ("Reif", Int(c.mature), Theme.accent), ("Pausiert", Int(c.suspended + c.buried), .gray.opacity(0.5))]
        let total = max(1, parts.reduce(0) { $0 + $1.1 })
        return block("Karten") {
            VStack(spacing: 16) {
                GeometryReader { box in
                    HStack(spacing: 2) { ForEach(parts.filter { $0.1 > 0 }, id: \.0) { p in Rectangle().fill(p.2).frame(width: max(3, (box.size.width - 8) * Double(p.1) / Double(total))) } }
                }.frame(height: 14).clipShape(.capsule)
                ForEach(parts, id: \.0) { p in
                    HStack { Circle().fill(p.2).frame(width: 8, height: 8); Text(p.0); Spacer(); Text(p.1, format: .number).monospacedDigit().foregroundStyle(.secondary) }
                }
            }.frame(height: 170, alignment: .top)
        }
    }
    private func hours(_ g: Anki_Stats_GraphsResponse) -> some View {
        let source = days == 30 ? g.hours.oneMonth : days == 90 ? g.hours.threeMonths : g.hours.oneYear
        let bars = source.enumerated().map { Bar(x: $0, y: Int($1.total), kind: "") }
        return block("Tageszeit") {
            Chart(bars) { BarMark(x: .value("Stunde", $0.x), y: .value("Antworten", $0.y), width: .ratio(0.7)).foregroundStyle(Theme.accent) }
                .chartXScale(domain: -0.5...23.5).chartXAxis { AxisMarks(values: [0, 6, 12, 18]) { AxisValueLabel(); AxisGridLine() } }.frame(height: 170)
        }
    }
    private func intervals(_ g: Anki_Stats_GraphsResponse) -> some View {
        let limits = [(1, "1 T"), (7, "1 W"), (30, "1 M"), (90, "3 M"), (180, "6 M"), (365, "1 J"), (Int.max, "> 1 J")]
        var lower = 0
        let groups = limits.map { limit, name -> (String, Int) in
            defer { lower = limit }
            return (name, g.intervals.intervals.reduce(0) { Int($1.key) > lower && Int($1.key) <= limit ? $0 + Int($1.value) : $0 })
        }
        return block("Intervalle") {
            Chart(groups, id: \.0) { BarMark(x: .value("Bis", $0.0), y: .value("Karten", $0.1), width: .ratio(0.7)).foregroundStyle(Theme.accent) }.frame(height: 170)
        }
    }
    private func block(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) { Text(title).font(.headline); content() }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func date(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: Calendar.current.startOfDay(for: .now))! }
}
