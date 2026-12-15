import AnkiCore
import SwiftUI

typealias DeckID = Anki_Decks_DeckId

struct TodayView: View {
    @Environment(Library.self) private var library
    @State private var graphs: Anki_Stats_GraphsResponse?

    private var hasCards: Bool { library.flatDecks.contains { $0.total > 0 } }
    /// Der Stapel der nächsten Prüfung geht vor. Sonst Wiederholungen zuerst, weil sie sonst liegen bleiben. Danach der Stapel mit den meisten neuen Karten.
    private var next: Deck? { library.exams.lazy.compactMap { library.deck($0.deck) }.first { $0.ready > 0 } ?? library.decks.filter { $0.ready > 0 }.max { ($0.learn + $0.due, $0.new) < ($1.learn + $1.due, $1.new) } }

    var body: some View {
        let stats = graphs.map { StudyStats($0, days: 30) }
        let seconds = stats?.pace ?? 8
        let minutes = library.decks.reduce(0) { $0 + StudyStats.minutes(new: $1.new, learn: $1.learn, due: $1.due, seconds: seconds) }
        VStack(spacing: 0) {
            PageBar(title: "Heute", detail: library.totalReady > 0 ? "\(library.totalReady.asCards), etwa \(minutes.asMinutes)" : "") { EmptyView() }
            if hasCards {
                ScrollView {
                    VStack(alignment: .leading, spacing: 36) {
                        VStack(alignment: .leading, spacing: 20) {
                            headline(seconds)
                            ForEach(library.exams.prefix(3)) { ExamCard(exam: $0, seconds: seconds, named: true) }
                        }
                        DeckTable(decks: library.decks, seconds: seconds)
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
            if AnkiProfile.exists { Button("Anki übernehmen") { library.go(.anki) }.buttonStyle(PrimaryButtonStyle()) }
            Button("Datei importieren") { library.pickImport() }.buttonStyle(QuietButtonStyle())
            Button("Beispiel laden") { Samples.install(in: library) }.buttonStyle(QuietButtonStyle())
            Button("Mit Agent erstellen") { library.agent.draft = "Erstelle 10 Karten zu "; library.showAgent = true; library.composing += 1 }.buttonStyle(QuietButtonStyle())
        }
    }

    @ViewBuilder private func headline(_ seconds: Double) -> some View {
        if let next {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(next.name).font(.system(size: 26, weight: .semibold)).lineLimit(2)
                    Text("\(next.ready.asCards), etwa \(StudyStats.minutes(new: next.new, learn: next.learn, due: next.due, seconds: seconds).asMinutes)").font(.system(size: 14)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                StudyTimeButton()
                Button("Jetzt lernen") { library.study(next.id) }.buttonStyle(PrimaryButtonStyle(large: true))
                    .keyboardShortcut(library.keysBusy ? nil : .defaultAction).tip("Jetzt lernen", "⏎")
            }
        } else {
            let tomorrow = Int(graphs?.futureDue.futureDue[1] ?? 0)
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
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
