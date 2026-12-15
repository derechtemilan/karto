import SwiftUI
import WidgetKit

enum Look {
    /// Grün der vordersten Karte im Wallet.
    static let green = Color(red: 0x1F / 255, green: 0x66 / 255, blue: 0x50 / 255)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let brand = Color("Brand")
    static func display(_ size: CGFloat) -> Font { .custom("Lora-Bold", fixedSize: size) }
}

extension Int {
    var asCardsLeft: String { self == 1 ? L("Karte übrig") : L("Karten übrig") }
    var asMinutes: String { self == 1 ? L("1 Minute") : L("\(self) Minuten") }
    /// Für Schätzungen: ab zwei Stunden in Stunden, genauer ist die Zahl ohnehin nicht.
    var asEffort: String { self < 120 ? asMinutes : L("\(Int((Double(self) / 60).rounded())) Stunden") }
}

// MARK: Karten übrig, klein und länglich

struct LeftView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: WidgetSnapshot
    var body: some View {
        let today = snapshot.days[0], wide = family == .systemMedium, decks = wide ? today.decks ?? [] : []
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                if today.left == 0 { Finished(next: snapshot.days.dropFirst().first) } else {
                    Text(today.left, format: .number).font(Look.display(52)).lineLimit(1).minimumScaleFactor(0.5).frame(height: 54, alignment: .leading).widgetAccentable()
                    Text(today.left.asCardsLeft).font(.subheadline.weight(.medium)).opacity(0.8)
                    Spacer(minLength: 4)
                    if wide { Text("Etwa \(today.minutes.asEffort)").font(.footnote).opacity(0.75).lineLimit(1).minimumScaleFactor(0.8) } else { Counts(day: today, large: false) }
                }
            }
            .frame(maxWidth: decks.isEmpty ? .infinity : 104, maxHeight: .infinity, alignment: .topLeading)
            if !decks.isEmpty { DeckStack(decks: decks) }
        }
        .foregroundStyle(.white)
    }
}

