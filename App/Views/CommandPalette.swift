import SwiftUI

struct CommandPalette: View {
    @Environment(Library.self) private var library
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool

    private struct Command: Identifiable { let id: String; let title: String; let glyph: Glyph; let run: @MainActor () -> Void }

    private var commands: [Command] {
        var all: [Command] = [
            .init(id: "add", title: "Neue Karte", glyph: .edit) { library.sheet = .addNote(deck: library.currentDeckID) },
            .init(id: "deck", title: "Neuer Stapel", glyph: .cards) { library.sheet = .newDeck(parent: nil) },
            .init(id: "occlusion", title: "Bild abdecken", glyph: .picture) { library.sheet = .occlusion(deck: library.currentDeckID) },
            .init(id: "import", title: "Importieren", glyph: .inbox) { library.pickImport() },
            .init(id: "export", title: "Exportieren", glyph: .box) { library.sheet = .export(deck: library.currentDeckID) },
            .init(id: "agent", title: "Agent", glyph: .agent) { library.showAgent = true },
            .init(id: "types", title: "Notiztypen", glyph: .noteTypes) { library.sheet = .noteTypes },
            .init(id: "today", title: "Heute", glyph: .today) { library.route = .today },
            .init(id: "cards", title: "Alle Karten", glyph: .cards) { library.route = .cards },
            .init(id: "stats", title: "Statistik", glyph: .stats) { library.route = .stats },
        ]
        if !library.undoLabel.isEmpty { all.append(.init(id: "undo", title: "Widerrufen: \(library.undoLabel)", glyph: .history) { library.undo() }) }
        for deck in library.flatDecks {
            let name = deck.path.replacingOccurrences(of: "::", with: " / ")
            if deck.ready > 0 { all.append(.init(id: "study\(deck.id)", title: "\(name) lernen", glyph: .flash) { library.study(deck.id) }) }
            all.append(.init(id: "open\(deck.id)", title: name, glyph: .deck) { library.route = .deck(deck.id) })
        }
        let words = query.lowercased().split(separator: " ")
        return Array(all.filter { command in words.allSatisfy { command.title.lowercased().contains($0) } }.prefix(9))
    }

    var body: some View {
        let items = commands
        ZStack(alignment: .top) {
            Color.black.opacity(0.18).ignoresSafeArea().onTapGesture { close() }
            VStack(spacing: 0) {
                TextField("Stapel oder Befehl", text: $query)
                    .textFieldStyle(.plain).font(.title3).padding(.horizontal, 18).frame(height: 52)
                    .focused($focused)
                    .onSubmit { items[safe: index].map(run) }
                    .onKeyPress(.downArrow) { index = min(index + 1, items.count - 1); return .handled }
                    .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                    .onKeyPress(.escape) { close(); return .handled }
                if !items.isEmpty {
                    Divider()
                    VStack(spacing: 2) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                            Button { run(item) } label: {
                                HStack(spacing: 12) { Icon(item.glyph); Text(item.title).lineLimit(1); Spacer() }
                                    .padding(.horizontal, 12).frame(height: 36)
                                    .background(i == index ? Theme.accent.opacity(0.15) : .clear, in: .rect(cornerRadius: 8)).contentShape(.rect)
                            }
                            .buttonStyle(.plain).onHover { if $0 { index = i } }
                        }
                    }
                    .padding(6)
                }
            }
            .frame(width: 540)
            .background(.regularMaterial, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line))
            .shadow(color: .black.opacity(0.22), radius: 30, y: 12)
            .padding(.top, 90)
        }
        .onAppear { focused = true }
        .onChange(of: query) { index = 0 }
    }
    private func run(_ command: Command) { close(); library.session?.end(); command.run() }
    private func close() { library.showPalette = false }
}
