import AnkiCore
import SwiftUI

/// Lernaktivität als Kalender: eine Spalte je Woche, fünf Stufen.
struct Activity: View {
    let graphs: Anki_Stats_GraphsResponse
    @State private var width: CGFloat = 0
    @State private var frame = CGRect.zero
    @State private var hovered: Int?
    @State private var id = UUID()

    private static let labels: CGFloat = 22
    private var pitch: CGFloat { min(18, max(13, width / 53)) }
    private var weeks: Int { max(1, min(53, Int((width + 3) / pitch))) }
    /// Montag ist 0.
    private var weekday: Int { (Calendar.current.component(.weekday, from: .now) + 5) % 7 }

    private func count(_ day: Int) -> Int {
        guard let r = graphs.reviews.count[Int32(day)] else { return 0 }
        return Int(r.learn + r.relearn + r.young + r.mature + r.filtered)
    }
    private func offset(week: Int, row: Int) -> Int { (week - weeks + 1) * 7 + row - weekday }
    private func date(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: .now)! }
    private var streak: Int {
        var day = count(0) > 0 ? 0 : -1, n = 0
        while count(day) > 0 { n += 1; day -= 1 }
        return n
    }

    var body: some View {
        let first = offset(week: 0, row: 0), shown = first...0
        let total = shown.reduce(0) { $0 + count($1) }, peak = max(20, shown.map(count).max() ?? 0)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Aktivität").font(.system(size: 14, weight: .medium))
                Spacer()
                if streak > 0 {
                    HStack(spacing: 5) { Icon(.streak, size: 16, filled: true).foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.78, blue: 0.25), Color(red: 0.95, green: 0.5, blue: 0.14)], startPoint: .top, endPoint: .bottom)); Text(streak == 1 ? "1 Tag in Folge" : "\(streak) Tage in Folge") }
                        .font(.system(size: 12.5)).foregroundStyle(.secondary)
                }
            }
            Canvas { context, _ in
                let cell = pitch - 3
                var lastLabel = -4
                for week in 0..<weeks {
                    // Monatsname über der Woche, in der der Monat beginnt.
                    let days = (0..<7).map { offset(week: week, row: $0) }
                    if let start = days.first(where: { $0 <= 0 && Calendar.current.component(.day, from: date($0)) == 1 }), week - lastLabel >= 3, week < weeks - 1 {
                        lastLabel = week
                        context.draw(Text(date(start), format: .dateTime.month(.abbreviated)).font(.system(size: 11)).foregroundStyle(.secondary), at: CGPoint(x: CGFloat(week) * pitch, y: 6), anchor: .leading)
                    }
                    for row in 0..<7 {
                        let day = days[row]
                        guard day <= 0 else { continue }
                        let rect = CGRect(x: CGFloat(week) * pitch, y: Self.labels + CGFloat(row) * pitch, width: cell, height: cell)
                        context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(Self.color(level(count(day), peak: peak))))
                    }
                }
            }
            .frame(height: Self.labels + pitch * 7 - 3)
            // Liegt über der Zeichenfläche, die den Rahmen am Rand sonst abschneidet.
            .overlay(alignment: .topLeading) {
                if let hovered {
                    let index = hovered - first
                    RoundedRectangle(cornerRadius: 4.5).strokeBorder(.primary.opacity(0.55)).frame(width: pitch, height: pitch)
                        .offset(x: CGFloat(index / 7) * pitch - 1.5, y: Self.labels + CGFloat(index % 7) * pitch - 1.5).allowsHitTesting(false)
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0; width = $0.width }
            .onContinuousHover { phase in
                guard case .active(let point) = phase else { hovered = nil; Tips.shared.hide(id); return }
                let week = Int(point.x / pitch), row = Int((point.y - Self.labels) / pitch)
                guard point.y >= Self.labels, (0..<weeks).contains(week), (0..<7).contains(row), offset(week: week, row: row) <= 0 else { hovered = nil; Tips.shared.hide(id); return }
                let day = offset(week: week, row: row)
                guard day != hovered else { return }
                hovered = day
                let n = count(day)
                Tips.shared.show(.init(id: id, text: n == 1 ? "1 Antwort" : "\(n.formatted()) Antworten", keys: date(day).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)),
                                       frame: CGRect(x: frame.minX + CGFloat(week) * pitch, y: frame.minY + Self.labels + CGFloat(row) * pitch, width: pitch - 3, height: pitch - 3)), now: true)
            }
            .onDisappear { Tips.shared.hide(id) }
            .accessibilityElement().accessibilityLabel("Aktivität, \(total) Antworten")

            HStack(spacing: 4) {
                Text("\(total.formatted()) \(total == 1 ? "Antwort" : "Antworten") \(weeks >= 52 ? "im letzten Jahr" : "in \(weeks) Wochen")")
                Spacer()
                Text("Weniger").padding(.trailing, 3)
                ForEach(0..<5) { RoundedRectangle(cornerRadius: 2.5).fill(Self.color($0)).frame(width: 11, height: 11) }
                Text("Mehr").padding(.leading, 3)
            }
            .font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    private func level(_ n: Int, peak: Int) -> Int { n == 0 ? 0 : min(4, max(1, Int((Double(n) / Double(peak) * 4).rounded(.up)))) }
    private static func color(_ level: Int) -> Color { level == 0 ? .primary.opacity(0.07) : Theme.accent.opacity([0.3, 0.5, 0.75, 1][level - 1]) }
}
