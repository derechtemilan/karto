import AnkiCore
import SwiftUI

/// Kartenliste eines Stapels.
struct ManageView: View {
    @Environment(Library.self) private var library
    let deckID: Int64
    var body: some View {
        if let deck = library.deck(deckID) { CardsView(scope: "deck:" + quoted(deck.path), title: L("Karten"), deck: deck) }
    }
}

struct CardsView: View {
    @Environment(Library.self) private var library
    let scope: String
    let title: String
    var deck: Deck?

    @State private var query = ""
    @State private var rows: [Int64] = []
    @State private var loaded = false
    @State private var invalid = false
    @State private var detail: Detail = .preview
    @State private var fits = true
    @AppStorage("sort") private var sort = "noteCrt"
    @AppStorage("sortReverse") private var reverse = true
    @AppStorage("detailOpen") private var detailOpen = true
    /// Anteil der Breite. Standard ist die Hälfte.
    @AppStorage("detailShare") private var detailShare = 0.5

    enum Detail: String, CaseIterable { case preview = "Vorschau", edit = "Bearbeiten", info = "Verlauf" }

    private static let tableWidth: CGFloat = 300, detailMinimum: CGFloat = 300
    private static let sorts = [("noteCrt", L("Erstellt")), ("noteFld", L("Vorderseite")), ("cardDue", L("Fällig")), ("cardIvl", L("Intervall")),
                                ("cardLapses", L("Fehler")), ("difficulty", L("Schwierigkeit")), ("cardMod", L("Geändert"))]

    private var fullQuery: String {
        let typed = query.trimmingCharacters(in: .whitespaces)
        return [scope, typed.isEmpty ? "" : "(\(typed))"].filter { !$0.isEmpty }.joined(separator: " ")
    }
    private var selected: [Int64] { Array(library.selection) }
    private var showsDetail: Bool { detailOpen && fits }