/// Die wichtigsten Stapel als kleine Karten, wie im Wallet der App.
private struct DeckStack: View {
    let decks: [WidgetSnapshot.Deck]
    var body: some View {
        VStack(spacing: 6) {
            ForEach(decks.indices, id: \.self) { i in
                HStack(spacing: 8) {
                    Text(decks[i].name).font(.footnote.weight(.medium)).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Text(decks[i].left, format: .number).font(.footnote.weight(.semibold).monospacedDigit()).layoutPriority(1)
                }
                .lineLimit(1).padding(.horizontal, 11).frame(maxWidth: .infinity, maxHeight: 40)
                .background(.white.opacity(0.13), in: .rect(cornerRadius: 12, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Alles gelernt: Haken und was morgen kommt.
private struct Finished: View {
    let next: WidgetSnapshot.Day?
    var body: some View {
        Image("Icons/check_circle_line").resizable().scaledToFit().frame(width: 34, height: 34).widgetAccentable()
        Spacer(minLength: 4)
        Text("Geschafft").font(Look.display(24)).lineLimit(1).minimumScaleFactor(0.7)
        if let next { Text(next.left == 0 ? "Morgen frei" : "Morgen \(next.left.formatted()) \(Word.card(next.left))").font(.subheadline).opacity(0.8).lineLimit(1) }
    }
}

private struct Counts: View {
    let day: WidgetSnapshot.Day
    let large: Bool
    var body: some View {
        // Gleiche Lücken statt gleicher Spalten, sonst stoßen im kleinen Widget „Lernen“ und „Fällig“ fast aneinander.
        HStack(spacing: 0) {
            figure(day.new, L("Neu")); Spacer(minLength: 6); figure(day.learn, Word.learning); Spacer(minLength: 6); figure(day.due, L("Fällig"))
            if large { Spacer(minLength: 6).frame(maxWidth: 60) }
        }
    }
    private func figure(_ n: Int, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(n, format: .number).font((large ? Font.title3 : .callout).weight(.semibold).monospacedDigit())
            Text(name).font(large ? .footnote : .caption2).opacity(0.75)
        }
        .lineLimit(1).minimumScaleFactor(0.7).opacity(n == 0 ? 0.5 : 1)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Mittel

struct StatsView: View {
    let snapshot: WidgetSnapshot
    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 0) {
                Figure(value: (snapshot.answers.first ?? 0).formatted(), name: L("Heute"))
                Spacer(minLength: 2)
                Figure(value: snapshot.kept, name: L("Behalten"))
                Spacer(minLength: 2)
                Figure(value: snapshot.perDay, name: L("Pro Tag"))
            }
            .frame(width: 66, alignment: .leading)
            VStack(spacing: 10) {
                Heading(streak: snapshot.streak)
                Grid(snapshot: snapshot)
            }
        }
    }
}

extension WidgetSnapshot {
    var kept: String { retention.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "–" }
    var perDay: String { (Double(month) / 30).formatted(.number.precision(.fractionLength(0))) }
}

private struct Figure: View {
    let value: String, name: String
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.title3.weight(.semibold).monospacedDigit())
            Text(name).font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1).minimumScaleFactor(0.7).accessibilityElement(children: .combine)
    }
}

private struct Heading: View {
    let streak: Int
    var body: some View {
        HStack(spacing: 4) {
            Text("Aktivität").font(.subheadline.weight(.semibold))
            Spacer(minLength: 4)
            if streak > 0 {
                Image("Icons/lightning_fill").resizable().scaledToFit().frame(width: 14, height: 14).foregroundStyle(.orange)
                Text(streak == 1 ? "1 Tag in Folge" : "\(streak) Tage in Folge").font(.caption).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
    }
}

/// Wie das Raster in der App: eine Spalte je Woche, Montag oben, heute ganz rechts.
private struct Grid: View {
    let snapshot: WidgetSnapshot
    private static let gap: CGFloat = 2.5
    var body: some View {
        // Der Tag beginnt erst zur eingestellten Uhrzeit. Um drei Uhr nachts zählt noch gestern.
        let weekday = (Calendar.current.component(.weekday, from: snapshot.days[0].start) + 5) % 7
        Canvas { context, size in
            // So viele Wochen, dass die Kästchen in die Höhe passen und rechts bündig enden.
            let weeks = max(1, Int(((size.width + Self.gap) / ((size.height + Self.gap) / 7)).rounded(.up))), pitch = (size.width + Self.gap) / CGFloat(weeks)
            let first = (weeks - 1) * 7 + weekday, peak = max(20, snapshot.answers.prefix(first + 1).max() ?? 0)
            for ago in 0...first {
                let day = first - ago, box = CGRect(x: CGFloat(day / 7) * pitch, y: CGFloat(day % 7) * pitch, width: pitch - Self.gap, height: pitch - Self.gap)
                context.fill(Path(roundedRect: box, cornerRadius: pitch * 0.2), with: .color(Self.color(ago < snapshot.answers.count ? snapshot.answers[ago] : 0, peak: peak)))
            }
        }
        .widgetAccentable()
        .accessibilityElement().accessibilityLabel("\(snapshot.month) Antworten in 30 Tagen")
    }
    private static func color(_ n: Int, peak: Int) -> Color {
        n == 0 ? .primary.opacity(0.07) : Look.brand.opacity([0.3, 0.5, 0.75, 1][min(3, max(0, Int((Double(n) / Double(peak) * 4).rounded(.up)) - 1))])
    }
}

// MARK: Groß

struct OverviewView: View {
    @Environment(\.widgetRenderingMode) private var mode
    let snapshot: WidgetSnapshot
    var body: some View {
        let today = snapshot.days[0]
        VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                if today.left == 0 { Finished(next: snapshot.days.dropFirst().first) } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(today.left, format: .number).font(Look.display(40))
                        Text(today.left.asCardsLeft).font(.headline)
                        Spacer(minLength: 4)
                        Text(today.minutes < 120 ? L("\(today.minutes) Min") : L("\(Int((Double(today.minutes) / 60).rounded())) Std")).font(.subheadline).opacity(0.75).accessibilityLabel("Etwa \(today.minutes.asEffort)")
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    Counts(day: today, large: true)
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .topLeading).frame(height: 128).foregroundStyle(.white)
            // Auf getöntem Home-Bildschirm wird jede volle Fläche einfarbig. Dort nur ein Hauch, sonst verschwände die Schrift.
            .background(mode == .fullColor ? Look.green : .white.opacity(0.12), in: .rect(cornerRadius: 20, style: .continuous))
            Heading(streak: snapshot.streak)
            Grid(snapshot: snapshot).padding(.top, -6)
            HStack(spacing: 0) {
                Figure(value: (snapshot.answers.first ?? 0).formatted(), name: L("Heute")).frame(maxWidth: .infinity, alignment: .leading)
                Figure(value: snapshot.kept, name: L("Behalten")).frame(maxWidth: .infinity, alignment: .leading)
                Figure(value: snapshot.perDay, name: L("Pro Tag")).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
