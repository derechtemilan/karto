import AnkiCore
import SwiftUI

/// Neu, Lernen und Fällig eines Stapels. Nullen fehlen, so bleibt die Liste ruhig.
struct CountLine: View {
    let deck: Deck
    var body: some View {
        HStack(spacing: 10) {
            ForEach([(deck.new, Theme.new), (deck.learn, Theme.learn), (deck.due, Theme.due)].filter { $0.0 > 0 }, id: \.1) { count, color in
                Text(count, format: .number).foregroundStyle(color)
            }
        }
        .font(.callout.monospacedDigit().weight(.medium))
        .accessibilityElement().accessibilityLabel("\(deck.new) neu, \(deck.learn) lernen, \(deck.due) fällig")
    }
}

/// Anteile als schmaler Balken.
struct PartBar: View {
    @Environment(\.displayScale) private var scale
    let parts: [(value: Int, color: Color)]
    /// Leerer Rest, zum Beispiel schon Beantwortetes.
    var rest = 0
    private static let gap: CGFloat = 3

    var body: some View {
        // Jeder Teil behält seinen Platz in der Reihenfolge, auch wenn ein anderer leer wird.
        let shown = (parts + [(rest, .primary.opacity(0.16))]).enumerated().filter { $0.element.value > 0 }
        GeometryReader { box in
            let widths = widths(shown.map(\.element.value), in: box.size)
            HStack(spacing: Self.gap) {
                ForEach(Array(zip(shown, widths)), id: \.0.offset) { part, width in
                    Capsule().fill(part.element.color).frame(width: width)
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// Auf ganze Pixel gerundet, sonst verschwimmen die Kanten. Kleine Teile bleiben mindestens ein Punkt, so breit wie hoch.
    private func widths(_ values: [Int], in size: CGSize) -> [CGFloat] {
        let room = size.width - CGFloat(max(0, values.count - 1)) * Self.gap, total = CGFloat(max(1, values.reduce(0, +)))
        var widths = values.map { max(size.height, (room * CGFloat($0) / total * scale).rounded() / scale) }
        // Was Mindestbreite und Runden zu viel oder zu wenig ergeben, gleicht der breiteste Teil aus.
        if let widest = widths.indices.max(by: { widths[$0] < widths[$1] }) { widths[widest] = max(size.height, widths[widest] + room - widths.reduce(0, +)) }
        return widths
    }
}

/// Die drei Zahlen mit Namen und Farbe.
struct Figures: View {
    let new: Int, learn: Int, due: Int
    var body: some View {
        HStack(spacing: 0) {
            figure(new, L("Neu"), Theme.new); figure(learn, Word.learning, Theme.learn); figure(due, L("Fällig"), Theme.due)
        }
    }
    private func figure(_ n: Int, _ name: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(n, format: .number).font(.title2.weight(.medium).monospacedDigit()).foregroundStyle(n == 0 ? .secondary : .primary)
            HStack(spacing: 6) { Circle().fill(color.opacity(n == 0 ? 0.4 : 1)).frame(width: 7, height: 7); Text(name).font(.subheadline).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Hauptknopf aus Glas, so breit wie sein Platz.
struct MainButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title).font(.headline).lineLimit(1).foregroundStyle(scheme == .dark ? .black : .white).frame(maxWidth: .infinity).frame(height: 36)
        }
        .buttonStyle(.glassProminent).tint(scheme == .dark ? .white : .black).opacity(enabled ? 1 : 0.4)
    }
}

/// Zahl mit Feld und Stepper.
struct NumberRow: View {
    let title: String
    @Binding var value: Int
    var range = 0...9999
    var step = 5
    var body: some View {
        HStack(spacing: 12) {
            Text(title)
            Spacer(minLength: 8)
            TextField(title, value: Binding { value } set: { value = min(max($0, range.lowerBound), range.upperBound) }, format: .number.grouping(.never))
                .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 56).monospacedDigit()
            Stepper(title, value: $value, in: range, step: step).labelsHidden()
        }
    }
}

/// Lernaktivität als Kalender, so viele Wochen wie nebeneinander passen.
struct ActivityGrid: View {
    let graphs: Anki_Stats_GraphsResponse
    @State private var width: CGFloat = 320
    @State private var picked: Int?

    private static let gap: CGFloat = 3, labels: CGFloat = 20
    /// So viele ganze Wochen, wie bei etwa 14 Punkt großen Kästchen hineinpassen.
    private var weeks: Int { min(53, max(1, Int((width + Self.gap) / 17))) }
    /// Die Kästchen wachsen ein wenig, damit die letzte Woche genau an der Kante endet.
    private var pitch: CGFloat { (width + Self.gap) / CGFloat(weeks) }
    /// Montag ist 0.
    private var weekday: Int { (Calendar.current.component(.weekday, from: .now) + 5) % 7 }
    private func offset(week: Int, row: Int) -> Int { (week - weeks + 1) * 7 + row - weekday }
    private func date(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: .now)! }

    var body: some View {
        let first = offset(week: 0, row: 0), counts = (first...0).map { graphs.answers(on: $0) }
        let total = counts.reduce(0, +), peak = max(20, counts.max() ?? 0), streak = graphs.streak
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 5) {
                Text("Aktivität").font(.headline)
                Spacer()
                if streak > 0 {
                    Icon(.streak, size: 17, filled: true).foregroundStyle(.orange)
                    Text(streak == 1 ? "1 Tag in Folge" : "\(streak) Tage in Folge").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Canvas { context, _ in
                var last = -4
                for week in 0..<weeks {
                    let days = (0..<7).map { offset(week: week, row: $0) }
                    if let start = days.first(where: { $0 <= 0 && Calendar.current.component(.day, from: date($0)) == 1 }), week - last >= 3, week < weeks - 1 {
                        last = week
                        context.draw(Text(date(start), format: .dateTime.month(.abbreviated)).font(.caption2).foregroundStyle(.secondary), at: .init(x: CGFloat(week) * pitch, y: 6), anchor: .leading)
                    }
                    for (row, day) in days.enumerated() where day <= 0 {
                        let box = CGRect(x: CGFloat(week) * pitch, y: Self.labels + CGFloat(row) * pitch, width: pitch - Self.gap, height: pitch - Self.gap)
                        context.fill(Path(roundedRect: box, cornerRadius: 3.5), with: .color(Self.color(graphs.answers(on: day), peak: peak)))
                        // Liegt ganz im Kästchen, sonst schneidet die Liste ihn am Rand ab.
                        if picked == day { context.stroke(Path(roundedRect: box.insetBy(dx: 0.75, dy: 0.75), cornerRadius: 2.75), with: .color(.primary), lineWidth: 1.5) }
                    }
                }
            }
            .frame(height: Self.labels + pitch * 7 - Self.gap)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onTapGesture { point in
                let week = Int(point.x / pitch), row = Int((point.y - Self.labels) / pitch), day = offset(week: week, row: row)
                picked = point.y >= Self.labels && week < weeks && (0..<7).contains(row) && day <= 0 && day != picked ? day : nil
            }
            .accessibilityElement().accessibilityLabel("Aktivität, \(total) Antworten in \(weeks) Wochen")
            Text(picked.map { "\(graphs.answers(on: $0).asAnswers) am \(date($0).formatted(.dateTime.weekday(.wide).day().month(.wide)))" } ?? "\(total.asAnswers) in \(weeks) Wochen")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private static func color(_ n: Int, peak: Int) -> Color {
        n == 0 ? .primary.opacity(0.07) : Theme.due.opacity([0.3, 0.5, 0.75, 1][min(3, max(0, Int((Double(n) / Double(peak) * 4).rounded(.up)) - 1))])
    }
}

extension Int { var asAnswers: String { self == 1 ? L("1 Antwort") : L("\(formatted()) Antworten") } }

extension Library {
    func graphs(_ search: String = "", days: UInt32 = 365) async -> Anki_Stats_GraphsResponse? {
        var request = Anki_Stats_GraphsRequest(); request.days = days; request.search = search
        return try? await client.runAsync { [request] in try $0.graphs(request) }
    }
    /// Solange gelernt wird, müssen die Seiten dahinter nicht nachrechnen.
    var quietRevision: Int { session == nil ? revision : -1 }
}