    @MenuBuilder private func sorting() -> [MenuEntry] {
        for (key, name) in Self.sorts { MenuEntry.item(name, checked: sort == key) { sort = key } }
        MenuEntry.divider
        MenuEntry.item(L("Absteigend"), checked: reverse) { reverse.toggle() }
    }
    @MenuBuilder private func filters() -> [MenuEntry] {
        MenuEntry.item(L("Alle"), checked: query.isEmpty) { query = "" }
        MenuEntry.divider
        for (name, search) in [(L("Neu"), "is:new"), (L("Fällig"), "is:due"), (L("Heute gelernt"), "rated:1"), (L("Problemkarten"), "tag:leech"), (L("Markiert"), "-flag:0"), (L("Ausgesetzt"), "is:suspended")] {
            MenuEntry.item(name, checked: query == search) { query = search }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: title, detail: rows.isEmpty ? "" : rows.count == 1 ? L("1 Karte") : L("\(rows.count.formatted()) Karten")) {
                if let deck { IconButton(.back, L("Zurück"), keys: "Esc") { library.back() }; Breadcrumb(path: deck.path, whole: true) }
            } actions: {
                if !rows.isEmpty || !query.isEmpty {
                    SearchField(prompt: L("Suchen"), text: $query).frame(minWidth: 110, maxWidth: 220).padding(.trailing, 4)
                    IconMenu(.filter, L("Filter")) { filters() }
                    IconMenu(.sort, L("Sortieren")) { sorting() }
                    IconButton(.eye, showsDetail ? L("Vorschau ausblenden") : L("Vorschau zeigen"), selected: showsDetail) { if showsDetail { detailOpen = false } else { openDetail() } }
                }
            }
            if rows.isEmpty && query.isEmpty {
                if loaded {
                    EmptyState(glyph: .cards, title: L("Noch keine Karten")) {
                        Button("Mit Agent erstellen") {
                            library.agent.draft = L("Erstelle 10 Karten zu "); library.showAgent = true; library.composing += 1
                        }.buttonStyle(QuietButtonStyle())
                        Button("Neue Karte") { library.compose(in: deck?.id) }.buttonStyle(PrimaryButtonStyle())
                    }
                } else { Color.clear }
            } else {
                GeometryReader { box in
                    let room = box.size.width - Self.tableWidth, split = detailOpen && room >= Self.detailMinimum
                    let width = Binding(get: { max(Self.detailMinimum, min(box.size.width * detailShare, room)) }, set: { detailShare = $0 / box.size.width })
                    HStack(spacing: 0) {
                        list(width: box.size.width - (split ? width.wrappedValue : 0)).frame(maxWidth: .infinity, maxHeight: .infinity)
                        if split {
                            ResizeLine(width: width, range: Self.detailMinimum...max(Self.detailMinimum, room), leading: false)
                            inspector.frame(width: width.wrappedValue)
                        }
                    }
                }
                .onGeometryChange(for: Bool.self) { $0.size.width >= Self.tableWidth + Self.detailMinimum } action: { fits = $0 }
            }
        }
        .task(id: [fullQuery, sort, "\(reverse)", "\(library.revision)"]) {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(160)) }
            guard !Task.isCancelled else { return }
            search()
        }
        .background {
            if deck != nil, !library.keysBusy, library.marked.isEmpty { Button("") { library.back() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        }
    }

    private func askDelete(_ ids: [Int64]) {
        library.confirmation = .init(title: ids.count == 1 ? L("Karte löschen?") : L("\(ids.count) Karten löschen?"), detail: L("Alle Karten derselben Notizen werden mit gelöscht. Mit ⌘Z lässt sich das widerrufen."), button: L("Löschen")) { library.delete(cards: ids) }
    }

    /// Macht bei Platzmangel den Agenten zu, damit die Vorschau sichtbar wird.
    private func openDetail() {
        detailOpen = true
        if !fits { library.showAgent = false }
    }

    private func search() {
        do {
            let ids = try library.search(fullQuery, sort: sort, reverse: reverse)
            rows = ids; invalid = false; loaded = true
            library.selection.formIntersection(ids)
            if library.selection.isEmpty, let first = ids.first { library.selection = [first]; library.picked = false }
        } catch { invalid = true; rows = [] }
    }

    private func list(width: CGFloat) -> some View {
        let showsDeck = width > 470 && (deck == nil || deck?.children != nil)
        return CardTable(library: library, ids: rows, revision: library.revision, selection: library.selection, showsDeck: showsDeck,
                         select: { library.selection = $0; library.picked = !$0.isEmpty }, open: { openDetail(); detail = .edit },
                         delete: { if !selected.isEmpty { askDelete(selected) } }, menu: { actions(selected) })
            .overlay { if rows.isEmpty { EmptyState(glyph: .search, title: invalid ? L("Suche nicht lesbar") : L("Nichts gefunden")) } }
    }

    @MenuBuilder private func actions(_ ids: [Int64]) -> [MenuEntry] {
        MenuEntry.item(L("Bearbeiten"), keys: "E", enabled: ids.count == 1, glyph: .edit) { openDetail(); detail = .edit }
        MenuEntry.item(L("Mit Agent bearbeiten"), keys: "A", glyph: .chat) { library.picked = true; library.showAgent = true; library.composing += 1 }
        MenuEntry.divider
        MenuEntry.item(L("Verschieben"), keys: "V", glyph: .move) { Menus.shared.chooseDeck(selected: ids.first.flatMap { library.card($0)?.deckID } ?? -1) { library.move(ids, to: $0) } }
        MenuEntry.menu(L("Markierung"), glyph: .flag) { library.flagMenu(current: nil) { library.flag(ids, $0) } }
        MenuEntry.item(L("Tag hinzufügen"), keys: "T", glyph: .tag) { library.question = .init(title: L("Tag hinzufügen"), placeholder: Word.tag) { library.tag(ids, $0) } }
        MenuEntry.item(L("Tag entfernen"), glyph: .close) { library.question = .init(title: L("Tag entfernen"), placeholder: Word.tag) { library.tag(ids, $0, remove: true) } }
        MenuEntry.divider
        MenuEntry.item(L("Fälligkeit setzen"), keys: "F", glyph: .time) { library.question = .init(title: L("Fällig in wie vielen Tagen?"), placeholder: "3") { library.setDue(ids, days: $0) } }
        MenuEntry.item(L("Aussetzen"), keys: "S", glyph: .pause) { library.suspend(ids) }
        MenuEntry.item(L("Fortsetzen"), glyph: .play) { library.restore(ids) }
        MenuEntry.item(L("Zurücksetzen"), glyph: .undo) { library.reset(ids) }
        MenuEntry.divider
        MenuEntry.item(L("Löschen"), keys: "⌫", destructive: true, glyph: .delete) { askDelete(ids) }
    }

    @ViewBuilder private var inspector: some View {
        if library.selection.count > 1 {
            EmptyState(glyph: .cards, title: L("\(library.selection.count) ausgewählt")) {
                MenuButton(selected: true, radius: 15) { actions(selected) } label: { Text("Aktionen").font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).frame(height: 30) }
            }
        } else if let id = library.selection.first, let card = library.card(id) {
            VStack(spacing: 0) {
                HStack { Switcher(options: Detail.allCases.map { ($0, L(.init($0.rawValue))) }, selection: $detail); Spacer() }
                    .padding(.horizontal, 14).frame(height: 48)
                switch detail {
                case .preview:
                    if let rendered = try? CardRenderer.render(card: id, library: library) { CardPreview(card: rendered) } else { Spacer() }
                case .edit: NoteEditor(noteID: card.noteID)
                case .info: CardInfo(cardID: id)
                }
            }
        } else { Color.clear }
    }
}

