import AnkiCore
import SwiftUI

/// Übersicht eines Stapels: was ansteht, die Kapitel und der Weg zu allem anderen.
struct DeckView: View {
    @Environment(Library.self) private var library
    let deckID: Int64
    @State private var graphs: Anki_Stats_GraphsResponse?
    @State private var seconds = 8.0

    var body: some View {
        if let deck = library.deck(deckID) {
            VStack(spacing: 0) {
                PageBar(title: deck.name) { Breadcrumb(path: deck.path) } actions: {
                    IconButton(.manage, "Karten verwalten", keys: "⌘⇧K") { library.go(.manage(deck.id)) }
                    if !library.isArchived(deck) { IconButton(.settings, "Stapeloptionen", keys: "⇧⌘O") { library.go(.options(deck.id)) }.disabled(deck.filtered) }
                    IconMenu(.more, "Mehr") { library.menu(for: deck) }
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 34) {
                        head(deck, seconds)
                        if let exam = library.examCovering(deck) { ExamCard(exam: exam, seconds: seconds, named: exam.deck != deck.id) }
                        if let children = deck.children {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Kapitel").font(.system(size: 14, weight: .medium))
                                DeckTable(decks: children, seconds: seconds, title: "Name")
                            }
                        }
                        if !deck.filtered, !library.isArchived(deck) { ShelfSection(deck: deck) }
                        if let graphs, deck.total > 0 { Activity(graphs: graphs) }
                    }
                    .frame(maxWidth: 860).padding(.horizontal, Theme.gutter).padding(.vertical, 36).frame(maxWidth: .infinity)
                }
            }
            .task(id: "\(deckID) \(library.revision)") {
                var request = Anki_Stats_GraphsRequest(); request.days = 365; request.search = "deck:" + quoted(deck.path)
                graphs = try? await library.client.runAsync { [request] in try $0.graphs(request) }
                request.days = 31; request.search = ""
                if let all = try? await library.client.runAsync({ [request] in try $0.graphs(request) }) { seconds = StudyStats(all, days: 30).pace }
            }
        }
    }

    private func head(_ deck: Deck, _ seconds: Double) -> some View {
        let minutes = StudyStats.minutes(new: deck.new, learn: deck.learn, due: deck.due, seconds: seconds)
        return VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(deck.name).font(.system(size: 26, weight: .semibold)).lineLimit(2)
                    Text(subtitle(deck, minutes)).font(.system(size: 14)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                if library.isArchived(deck) {
                    Button("Wiederherstellen") { library.unarchive(deck) }.buttonStyle(PrimaryButtonStyle(large: true))
                } else if deck.ready > 0 {
                    Button("Jetzt lernen") { library.study(deck.id) }.buttonStyle(PrimaryButtonStyle(large: true))
                        .keyboardShortcut(library.keysBusy ? nil : .defaultAction).tip("Jetzt lernen", "⏎")
                } else if deck.total > 0 {
                    Button("Mehr lernen") { library.sheet = .customStudy(deck.id) }.buttonStyle(PrimaryButtonStyle(large: true))
                } else {
                    Button("Neue Karte") { library.compose(in: deck.id) }.buttonStyle(PrimaryButtonStyle(large: true))
                }
            }
            if let text = library.description(of: deck.id), !text.isEmpty { Text(text).font(.system(size: 13.5)).lineSpacing(3).foregroundStyle(.secondary).textSelection(.enabled) }
            HStack(spacing: 12) {
                figure(deck.new, "Neu", Theme.new); figure(deck.learn, "Lernen", Theme.learn); figure(deck.due, "Fällig", Theme.due)
            }
            if !library.isArchived(deck), deck.ready > 0 || deck.total == 0 {
                HStack(spacing: 8) {
                    if deck.total > 0 {
                        StudyTimeButton().padding(.leading, -10)
                        if !deck.filtered, library.examCovering(deck) == nil { Button("Prüfung festlegen") { library.sheet = .exam(deck.id) }.buttonStyle(QuietButtonStyle()) }
                    }
                    if deck.total > 0 { Button("Mehr lernen") { library.sheet = .customStudy(deck.id) }.buttonStyle(QuietButtonStyle()) }
                    Button("Mit Agent erstellen") { library.agent.draft = "Erstelle 10 Karten zu "; library.showAgent = true; library.composing += 1 }.buttonStyle(QuietButtonStyle())
                }
            }
        }
    }

    private func subtitle(_ deck: Deck, _ minutes: Int) -> String {
        if library.isArchived(deck) { return "Im Archiv, \(deck.total.asCards)" }
        if deck.total == 0 { return "Noch keine Karten" }
        if deck.ready > 0 { return "\(deck.ready.asCards), etwa \(minutes.asMinutes)" }
        guard let future = graphs?.futureDue.futureDue, let next = future.filter({ $0.key > 0 && $0.value > 0 }).min(by: { $0.key < $1.key }) else { return "Für heute geschafft" }
        let when = next.key == 1 ? "morgen" : "in \(next.key) Tagen"
        return "Für heute geschafft, \(when) \(next.value == 1 ? "kommt" : "kommen") \(Int(next.value).asCards)"
    }

    private func figure(_ n: Int, _ label: String, _ color: Color) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(n, format: .number).font(.system(size: 24, weight: .medium)).foregroundStyle(n == 0 ? .tertiary : .primary)
                HStack(spacing: 6) { Circle().fill(color.opacity(n == 0 ? 0.4 : 1)).frame(width: 7, height: 7); Text(label).font(.system(size: 13)).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 12).background(Theme.surface, in: .rect(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line))
        .accessibilityElement(children: .combine)
    }
}

