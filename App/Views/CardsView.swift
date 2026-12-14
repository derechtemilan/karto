import AnkiCore
import SwiftUI

/// Kartenliste eines Stapels.
struct ManageView: View {
    @Environment(Library.self) private var library
    let deckID: Int64
    var body: some View {
        if let deck = library.deck(deckID) { CardsView(scope: "deck:" + quoted(deck.path), title: "Karten", deck: deck) }
    }
}

struct CardRow: Identifiable, Hashable { let id: Int64 }

struct CardsView: View {
    @Environment(Library.self) private var library
    let scope: String
    let title: String
    var deck: Deck?

    @State private var query = ""
    @State private var rows: [CardRow] = []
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
    private static let sorts = [("noteCrt", "Erstellt"), ("noteFld", "Vorderseite"), ("cardDue", "Fällig"), ("cardIvl", "Intervall"),
                                ("cardLapses", "Fehler"), ("difficulty", "Schwierigkeit"), ("cardMod", "Geändert")]

    private var fullQuery: String {
        let typed = query.trimmingCharacters(in: .whitespaces)
        return [scope, typed.isEmpty ? "" : "(\(typed))"].filter { !$0.isEmpty }.joined(separator: " ")
    }
    private var selected: [Int64] { Array(library.selection) }
    private var showsDetail: Bool { detailOpen && fits }