private struct CardInfo: View {
    @Environment(Library.self) private var library
    let cardID: Int64
    private var stats: Anki_Stats_CardStatsResponse? {
        var request = Anki_Cards_CardId(); request.cid = cardID
        return try? library.client.cardStats(request)
    }
    var body: some View {
        let _ = library.revision
        if let stats {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 9) {
                        line(L("Stapel"), stats.deck.replacingOccurrences(of: "::", with: " / "))
                        line(L("Typ"), stats.notetype)
                        line(L("Erstellt"), date(stats.added))
                        line(L("Wiederholungen"), stats.reviews.formatted())
                        line(L("Fehler"), stats.lapses.formatted())
                        if stats.interval > 0 { line(L("Intervall"), L("\(stats.interval) Tage")) }
                        if stats.hasMemoryState {
                            line(L("Stabilität"), L("\(Int(stats.memoryState.stability.rounded())) Tage"))
                            line(L("Schwierigkeit"), Double((stats.memoryState.difficulty - 1) / 9).formatted(.percent.precision(.fractionLength(0))))
                        }
                        if stats.hasFsrsRetrievability { line(L("Abrufbarkeit"), Double(stats.fsrsRetrievability).formatted(.percent.precision(.fractionLength(0)))) }
                    }
                    if !stats.revlog.isEmpty {
                        Hairline()
                        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 9) {
                            ForEach(Array(stats.revlog.enumerated()), id: \.offset) { _, entry in
                                GridRow {
                                    Text(date(entry.time)).foregroundStyle(.secondary)
                                    Text(["Manuell", "Nochmal", "Schwer", "Gut", "Einfach"][safe: Int(entry.buttonChosen)] ?? "")
                                        .foregroundStyle(entry.buttonChosen == 1 ? Theme.warning : .primary)
                                    Text("\(Int(entry.takenSecs.rounded())) s").foregroundStyle(.secondary).monospacedDigit()
                                }
                            }
                        }
                    }
                }
                .font(.callout).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.vertical, 8)
            }
        }
    }
    private func line(_ name: String, _ value: String) -> some View {
        GridRow { Text(name).foregroundStyle(.secondary); Text(value).textSelection(.enabled) }
    }
    private func date(_ seconds: Int64) -> String {
        Date(timeIntervalSince1970: Double(seconds)).formatted(date: .abbreviated, time: .omitted)
    }
}

extension Library {
    @MenuBuilder func flagMenu(current: Int?, set: @escaping (Int) -> Void) -> [MenuEntry] {
        for i in 0..<8 { MenuEntry.item(Theme.flagNames[i], checked: current == i, glyph: i == 0 ? nil : .flag, tint: i == 0 ? nil : Theme.flags[i]) { set(i) } }
    }
}
