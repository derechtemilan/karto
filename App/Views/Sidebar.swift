import SwiftUI

/// Linke Spalte. Wie ein Chatverlauf, nur mit den eigenen Stapeln.
struct Sidebar: View {
    @Environment(Library.self) private var library
    @State private var deleting: Deck?
    @AppStorage("openDecks") private var openIDs = ""
    @AppStorage("decksOpen") private var decksOpen = true
    @AppStorage("tagsOpen") private var tagsOpen = false

    private var open: Set<Int64> { Set(openIDs.split(separator: ",").compactMap { Int64($0) }) }
    private func set(_ id: Int64, open isOpen: Bool) {
        var ids = open
        if isOpen { ids.insert(id) } else { ids.remove(id) }
        openIDs = ids.sorted().map(String.init).joined(separator: ",")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                IconButton(.sidebar, "Seitenleiste ausblenden", keys: "⌃⌘S") { library.sidebarOpen = false }
            }
            .padding(.horizontal, 12).frame(height: Theme.bar).background { WindowDrag() }

            if library.route == .settings, library.session == nil { settings } else { main }
        }
        .background(Theme.side)
        .confirmationDialog("„\(deleting?.name ?? "")“ mit \(deleting?.total ?? 0) Karten löschen?",
                            isPresented: .init(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Löschen", role: .destructive) { if let deleting { library.deleteDeck(deleting.id) } }
        }
        .onChange(of: library.route, initial: true) { reveal() }
    }

    /// Klappt die Oberstapel auf, wenn ein Unterstapel von anderswo geöffnet wird.
    private func reveal() {
        guard let id = library.currentDeckID, let deck = library.deck(id) else { return }
        for parent in library.flatDecks where deck.path.hasPrefix(parent.path + "::") && !open.contains(parent.id) { set(parent.id, open: true) }
    }

    // MARK: Stapel

    @ViewBuilder private var main: some View {
        VStack(spacing: 1) {
            SideRow(glyph: .add, title: "Neue Karte", keys: "⌘N") { library.sheet = .addNote(deck: library.currentDeckID) }
            SideRow(glyph: .search, title: "Suchen", keys: "⌘K") { library.showPalette = true }
            SideRow(glyph: .importFile, title: "Importieren", keys: "⇧⌘I") { library.pickImport() }
            SideRow(glyph: .today, title: "Heute", keys: "⌘1", selected: shows(.today)) { library.go(.today) }
            SideRow(glyph: .cards, title: "Alle Karten", keys: "⌘2", selected: shows(.cards)) { library.go(.cards) }
            SideRow(glyph: .stats, title: "Analyse", keys: "⌘3", selected: shows(.stats)) { library.go(.stats) }
        }
        .padding(.horizontal, 8)

        ScrollView {
            LazyVStack(spacing: 1) {
                SectionHead(title: "Stapel", open: $decksOpen) {
                    IconButton(.add, "Neuer Stapel", keys: "⇧⌘N", size: 15) { library.sheet = .newDeck(parent: nil) }
                }
                if decksOpen {
                    ForEach(visible) { deck in
                        DeckRow(deck: deck, isOpen: open.contains(deck.id), selected: library.session?.deckID == deck.id || shows(.deck(deck.id)),
                                toggle: { set(deck.id, open: !open.contains(deck.id)) }, delete: { deleting = deck })
                    }
                }
                if !library.tags.isEmpty {
                    SectionHead(title: "Tags", open: $tagsOpen) { EmptyView() }
                    if tagsOpen {
                        ForEach(library.tags, id: \.self) { tag in
                            SideRow(glyph: .tag, title: tag.replacingOccurrences(of: "::", with: " / "), selected: shows(.tag(tag))) { library.go(.tag(tag)) }
                        }
                    }
                }
            }
            .padding(.horizontal, 8).padding(.bottom, 12)
        }
        .scrollIndicators(.never)

        Hairline()
        SideRow(glyph: .settings, title: "Einstellungen", keys: "⌘,") { library.go(.settings) }
            .padding(8)
    }

    private func shows(_ route: Route) -> Bool { library.session == nil && library.route == route }

    private var visible: [Deck] {
        let open = open
        func walk(_ decks: [Deck]) -> [Deck] { decks.flatMap { [$0] + (open.contains($0.id) ? walk($0.children ?? []) : []) } }
        return walk(library.decks)
    }

    // MARK: Einstellungen

    private var settings: some View {
        VStack(spacing: 1) {
            SideRow(glyph: .back, title: "Zurück", keys: "Esc") { library.leaveSettings() }.padding(.bottom, 10)
            ForEach(SettingsPage.allCases) { page in
                SideRow(glyph: page.glyph, title: page.rawValue, selected: library.settingsPage == page) { library.settingsPage = page }
            }
            Spacer()
        }
        .padding(.horizontal, 8)
    }
}