    @MenuBuilder private func sorting() -> [MenuEntry] {
        for (key, name) in Self.sorts { MenuEntry.item(name, checked: sort == key) { sort = key } }
        MenuEntry.divider
        MenuEntry.item("Absteigend", checked: reverse) { reverse.toggle() }
    }
    @MenuBuilder private func filters() -> [MenuEntry] {
        MenuEntry.item("Alle", checked: query.isEmpty) { query = "" }
        MenuEntry.divider
        for (name, search) in [("Neu", "is:new"), ("Fällig", "is:due"), ("Heute gelernt", "rated:1"), ("Problemkarten", "tag:leech"), ("Markiert", "-flag:0"), ("Ausgesetzt", "is:suspended")] {
            MenuEntry.item(name, checked: query == search) { query = search }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: title, detail: rows.isEmpty ? "" : rows.count == 1 ? "1 Karte" : "\(rows.count.formatted()) Karten") {
                if let deck { IconButton(.back, "Zurück", keys: "Esc") { library.back() }; Breadcrumb(path: deck.path, whole: true) }
            } actions: {
                if !rows.isEmpty || !query.isEmpty {
                    SearchField(prompt: "Suchen", text: $query).frame(minWidth: 110, maxWidth: 220).padding(.trailing, 4)
                    IconMenu(.filter, "Filter") { filters() }
                    IconMenu(.sort, "Sortieren") { sorting() }
                    IconButton(.eye, showsDetail ? "Vorschau ausblenden" : "Vorschau zeigen", selected: showsDetail) { if showsDetail { detailOpen = false } else { openDetail() } }
                }
            }
            if rows.isEmpty && query.isEmpty {
                if loaded {
                    EmptyState(glyph: .cards, title: "Noch keine Karten") {
                        Button("Mit Agent erstellen") {
                            library.agent.draft = "Erstelle 10 Karten zu "; library.showAgent = true; library.composing += 1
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
            if deck != nil, !library.keysBusy { Button("") { library.back() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        }
    }

    private func askDelete(_ ids: [Int64]) {
        library.confirmation = .init(title: ids.count == 1 ? "Karte löschen?" : "\(ids.count) Karten löschen?", detail: "Alle Karten derselben Notizen werden mit gelöscht. Mit ⌘Z lässt sich das widerrufen.", button: "Löschen") { library.delete(cards: ids) }
    }

    /// Macht bei Platzmangel den Agenten zu, damit die Vorschau sichtbar wird.
    private func openDetail() {
        detailOpen = true
        if !fits { library.showAgent = false }
    }

    private func search() {
        do {
            let ids = try library.search(fullQuery, sort: sort, reverse: reverse)
            rows = ids.map(CardRow.init); invalid = false; loaded = true
            library.selection.formIntersection(ids)
            if library.selection.isEmpty, let first = ids.first { library.selection = [first]; library.picked = false }
        } catch { invalid = true; rows = [] }
    }

    private func list(width: CGFloat) -> some View {
        let selection = Binding(get: { library.selection }, set: { library.selection = $0; library.picked = !$0.isEmpty })
        let showsDeck = width > 470 && (deck == nil || deck?.children != nil)
        return List(rows, selection: selection) { row in
            CardLine(library: library, id: row.id, showsDeck: showsDeck).listRowSeparatorTint(Theme.line)
                .frame(maxHeight: .infinity).contentShape(.rect)
                .cardMenu { if !library.selection.contains(row.id) { library.selection = [row.id]; library.picked = true } } _: { actions(Array(library.selection)) }
        }
        .listStyle(.inset(alternatesRowBackgrounds: false))
        .environment(\.defaultMinListRowHeight, 36)
        .scrollContentBackground(.hidden)
        .overlay { if rows.isEmpty { EmptyState(glyph: .search, title: invalid ? "Suche nicht lesbar" : "Nichts gefunden") } }
        .contextMenu(forSelectionType: Int64.self) { _ in } primaryAction: { _ in openDetail(); detail = .edit }
        .onDeleteCommand { if !selected.isEmpty { askDelete(selected) } }
    }

    @MenuBuilder private func actions(_ ids: [Int64]) -> [MenuEntry] {
        MenuEntry.item("Bearbeiten", keys: "E", enabled: ids.count == 1, glyph: .edit) { openDetail(); detail = .edit }
        MenuEntry.item("Mit Agent bearbeiten", keys: "A", glyph: .agent) { library.picked = true; library.showAgent = true; library.composing += 1 }
        MenuEntry.divider
        MenuEntry.item("Verschieben", keys: "V", glyph: .move) { Menus.shared.chooseDeck(selected: ids.first.flatMap { library.card($0)?.deckID } ?? -1) { library.move(ids, to: $0) } }
        MenuEntry.menu("Markierung", glyph: .flag) { library.flagMenu(current: nil) { library.flag(ids, $0) } }
        MenuEntry.item("Tag hinzufügen", keys: "T", glyph: .tag) { library.question = .init(title: "Tag hinzufügen", placeholder: "Tag") { library.tag(ids, $0) } }
        MenuEntry.item("Tag entfernen", glyph: .close) { library.question = .init(title: "Tag entfernen", placeholder: "Tag") { library.tag(ids, $0, remove: true) } }
        MenuEntry.divider
        MenuEntry.item("Fälligkeit setzen", keys: "F", glyph: .time) { library.question = .init(title: "Fällig in wie vielen Tagen?", placeholder: "3") { library.setDue(ids, days: $0) } }
        MenuEntry.item("Aussetzen", keys: "S", glyph: .pause) { library.suspend(ids) }
        MenuEntry.item("Fortsetzen", glyph: .play) { library.restore(ids) }
        MenuEntry.item("Zurücksetzen", glyph: .undo) { library.reset(ids) }
        MenuEntry.divider
        MenuEntry.item("Löschen", keys: "⌫", destructive: true, glyph: .delete) { askDelete(ids) }
    }

    @ViewBuilder private var inspector: some View {
        if library.selection.count > 1 {
            EmptyState(glyph: .cards, title: "\(library.selection.count) ausgewählt") {
                MenuButton(selected: true, radius: 15) { actions(selected) } label: { Text("Aktionen").font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).frame(height: 30) }
            }
        } else if let id = library.selection.first, let card = library.card(id) {
            VStack(spacing: 0) {
                HStack { Switcher(options: Detail.allCases.map { ($0, $0.rawValue) }, selection: $detail); Spacer() }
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

/// Eine Zeile der Liste. Bekommt die Sammlung direkt, weil AppKit Zeilen zeitweise ohne Environment aufbaut.
private struct CardLine: View {
    let library: Library
    let id: Int64
    let showsDeck: Bool
    var body: some View {
        let _ = library.revision
        if let card = library.card(id), let note = library.note(card.noteID) {
            HStack(spacing: 8) {
                if card.flags & 7 > 0 { Icon(.flag, size: 13, filled: true).foregroundStyle(Theme.flags[Int(card.flags & 7)]) }
                Text(CardText.title(note)).font(.system(size: 13)).lineLimit(1).opacity(card.queue < 0 ? 0.55 : 1)
                Spacer(minLength: 8)
                if showsDeck { Text(library.deck(card.deckID)?.name ?? "").foregroundStyle(.secondary).frame(width: 120, alignment: .leading) }
                Text(due(card)).foregroundStyle(.secondary).fixedSize().frame(minWidth: showsDeck ? 76 : 0, alignment: .trailing)
            }
            .font(.system(size: 12.5)).lineLimit(1)
            .accessibilityElement(children: .combine)
        }
    }
    private func due(_ card: Anki_Cards_Card) -> String {
        if card.queue == -1 { return "Ausgesetzt" }
        if card.queue < -1 { return "Morgen" }
        if card.ctype == 0 { return "Neu" }
        if card.queue == 1 { return "Heute" }
        guard let timing = try? library.client.schedTimingToday() else { return "" }
        let days = Int(card.originalDeckID != 0 ? card.originalDue : card.due) - Int(timing.daysElapsed)
        if days <= 0 { return "Heute" }
        if days == 1 { return "Morgen" }
        let date = Calendar.current.date(byAdding: .day, value: days, to: .now)!
        return date.formatted(days < 300 ? .dateTime.day().month(.abbreviated) : .dateTime.month(.abbreviated).year())
    }
}

enum CardText {
    static func title(_ note: Anki_Notes_Note) -> String {
        let text = (note.fields.first { !$0.plain.isEmpty } ?? "").plain
            .replacingOccurrences(of: #"\{\{c\d+::(.*?)(::.*?)?\}\}"#, with: "$1", options: .regularExpression)
            .readableMath
        return text.isEmpty ? "Bild" : text
    }
}

extension String {
    /// Macht einfache Formeln in einer Textzeile lesbar.
    var readableMath: String {
        guard contains("\\") else { return self }
        var text = replacingOccurrences(of: #"\\[dt]?frac\{([^{}]*)\}\{([^{}]*)\}"#, with: "$1/$2", options: .regularExpression)
            .replacingOccurrences(of: #"\\(displaystyle|left|right|[\(\)\[\]!])"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\\[,;: ]"#, with: " ", options: .regularExpression)
        for (name, sign) in ["int": "∫", "sum": "∑", "infty": "∞", "pi": "π", "alpha": "α", "beta": "β", "sigma": "σ", "mu": "μ", "lambda": "λ", "cdot": "·", "times": "×", "leq": "≤", "geq": "≥", "neq": "≠", "approx": "≈", "to": "→", "sqrt": "√"] {
            text = text.replacingOccurrences(of: "\\\\\(name)(?![a-zA-Z])", with: sign, options: .regularExpression)
        }
        return text.replacingOccurrences(of: #"\\([a-zA-Z]+)"#, with: "$1", options: .regularExpression).replacingOccurrences(of: #"[{}]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #" {2,}"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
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
                        line("Stapel", stats.deck.replacingOccurrences(of: "::", with: " / "))
                        line("Typ", stats.notetype)
                        line("Erstellt", date(stats.added))
                        line("Wiederholungen", stats.reviews.formatted())
                        line("Fehler", stats.lapses.formatted())
                        if stats.interval > 0 { line("Intervall", "\(stats.interval) Tage") }
                        if stats.hasMemoryState {
                            line("Stabilität", "\(Int(stats.memoryState.stability.rounded())) Tage")
                            line("Schwierigkeit", Double((stats.memoryState.difficulty - 1) / 9).formatted(.percent.precision(.fractionLength(0))))
                        }
                        if stats.hasFsrsRetrievability { line("Abrufbarkeit", Double(stats.fsrsRetrievability).formatted(.percent.precision(.fractionLength(0)))) }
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
