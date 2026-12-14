import AnkiCore
import SwiftUI

typealias DeckID = Anki_Decks_DeckId

struct TodayView: View {
    @Environment(Library.self) private var library
    @State private var graphs: Anki_Stats_GraphsResponse?

    private var hasCards: Bool { library.flatDecks.contains { $0.total > 0 } }

    var body: some View {
        Group {
            if hasCards { content } else { start }
        }
        .navigationTitle("Heute")
        .toolbar { StandardToolbar() }
        .task(id: library.revision) {
            var request = Anki_Stats_GraphsRequest(); request.days = 365
            graphs = try? await library.client.runAsync { [request] in try $0.graphs(request) }
        }
    }

    private var start: some View {
        EmptyState(glyph: .cards, title: "Noch keine Karten") {
            Button("Importieren") { library.pickImport() }.buttonStyle(QuietButtonStyle())
            Button("Beispiel laden") { Samples.install(in: library) }.buttonStyle(QuietButtonStyle())
            Button("Neue Karte") { library.sheet = .addNote(deck: nil) }.buttonStyle(PrimaryButtonStyle())
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(library.totalReady, format: .number)
                            .font(.system(size: 76, weight: .semibold, design: .rounded)).monospacedDigit()
                            .contentTransition(.numericText())
                        Text(library.totalReady == 1 ? "Karte bereit" : "Karten bereit").font(.title3).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let next = library.decks.filter({ $0.ready > 0 }).max(by: { $0.ready < $1.ready }) {
                        Button("\(next.name) lernen") { library.study(next.id) }
                            .buttonStyle(PrimaryButtonStyle(large: true)).keyboardShortcut(.defaultAction)
                    }
                }
                Panel {
                    VStack(spacing: 0) {
                        HStack {
                            Text("Stapel"); Spacer()
                            Text("Neu").frame(width: 52, alignment: .trailing)
                            Text("Lernen").frame(width: 52, alignment: .trailing)
                            Text("Fällig").frame(width: 52, alignment: .trailing)
                        }
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        .padding(.horizontal, 18).frame(height: 36)
                        ForEach(library.decks) { deck in
                            Divider().padding(.leading, 18)
                            TodayRow(deck: deck)
                        }
                    }
                }
                if let graphs { Activity(graphs: graphs) }
            }
            .frame(maxWidth: 860).padding(Theme.gutter).frame(maxWidth: .infinity)
        }
    }
}

private struct TodayRow: View {
    @Environment(Library.self) private var library
    let deck: Deck
    @State private var hover = false
    var body: some View {
        Button { library.route = .deck(deck.id) } label: {
            HStack {
                Text(deck.name).font(.body.weight(.medium)).lineLimit(1)
                Spacer()
                Counts(new: deck.new, learn: deck.learn, due: deck.due)
            }
            .padding(.horizontal, 18).frame(height: 46)
            .background(.primary.opacity(hover ? 0.04 : 0)).contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .contextMenu { Button("Lernen") { library.study(deck.id) }; Button("Optionen") { library.sheet = .deckOptions(deck.id) } }
    }
}

/// Lernaktivität der letzten 26 Wochen.
struct Activity: View {
    let graphs: Anki_Stats_GraphsResponse
    private func total(_ day: Int) -> Int {
        guard let r = graphs.reviews.count[Int32(day)] else { return 0 }
        return Int(r.learn + r.relearn + r.young + r.mature + r.filtered)
    }
    private var streak: Int {
        var day = total(0) > 0 ? 0 : -1, count = 0
        while total(day) > 0 { count += 1; day -= 1 }
        return count
    }
    var body: some View {
        let today = (Calendar.current.component(.weekday, from: .now) + 5) % 7
        let peak = max(1, (-181...0).map(total).max() ?? 1)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 20) {
                Text("Aktivität").font(.headline)
                Spacer()
                Label { Text(streak == 1 ? "1 Tag" : "\(streak) Tage") } icon: { Icon(.fire, size: 16, filled: streak > 0) }
                    .foregroundStyle(streak > 0 ? AnyShapeStyle(Theme.learn) : AnyShapeStyle(.secondary)).accessibilityLabel("Serie: \(streak) Tage")
                Label { Text("\(graphs.today.answerCount) heute") } icon: { Icon(.cards, size: 16) }.foregroundStyle(.secondary)
            }
            .font(.callout.weight(.medium))
            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                ForEach(0..<7) { weekday in
                    GridRow {
                        ForEach(0..<26) { week in
                            let day = (week - 25) * 7 + weekday - today
                            let n = day > 0 ? 0 : total(day)
                            RoundedRectangle(cornerRadius: 3.5)
                                .fill(day > 0 ? .clear : n == 0 ? Theme.line.opacity(0.7) : Theme.accent.opacity(0.3 + 0.7 * sqrt(Double(n) / Double(peak))))
                                .frame(height: 20)
                                .help(day > 0 ? "" : "\(Calendar.current.date(byAdding: .day, value: day, to: .now)!.formatted(date: .abbreviated, time: .omitted)): \(n)")
                        }
                    }
                }
            }
            .accessibilityElement().accessibilityLabel("Aktivität der letzten 26 Wochen")
        }
    }
}

struct StandardToolbar: ToolbarContent {
    @Environment(Library.self) private var library
    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button { library.showPalette = true } label: { Label("Befehle", systemImage: "command") }.help("Befehle (⌘K)")
            Button { library.sheet = .addNote(deck: library.currentDeckID) } label: { Label("Neue Karte", systemImage: "plus") }.help("Neue Karte (⌘N)")
            Button { library.showAgent.toggle() } label: { Label { Text("Agent") } icon: { Icon(.agent, filled: library.showAgent) } }.help("Agent (⌘J)")
        }
    }
}

enum Samples {
    @MainActor static func install(in library: Library) {
        let sets: [(String, [(String, String)])] = [
            ("Hauptstädte", [("Portugal", "Lissabon"), ("Norwegen", "Oslo"), ("Kanada", "Ottawa"), ("Australien", "Canberra"), ("Türkei", "Ankara"),
                             ("Marokko", "Rabat"), ("Neuseeland", "Wellington"), ("Brasilien", "Brasília")]),
            ("Mathematik", [("Ableitung von \\(\\ln x\\)", "\\(\\dfrac{1}{x}\\)"), ("\\(\\displaystyle\\int x^n\\,dx\\)", "\\(\\dfrac{x^{n+1}}{n+1}+C\\)"),
                            ("Eulersche Identität", "\\(e^{i\\pi}+1=0\\)"), ("Satz des Pythagoras", "\\(a^2+b^2=c^2\\)")]),
        ]
        library.perform("Beispiel geladen") { client in
            let basic = try client.getNotetypeNames().entries.min { $0.id < $1.id }
            let typeID = try client.getNotetypeNames().entries.first { ["Einfach", "Basic"].contains($0.name) }?.id ?? basic?.id ?? 0
            var type = Anki_Notetypes_NotetypeId(); type.ntid = typeID
            for (name, cards) in sets {
                var deck = try client.newDeck(); deck.name = name
                let id = try client.addDeck(deck).id
                var batch = Anki_Notes_AddNotesRequest()
                batch.requests = try cards.map { front, back in
                    var request = Anki_Notes_AddNoteRequest()
                    request.note = try client.newNote(type)
                    request.note.fields = [front, back]; request.deckID = id
                    return request
                }
                _ = try client.addNotes(batch)
            }
        }
    }
}
