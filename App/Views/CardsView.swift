import AnkiCore
import SwiftUI

struct DeckView: View {
    @Environment(Library.self) private var library
    let deckID: Int64
    var body: some View {
        if let deck = library.deck(deckID) {
            CardsView(scope: "deck:" + quoted(deck.path), title: deck.name, deck: deck)
        }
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
    @State private var invalid = false
    @State private var detail: Detail = .preview
    @State private var deleting = false
    @State private var prompt: Prompt?
    @State private var text = ""
    @AppStorage("sort") private var sort = "noteCrt"
    @AppStorage("sortReverse") private var reverse = true
    @AppStorage("detailOpen") private var detailOpen = true

    /// Ab dieser Breite passt die Vorschau neben die Tabelle.
    private static let splitWidth: CGFloat = 610
    @State private var fits = true

    enum Detail: String, CaseIterable { case preview = "Vorschau", edit = "Bearbeiten", info = "Verlauf" }
    enum Prompt: String { case addTag = "Tag hinzufügen", removeTag = "Tag entfernen", due = "Fällig in Tagen" }

    private static let sorts = [("noteCrt", "Erstellt"), ("noteFld", "Vorderseite"), ("cardDue", "Fällig"), ("cardIvl", "Intervall"),
                                ("cardLapses", "Fehler"), ("difficulty", "Schwierigkeit"), ("cardMod", "Geändert")]

    private var fullQuery: String {
        let typed = query.trimmingCharacters(in: .whitespaces)
        return [scope, typed.isEmpty ? "" : "(\(typed))"].filter { !$0.isEmpty }.joined(separator: " ")
    }
    private var selected: [Int64] { Array(library.selection) }

    var body: some View {
        VStack(spacing: 0) {
            if let deck { DeckHeader(deck: deck) }
            if rows.isEmpty && query.isEmpty {
                EmptyState(glyph: .cards, title: "Noch keine Karten") {
                    Button("Neue Karte") { library.sheet = .addNote(deck: deck?.id) }.buttonStyle(PrimaryButtonStyle())
                }
            } else {
                // GeometryReader hält die Mindestbreiten vom Fenster fern. Sonst streiten sie sich mit
                // Seitenleiste und Agent um den Platz, und AppKit bricht die Layout-Schleife mit einem Absturz ab.
                GeometryReader { box in
                    HSplitView {
                        table.frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
                        if detailOpen && box.size.width >= Self.splitWidth {
                            inspector.frame(minWidth: 300, idealWidth: 400, maxWidth: 620, maxHeight: .infinity)
                        }
                    }
                    .frame(width: box.size.width, height: box.size.height)
                }
                .onGeometryChange(for: Bool.self) { $0.size.width >= Self.splitWidth } action: { fits = $0 }
            }
        }
        .navigationTitle(title)
        .navigationSubtitle(rows.count == 1 ? "1 Karte" : "\(rows.count.formatted()) Karten")
        .searchable(text: $query, placement: .toolbar, prompt: "Suchen")
        .toolbar {
            ToolbarItemGroup {
                Menu {
                    Picker("Sortieren", selection: $sort) { ForEach(Self.sorts, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.inline)
                    Toggle("Absteigend", isOn: $reverse)
                    Divider()
                    Menu("Filter") {
                        Button("Neu") { query = "is:new" }; Button("Fällig") { query = "is:due" }
                        Button("Ausgesetzt") { query = "is:suspended" }; Button("Problemkarten") { query = "tag:leech" }
                        Button("Heute gelernt") { query = "rated:1" }; Button("Markiert") { query = "-flag:0" }
                        Button("Alle") { query = "" }
                    }
                } label: { Label("Sortieren", systemImage: "line.3.horizontal.decrease") }
                Button { if detailOpen && fits { detailOpen = false } else { openDetail() } } label: { Label("Details", systemImage: "sidebar.squares.right") }.help("Details")
            }
            StandardToolbar()
        }
        .task(id: [fullQuery, sort, "\(reverse)", "\(library.revision)"]) {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(160)) }
            guard !Task.isCancelled else { return }
            search()
        }
        .onDisappear { library.selection = [] }
        .confirmationDialog("\(selected.count == 1 ? "Notiz" : "\(selected.count) Karten") mit zugehörigen Karten löschen?", isPresented: $deleting) {
            Button("Löschen", role: .destructive) { library.delete(cards: selected) }
        }
        .alert(prompt?.rawValue ?? "", isPresented: .init(get: { prompt != nil }, set: { if !$0 { prompt = nil } }), presenting: prompt) { kind in
            TextField(kind == .due ? "3" : "Tag", text: $text)
            Button("Abbrechen", role: .cancel) {}
            Button("OK") {
                switch kind {
                case .addTag: library.tag(selected, text)
                case .removeTag: library.tag(selected, text, remove: true)
                case .due: library.setDue(selected, days: text)
                }
                text = ""
            }
        }
    }

