import AnkiCore
import SwiftUI

typealias DeckID = Anki_Decks_DeckId

struct TodayView: View {
    @Environment(Library.self) private var library
    @State private var graphs: Anki_Stats_GraphsResponse?

    private var hasCards: Bool { library.flatDecks.contains { $0.total > 0 } }
    /// Wiederholungen zuerst, weil sie sonst liegen bleiben. Danach der Stapel mit den meisten neuen Karten.
    private var next: Deck? { library.decks.filter { $0.ready > 0 }.max { ($0.learn + $0.due, $0.new) < ($1.learn + $1.due, $1.new) } }

    var body: some View {
        let stats = graphs.map { StudyStats($0, days: 30) }
        let seconds = stats?.secondsPerAnswer ?? 8
        let minutes = library.decks.reduce(0) { $0 + StudyStats.minutes(new: $1.new, learn: $1.learn, due: $1.due, seconds: seconds) }
        VStack(spacing: 0) {
            PageBar(title: "Heute", detail: library.totalReady > 0 ? "\(library.totalReady.asCards), etwa \(minutes.asMinutes)" : "") { EmptyView() }
            if hasCards {
                ScrollView {
                    VStack(alignment: .leading, spacing: 36) {
                        headline(seconds)
                        decks(seconds)
                        if let graphs { Activity(graphs: graphs) }
                    }
                    .frame(maxWidth: 860).padding(.horizontal, Theme.gutter).padding(.vertical, 36).frame(maxWidth: .infinity)
                }
            } else { start }
        }
        .task(id: library.revision) {
            var request = Anki_Stats_GraphsRequest(); request.days = 365
            graphs = try? await library.client.runAsync { [request] in try $0.graphs(request) }
        }
    }

    private var start: some View {
        EmptyState(glyph: .cards, title: "Noch keine Karten") {
            Button("Importieren") { library.pickImport() }.buttonStyle(QuietButtonStyle())
            Button("Beispiel laden") { Samples.install(in: library) }.buttonStyle(QuietButtonStyle())
            Button("Mit Agent erstellen") { library.agent.draft = "Erstelle 10 Karten zu "; library.showAgent = true; library.composing += 1 }.buttonStyle(PrimaryButtonStyle())
        }
    }

    @ViewBuilder private func headline(_ seconds: Double) -> some View {
        if let next {
            HStack(alignment: .center, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(next.name).font(.system(size: 26, weight: .semibold)).lineLimit(2)
                    Text("\(next.ready.asCards), etwa \(StudyStats.minutes(new: next.new, learn: next.learn, due: next.due, seconds: seconds).asMinutes)").font(.system(size: 14)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button("Lernen") { library.study(next.id) }.buttonStyle(PrimaryButtonStyle(large: true))
                    .keyboardShortcut(library.typing || library.showPalette ? nil : .defaultAction).tip("Lernen", "⏎")
            }
        } else {
            let tomorrow = Int(graphs?.futureDue.futureDue[1] ?? 0)
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Alles geschafft").font(.system(size: 26, weight: .semibold))
                    Text(tomorrow > 0 ? "Morgen \(tomorrow == 1 ? "wartet" : "warten") \(tomorrow.asCards)" : "Morgen steht nichts an").font(.system(size: 14)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if let deck = library.decks.first(where: { $0.total > 0 }) {
                    Button("Mehr lernen") { library.sheet = .customStudy(deck.id) }.buttonStyle(QuietButtonStyle())
                }
            }
        }
    }

    private func decks(_ seconds: Double) -> some View {
        Panel {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Text("Stapel"); Spacer()
                    ForEach(["Neu", "Lernen", "Fällig"], id: \.self) { Text($0).frame(width: 56, alignment: .trailing) }
                    Text("Dauer").frame(width: 76, alignment: .trailing)
                }
                .font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 12).frame(height: 32)
                ForEach(library.decks) { deck in
                    TodayRow(deck: deck, minutes: StudyStats.minutes(new: deck.new, learn: deck.learn, due: deck.due, seconds: seconds))
                }
            }
            .padding(5)
        }
    }
}

private struct TodayRow: View {
    @Environment(Library.self) private var library
    let deck: Deck
    let minutes: Int
    @State private var hover = false
    var body: some View {
        HStack(spacing: 0) {
            Text(deck.name).font(.system(size: 13.5)).lineLimit(1)
            if hover {
                IconButton(.cards, "Karten verwalten", size: 15) { library.go(.deck(deck.id)) }.padding(.leading, 4)
            }
            Spacer(minLength: 8)
            Counts(new: deck.new, learn: deck.learn, due: deck.due, width: 56)
            Text(minutes == 0 ? "" : "\(minutes) Min").font(.system(size: 13)).foregroundStyle(.secondary).monospacedDigit().frame(width: 76, alignment: .trailing)
        }
        .padding(.horizontal, 12).frame(height: 42)
        .background(Theme.wash(hover: hover), in: .rect(cornerRadius: Theme.radius - 5)).contentShape(.rect)
        .onHover { hover = $0 }
        .onTapGesture { library.open(deck) }
        .cardMenu {
            MenuEntry.item("Lernen", keys: "L", glyph: .play) { library.study(deck.id) }
            MenuEntry.item("Karten verwalten", keys: "K", glyph: .cards) { library.go(.deck(deck.id)) }
            MenuEntry.item("Stapeloptionen", keys: "O", glyph: .settings) { library.sheet = .deckOptions(deck.id) }
        }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityAction { library.open(deck) }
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
