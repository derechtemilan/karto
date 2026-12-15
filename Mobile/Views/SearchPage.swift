import AnkiCore
import SwiftUI

/// Treffer unter der aufgeklappten Suchleiste. Versteht Text und Ankis Suchsyntax.
struct SearchResults: View {
    @Environment(Library.self) private var library
    let query: String
    /// So weit rücken die Filter in die Kopfzeile, wo sonst die Unterzeile steht.
    var lift: CGFloat = 0
    let choose: (Int64) -> Void
    @State private var filter = ""
    @State private var found: [Int64] = []
    @State private var searched = false

    private static let filters = [(L("Heute gelernt"), "rated:1"), (L("Fällig"), "is:due"), (L("Markiert"), "-flag:0"), (L("Problemkarten"), "tag:leech"), (L("Ausgesetzt"), "is:suspended")]
    private var search: String { [filter, query.trimmingCharacters(in: .whitespaces)].filter { !$0.isEmpty }.map { "(\($0))" }.joined(separator: " ") }

    var body: some View {
        List {
            if !found.isEmpty {
                Section(found.count.asCards) {
                    ForEach(found, id: \.self) { id in
                        Button { choose(id) } label: { ResultRow(id: id).contentShape(.rect) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .safeAreaBar(edge: .top) { chips.padding(.top, -lift) }
        .overlay { if found.isEmpty, searched { ContentUnavailableView("Nichts gefunden", image: Glyph.search.name(filled: false)) } }
        .task(id: "\(library.quietRevision) \(search)") { await run() }
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Self.filters, id: \.1) { name, value in
                    let on = filter == value
                    Button { filter = on ? "" : value } label: {
                        Text(name).font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(height: 36).contentShape(.capsule)
                    }
                    .buttonStyle(.plain).foregroundStyle(on ? Color(uiColor: .systemBackground) : .primary)
                    .glassEffect(on ? .regular.tint(.primary).interactive() : .regular.interactive(), in: .capsule)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.vertical, 6)
        }
        .scrollIndicators(.hidden).contentMargins(.horizontal, 16, for: .scrollContent)
    }

    private func run() async {
        guard library.session == nil else { return }
        guard !search.isEmpty else { found = []; searched = false; return }
        try? await Task.sleep(for: .milliseconds(200))
        guard !Task.isCancelled else { return }
        var request = Anki_Search_SearchRequest()
        // Archivierte Karten bleiben draußen, wie überall sonst.
        request.search = [search, library.activeScope].filter { !$0.isEmpty }.joined(separator: " "); request.order.builtin.column = "noteFld"
        // Halb getippte Suchen sind oft noch ungültig, das ist kein Fehler.
        let ids = (try? await library.client.runAsync { [request] in try $0.searchCards(request).ids }) ?? []
        guard !Task.isCancelled else { return }
        found = ids; searched = true
    }
}

private struct ResultRow: View {
    @Environment(Library.self) private var library
    let id: Int64
    var body: some View {
        let _ = library.revision
        if let card = library.card(id), let note = library.note(card.noteID) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if card.flags & 7 > 0 { Icon(.flag, size: 14, filled: true).foregroundStyle(Theme.flags[Int(card.flags & 7)]) }
                    Text(CardText.title(note)).lineLimit(2).opacity(card.queue < 0 ? 0.55 : 1)
                }
                HStack { Text(library.deck(card.deckID)?.name ?? "").lineLimit(1); Spacer(); Text(library.dueText(card)) }.font(.subheadline).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// Eine Karte mit beiden Seiten.
struct CardPage: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let id: Int64
    @State private var rendered: RenderedCard?
    @State private var insets: [CGFloat] = [0, 0]
    @State private var ground: NativeColor?
    @State private var asksDelete = false
    var body: some View {
        let _ = library.revision
        let card = library.card(id)
        ZStack {
            (ground.map { Color(uiColor: $0) } ?? Theme.canvas).ignoresSafeArea()
            if let rendered { CardPreview(card: rendered, insets: insets, onBackground: { ground = $0 }).ignoresSafeArea() } else { ContentUnavailableView("Karte nicht mehr da", image: Glyph.cards.name(filled: false)) }
        }
        .onGeometryChange(for: [CGFloat].self) { [$0.safeAreaInsets.top, $0.safeAreaInsets.bottom] } action: { insets = $0 }
        .toolbarVisibility(.hidden, for: .tabBar)
        .toolbarColorScheme(ground?.scheme, for: .navigationBar)
        .navigationTitle(card.map(library.dueText) ?? "").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let card {
                Menu {
                    Menu { FlagPicker(flag: Int(card.flags & 7)) { library.flag([id], $0) } } label: { FlagPicker.label(L("Markierung"), Int(card.flags & 7)) }
                    if card.queue < 0 { Button { library.restore([id]) } label: { Label(L("Wieder lernen"), glyph: .play) } }
                    else { Button { library.suspend([id]) } label: { Label(L("Aussetzen"), glyph: .pause) } }
                    Button { library.reset([id]) } label: { Label(L("Von vorn lernen"), glyph: .retry) }
                    Divider()
                    Button(role: .destructive) { asksDelete = true } label: { Label(L("Karte löschen"), glyph: .delete) }.tint(.red)
                } label: { Label(L("Mehr"), glyph: .more) }
            }
        }
        .alert("Karte löschen?", isPresented: $asksDelete) {
            Button("Löschen", role: .destructive) { library.delete(cards: [id]); dismiss() }
            Button("Abbrechen", role: .cancel) {}
        } message: { Text("Alle Karten dieser Notiz werden gelöscht.") }
        .onAppear { rendered = try? CardRenderer.render(card: id, library: library) }
    }
}