    /// Macht bei Platzmangel den Agenten zu, damit die Vorschau sichtbar wird.
    private func openDetail() {
        detailOpen = true
        if !fits { library.showAgent = false }
    }

    private func search() {
        do {
            let ids = try library.search(fullQuery, sort: sort, reverse: reverse)
            rows = ids.map(CardRow.init); invalid = false
            library.selection.formIntersection(ids)
            if library.selection.isEmpty, let first = ids.first { library.selection = [first] }
        } catch { invalid = true; rows = [] }
    }

    private var table: some View {
        @Bindable var library = library
        return Table(rows, selection: $library.selection) {
            TableColumn("Vorderseite") { FrontCell(library: library, id: $0.id) }.width(min: 160, ideal: 300)
            if deck == nil || deck?.children != nil { TableColumn("Stapel") { BrowserCell(library: library, id: $0.id, kind: .deck) }.width(min: 70, ideal: 110) }
            TableColumn("Fällig") { BrowserCell(library: library, id: $0.id, kind: .due) }.width(min: 70, ideal: 90)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: false))
        .scrollContentBackground(.hidden)
        .overlay { if rows.isEmpty { EmptyState(glyph: .inbox, title: invalid ? "Suche nicht lesbar" : "Nichts gefunden") } }
        .contextMenu(forSelectionType: Int64.self) { ids in actions(Array(ids)) } primaryAction: { _ in openDetail(); detail = .edit }
        .onDeleteCommand { if !selected.isEmpty { deleting = true } }
    }

    @ViewBuilder private func actions(_ ids: [Int64]) -> some View {
        if !ids.isEmpty {
            Menu("Verschieben") { ForEach(library.flatDecks.filter { !$0.filtered }) { d in Button(d.path.replacingOccurrences(of: "::", with: " / ")) { library.move(ids, to: d.id) } } }
            Menu("Markierung") { ForEach(0..<8) { i in Button(Theme.flagNames[i]) { library.flag(ids, i) } } }
            Button("Tag hinzufügen") { library.selection = Set(ids); prompt = .addTag }
            Button("Tag entfernen") { library.selection = Set(ids); prompt = .removeTag }
            Divider()
            Button("Fälligkeit setzen") { library.selection = Set(ids); prompt = .due }
            Button("Aussetzen") { library.suspend(ids) }
            Button("Fortsetzen") { library.restore(ids) }
            Button("Zurücksetzen") { library.reset(ids) }
            Divider()
            Button("Mit Agent bearbeiten") { library.selection = Set(ids); library.showAgent = true }
            Button("Löschen", role: .destructive) { library.selection = Set(ids); deleting = true }
        }
    }

    @ViewBuilder private var inspector: some View {
        if library.selection.count > 1 {
            EmptyState(glyph: .cards, title: "\(library.selection.count) ausgewählt") {
                Menu("Aktionen") { actions(selected) }.fixedSize()
            }
        } else if let id = library.selection.first, let card = library.card(id) {
            VStack(spacing: 12) {
                Picker("Ansicht", selection: $detail) { ForEach(Detail.allCases, id: \.self) { Text($0.rawValue) } }
                    .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 20).padding(.top, 14)
                switch detail {
                case .preview:
                    if let rendered = try? CardRenderer.render(card: id, library: library) {
                        CardPreview(card: rendered)
                            .background(Theme.surface).clipShape(.rect(cornerRadius: Theme.radius))
                            .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.line))
                            .padding([.horizontal, .bottom], 20)
                    } else { Spacer() }
                case .edit: NoteEditor(noteID: card.noteID)
                case .info: CardInfo(cardID: id)
                }
            }
        } else { Color.clear }
    }
}

