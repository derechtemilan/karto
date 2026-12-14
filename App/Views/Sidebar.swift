import SwiftUI

struct Sidebar: View {
    @Environment(Library.self) private var library
    @State private var deleting: Deck?
    @AppStorage("tagsOpen") private var tagsOpen = false

    var body: some View {
        @Bindable var library = library
        List(selection: $library.route) {
            Section {
                row("Heute", .today, .today)
                row("Karten", .cards, .cards)
                row("Statistik", .stats, .stats)
            }
            Section("Stapel") {
                OutlineGroup(library.decks, children: \.children) { deck in
                    DeckRow(deck: deck)
                        .tag(Route.deck(deck.id))
                        .contextMenu { DeckMenu(deck: deck) { deleting = deck } }
                        .draggable(String(deck.id))
                        .dropDestination(for: String.self) { items, _ in
                            guard let id = items.first.flatMap(Int64.init) else { return false }
                            library.moveDeck(id, under: deck.id); return true
                        }
                }
            }
            if !library.tags.isEmpty {
                Section("Tags", isExpanded: $tagsOpen) {
                    ForEach(library.tags, id: \.self) { tag in
                        Label { Text(tag) } icon: { Icon(.tag, size: 16) }.tag(Route.tag(tag))
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button { library.sheet = .newDeck(parent: nil) } label: { Label("Neuer Stapel", systemImage: "plus").frame(height: 28).contentShape(.rect) }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 16).padding(.bottom, 10)
        }
        .confirmationDialog("„\(deleting?.name ?? "")“ mit \(deleting?.total ?? 0) Karten löschen?",
                            isPresented: .init(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Löschen", role: .destructive) { if let deleting { library.deleteDeck(deleting.id) } }
        }
    }

    private func row(_ title: String, _ glyph: Glyph, _ route: Route) -> some View {
        Label { Text(title) } icon: { Icon(glyph, filled: library.route == route) }.tag(route)
    }
}

private struct DeckRow: View {
    let deck: Deck
    var body: some View {
        HStack {
            Text(deck.name).lineLimit(1)
            Spacer()
            if deck.ready > 0 {
                Text(deck.ready, format: .number).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    .accessibilityLabel("\(deck.ready) bereit")
            }
        }
    }
}

struct DeckMenu: View {
    @Environment(Library.self) private var library
    let deck: Deck
    let delete: () -> Void
    var body: some View {
        Button("Lernen") { library.study(deck.id) }
        Button("Mehr lernen") { library.sheet = .customStudy(deck.id) }
        Divider()
        if deck.filtered {
            Button("Neu aufbauen") { library.perform { var r = DeckID(); r.did = deck.id; _ = try $0.rebuildFilteredDeck(r) } }
            Button("Leeren") { library.perform { var r = DeckID(); r.did = deck.id; _ = try $0.emptyFilteredDeck(r) } }
        } else {
            Button("Neue Karte") { library.sheet = .addNote(deck: deck.id) }
            Button("Neuer Unterstapel") { library.sheet = .newDeck(parent: deck.id) }
            Button("Optionen") { library.sheet = .deckOptions(deck.id) }
        }
        Button("Umbenennen") { library.sheet = .renameDeck(deck.id, deck.name) }
        if deck.level > 1 { Button("Auf oberste Ebene") { library.moveDeck(deck.id, under: 0) } }
        Button("Exportieren") { library.sheet = .export(deck: deck.id) }
        Divider()
        Button("Löschen", role: .destructive, action: delete)
    }
}
