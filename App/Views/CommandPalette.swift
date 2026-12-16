import SwiftUI

struct CommandPalette: View {
    @Environment(Library.self) private var library
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool

    private struct Command: Identifiable { let id: String; let title: String; let glyph: Glyph; let run: @MainActor () -> Void }

    private var commands: [Command] {
        var all: [Command] = [
            .init(id: "add", title: L("Neue Karte"), glyph: .add) { library.compose(in: library.currentDeckID) },
            .init(id: "deck", title: L("Neuer Stapel"), glyph: .newDeck) { library.sheet = .newDeck(parent: nil) },
            .init(id: "occlusion", title: L("Bild abdecken"), glyph: .picture) { library.sheet = .occlusion(deck: library.currentDeckID) },
            .init(id: "import", title: L("Importieren"), glyph: .importFile) { library.pickImport() },
            .init(id: "export", title: L("Exportieren"), glyph: .exportFile) { library.sheet = .export(deck: library.currentDeckID) },
            .init(id: "agent", title: L("Agent"), glyph: .chat) { library.showAgent = true },
            .init(id: "types", title: L("Notiztypen"), glyph: .noteTypes) { library.sheet = .noteTypes() },
            .init(id: "today", title: L("Heute"), glyph: .today) { library.go(.today) },
            .init(id: "cards", title: L("Alle Karten"), glyph: .cards) { library.go(.cards) },
            .init(id: "stats", title: L("Analyse"), glyph: .stats) { library.go(.stats) },
            .init(id: "settings", title: L("Einstellungen"), glyph: .settings) { library.go(.settings) },
        ]
        if !library.undoLabel.isEmpty { all.append(.init(id: "undo", title: L("Widerrufen: \(library.undoLabel)"), glyph: .undo) { library.undo() }) }
        for deck in library.flatDecks {
            let name = deck.path.replacingOccurrences(of: "::", with: " / ")
            if deck.ready > 0 { all.append(.init(id: "study\(deck.id)", title: L("\(name) lernen"), glyph: .flash) { library.study(deck.id) }) }
            all.append(.init(id: "open\(deck.id)", title: name, glyph: .deck) { library.open(deck) })
        }
        let words = query.lowercased().split(separator: " ")
        return Array(all.filter { command in words.allSatisfy { command.title.lowercased().contains($0) } }.prefix(9))
    }

    var body: some View {
        let items = commands
        ZStack(alignment: .top) {
            Color.black.opacity(0.22).ignoresSafeArea().onTapGesture { close() }
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                Icon(.search, size: 18).foregroundStyle(.secondary)
                TextField("Stapel oder Befehl", text: $query)
                    .textFieldStyle(.plain).font(.system(size: 16))
                    .focused($focused)
                    .onSubmit { items[safe: index].map(run) }
                    .onKeyPress(.downArrow) { index = min(index + 1, items.count - 1); return .handled }
                    .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                    .onKeyPress(.escape) { close(); return .handled }
                }
                .padding(.horizontal, 18).frame(height: 52)
                if !items.isEmpty {
                    Hairline()
                    VStack(spacing: 2) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                            Button { run(item) } label: {
                                HStack(spacing: 12) { Icon(item.glyph).foregroundStyle(.secondary); Text(item.title).font(.system(size: 13.5)).lineLimit(1); Spacer() }
                                    .padding(.horizontal, 12).frame(height: 36)
                                    .background(Theme.wash(selected: i == index), in: .rect(cornerRadius: 8)).contentShape(.rect)
                            }
                            .buttonStyle(.plain).onHover { if $0 { index = i } }
                        }
                    }
                    .padding(6)
                }
            }
            .frame(width: 540)
            .background(Theme.surface, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line))
            .shadow(color: .black.opacity(0.22), radius: 30, y: 12)
            .padding(.top, 90)
        }
        .onAppear { focused = true }
        .onChange(of: query) { index = 0 }
    }
    private func run(_ command: Command) { close(); command.run() }
    private func close() { library.showPalette = false }
}