private struct DeckHeader: View {
    @Environment(Library.self) private var library
    let deck: Deck
    var body: some View {
        HStack(spacing: 28) {
            figure(deck.new, "Neu", Theme.new); figure(deck.learn, "Lernen", Theme.learn); figure(deck.due, "Fällig", Theme.due)
            Spacer()
            Button { library.sheet = .deckOptions(deck.id) } label: { Icon(.settings).frame(width: 20, height: 32) }
                .buttonStyle(QuietButtonStyle()).help("Optionen").accessibilityLabel("Optionen").disabled(deck.filtered)
            if deck.ready > 0 {
                Button("Lernen") { library.study(deck.id) }.buttonStyle(PrimaryButtonStyle())
            } else {
                Button("Mehr lernen") { library.sheet = .customStudy(deck.id) }.buttonStyle(QuietButtonStyle()).disabled(deck.total == 0)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .overlay(alignment: .bottom) { Divider() }
    }
    private func figure(_ n: Int, _ label: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(n, format: .number).font(.title.weight(.semibold).monospacedDigit())
                .foregroundStyle(n == 0 ? AnyShapeStyle(.tertiary) : AnyShapeStyle(color))
            Text(label).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Zellen bekommen die Sammlung direkt, weil Table sie zeitweise ohne Environment aufbaut.
private struct FrontCell: View {
    let library: Library
    let id: Int64
    var body: some View {
        let _ = library.revision
        if let card = library.card(id), let note = library.note(card.noteID) {
            HStack(spacing: 8) {
                if card.flags & 7 > 0 { Image(systemName: "flag.fill").font(.caption).foregroundStyle(Theme.flags[Int(card.flags & 7)]) }
                Text(CardText.title(note)).lineLimit(1)
                if card.queue == -1 { Image(systemName: "pause.fill").font(.caption2).foregroundStyle(.secondary).accessibilityLabel("Ausgesetzt") }
            }
            .foregroundStyle(card.queue < 0 ? .secondary : .primary)
            .frame(height: 26)
        }
    }
}

enum CardText {
    static func title(_ note: Anki_Notes_Note) -> String {
        let text = (note.fields.first { !$0.plain.isEmpty } ?? "").plain
            .replacingOccurrences(of: #"\{\{c\d+::(.*?)(::.*?)?\}\}"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\\(displaystyle|[\(\)\[\],])"#, with: "", options: .regularExpression)
        return text.isEmpty ? "Bild" : text
    }
}

/// Zellen bekommen die Sammlung direkt, weil Table sie zeitweise ohne Environment aufbaut.
private struct BrowserCell: View {
    let library: Library
    enum Kind { case deck, due }
    let id: Int64, kind: Kind
    var body: some View {
        let _ = library.revision
        Text(value).foregroundStyle(.secondary).lineLimit(1)
    }
    private var value: String {
        guard let card = library.card(id) else { return "" }
        switch kind {
        case .deck: return library.deck(card.deckID)?.name ?? ""
        case .due:
            if card.queue == -1 { return "Ausgesetzt" }
            if card.queue < -1 { return "Morgen" }
            if card.ctype == 0 { return "Neu" }
            if card.queue == 1 { return "Heute" }
            guard let timing = try? library.client.schedTimingToday() else { return "" }
            let days = Int(card.originalDeckID != 0 ? card.originalDue : card.due) - Int(timing.daysElapsed)
            if days <= 0 { return "Heute" }
            return Calendar.current.date(byAdding: .day, value: days, to: .now)!.formatted(.dateTime.day().month(.abbreviated).year(.twoDigits))
        }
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
                        Divider()
                        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 9) {
                            ForEach(Array(stats.revlog.enumerated()), id: \.offset) { _, entry in
                                GridRow {
                                    Text(date(entry.time)).foregroundStyle(.secondary)
                                    Text(["Manuell", "Nochmal", "Schwer", "Gut", "Einfach"][safe: Int(entry.buttonChosen)] ?? "")
                                        .foregroundStyle(entry.buttonChosen == 1 ? Theme.learn : .primary)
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