private struct SideRow: View {
    let glyph: Glyph
    let title: String
    var keys = ""
    var selected = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Icon(glyph).foregroundStyle(.primary.opacity(0.8))
                Text(title).font(.system(size: 13)).lineLimit(1)
                Spacer(minLength: 4)
                if hover, !keys.isEmpty { Text(keys).font(.system(size: 12)).foregroundStyle(.tertiary) }
            }
            .padding(.horizontal, 10).frame(height: 32)
        }
        .buttonStyle(WashButtonStyle(selected: selected, radius: 8))
        .onHover { hover = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct SectionHead<Action: View>: View {
    let title: String
    @Binding var open: Bool
    @ViewBuilder var action: Action
    @State private var hover = false
    var body: some View {
        HStack(spacing: 0) {
            Button { open.toggle() } label: {
                HStack(spacing: 2) {
                    Text(title).font(.system(size: 12, weight: .medium))
                    Icon(.down, size: 15).rotationEffect(.degrees(open ? 0 : -90))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary).frame(height: 30).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityLabel(title).accessibilityValue(open ? "Aufgeklappt" : "Zugeklappt")
            action.opacity(hover ? 1 : 0)
        }
        .padding(.leading, 10).padding(.top, 16)
        .contentShape(.rect).onHover { hover = $0 }
    }
}

private struct DeckRow: View {
    @Environment(Library.self) private var library
    let deck: Deck
    let isOpen: Bool
    let selected: Bool
    let toggle: () -> Void
    let delete: () -> Void
    @State private var hover = false
    @State private var dropping = false

    private var hasChildren: Bool { deck.children != nil }

    var body: some View {
        HStack(spacing: 2) {
            Text(deck.name).font(.system(size: 13)).lineLimit(1).foregroundStyle(deck.level > 1 && !selected ? .secondary : .primary)
            if hasChildren {
                Button(action: toggle) {
                    Icon(.right, size: 15).foregroundStyle(.tertiary).rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 18, height: 24).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel(isOpen ? "Zuklappen" : "Aufklappen")
            }
            Spacer(minLength: 4)
            ZStack(alignment: .trailing) {
                if deck.ready > 0 {
                    Text(deck.ready, format: .number).font(.system(size: 12).monospacedDigit()).foregroundStyle(.tertiary)
                        .opacity(hover ? 0 : 1).accessibilityLabel("\(deck.ready) bereit")
                }
                MenuButton { library.menu(for: deck, delete: delete) } label: { Icon(.more, size: 16).frame(width: 26, height: 24) }
                    .opacity(hover ? 1 : 0).accessibilityLabel("Aktionen für \(deck.name)")
                    .padding(.trailing, -4)
            }
        }
        .padding(.leading, 10 + CGFloat(deck.level - 1) * 14).padding(.trailing, 10).frame(height: 32)
        .background(Theme.wash(hover: hover, selected: selected || dropping), in: .rect(cornerRadius: 8))
        .contentShape(.rect)
        .onHover { hover = $0 }
        .onTapGesture(perform: open)
        .cardMenu { library.menu(for: deck, delete: delete) }
        .draggable(String(deck.id))
        .dropDestination(for: String.self) { items, _ in
            guard let id = items.first.flatMap(Int64.init) else { return false }
            library.moveDeck(id, under: deck.id); return true
        } isTargeted: { dropping = $0 }
        .focusable(interactions: .activate)
        .onKeyPress(keys: [.return, .space]) { _ in open(); return .handled }
        .accessibilityElement(children: .contain).accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel(deck.name).accessibilityAction { open() }
    }

    /// Beginnt direkt mit den Karten und klappt die Kapitel auf. Ein weiterer Klick klappt sie wieder zu.
    private func open() {
        if selected { if hasChildren { toggle() }; return }
        library.open(deck)
        if hasChildren, !isOpen { toggle() }
    }
}

extension Library {
    @MenuBuilder func menu(for deck: Deck, delete: @escaping () -> Void) -> [MenuEntry] {
        MenuEntry.item("Lernen", keys: "L", glyph: .play) { self.study(deck.id) }
        MenuEntry.item("Karten verwalten", keys: "K", glyph: .cards) { self.go(.deck(deck.id)) }
        MenuEntry.item("Mehr lernen", keys: "M", glyph: .flash) { self.sheet = .customStudy(deck.id) }
        MenuEntry.divider
        if deck.filtered {
            MenuEntry.item("Neu aufbauen", glyph: .retry) { self.perform { var r = DeckID(); r.did = deck.id; _ = try $0.rebuildFilteredDeck(r) } }
            MenuEntry.item("Leeren", glyph: .broom) { self.perform { var r = DeckID(); r.did = deck.id; _ = try $0.emptyFilteredDeck(r) } }
        } else {
            MenuEntry.item("Neue Karte", keys: "N", glyph: .add) { self.sheet = .addNote(deck: deck.id) }
            MenuEntry.item("Neuer Unterstapel", keys: "U", glyph: .newDeck) { self.sheet = .newDeck(parent: deck.id) }
            MenuEntry.item("Stapeloptionen", keys: "O", glyph: .settings) { self.sheet = .deckOptions(deck.id) }
        }
        MenuEntry.divider
        MenuEntry.item("Umbenennen", keys: "R", glyph: .edit) { self.sheet = .renameDeck(deck.id, deck.name) }
        if deck.level > 1 { MenuEntry.item("Auf oberste Ebene", glyph: .send) { self.moveDeck(deck.id, under: 0) } }
        MenuEntry.item("Exportieren", keys: "E", glyph: .exportFile) { self.sheet = .export(deck: deck.id) }
        MenuEntry.divider
        MenuEntry.item("Löschen", keys: "⌫", destructive: true, glyph: .delete, action: delete)
    }
}