/// Stapel mit ihren Zahlen. Auf der Startseite und für Kapitel.
struct DeckTable: View {
    let decks: [Deck]
    let seconds: Double
    var title = "Stapel"
    var body: some View {
        Panel(radius: 14) {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Text(title); Spacer()
                    ForEach(["Neu", "Lernen", "Fällig"], id: \.self) { Text($0).frame(width: 56, alignment: .trailing) }
                    Text("Dauer").frame(width: 76, alignment: .trailing)
                }
                .font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 12).frame(height: 32)
                LazyVStack(spacing: 0) { ForEach(decks) { DeckTableRow(deck: $0, minutes: StudyStats.minutes(new: $0.new, learn: $0.learn, due: $0.due, seconds: seconds)) } }
            }
            .padding(5)
        }
    }
}

private struct DeckTableRow: View {
    @Environment(Library.self) private var library
    let deck: Deck
    let minutes: Int
    @State private var hover = false
    var body: some View {
        HStack(spacing: 0) {
            Text(deck.name).font(.system(size: 13.5)).lineLimit(1)
            if hover, deck.ready > 0, !library.isArchived(deck) { IconButton(.play, "Jetzt lernen", size: 15) { library.study(deck.id) }.padding(.leading, 4) }
            Spacer(minLength: 8)
            Counts(new: deck.new, learn: deck.learn, due: deck.due, width: 56)
            Text(minutes == 0 ? "" : "\(minutes) Min").font(.system(size: 13)).foregroundStyle(.secondary).monospacedDigit().frame(width: 76, alignment: .trailing)
        }
        .padding(.horizontal, 12).frame(height: 42)
        .background(Theme.wash(hover: hover), in: .rect(cornerRadius: 9)).contentShape(.rect)
        .onHover { hover = $0 }
        .onTapGesture { library.open(deck) }
        .cardMenu { library.menu(for: deck) }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityAction { library.open(deck) }
    }
}

/// Oberstapel als anklickbarer Pfad.
struct Breadcrumb: View {
    @Environment(Library.self) private var library
    let path: String
    /// true, wenn auch der Stapel selbst im Pfad stehen soll.
    var whole = false
    var body: some View {
        HStack(spacing: 0) {
            let parts = path.components(separatedBy: "::"), shown = whole ? parts.count : parts.count - 1
            // Bei tiefen Pfaden reichen die beiden letzten Ebenen.
            ForEach(shown < 1 ? [] : Array(max(1, shown - 1)...shown), id: \.self) { n in
                if let deck = library.flatDecks.first(where: { $0.path == parts.prefix(n).joined(separator: "::") }) {
                    Button { library.open(deck) } label: { Text(deck.name).font(.system(size: 13.5)).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: 170).fixedSize().padding(.horizontal, 7).frame(height: 28) }
                        .buttonStyle(WashButtonStyle())
                    Text("/").foregroundStyle(.tertiary)
                }
            }
        }
        .layoutPriority(-1)
    }
}

extension Library {
    func description(of deck: Int64) -> String? {
        var id = DeckID(); id.did = deck
        guard let full = try? client.getDeck(id), case .normal(let normal) = full.kind else { return nil }
        return normal.description_p.plain
    }
    func describe(_ deck: Int64, _ text: String) {
        perform {
            var id = DeckID(); id.did = deck
            var full = try $0.getDeck(id)
            guard case .normal(var normal) = full.kind else { return }
            normal.description_p = text; full.kind = .normal(normal)
            _ = try $0.updateDeck(full)
        }
    }
}
