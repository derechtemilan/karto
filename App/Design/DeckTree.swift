import SwiftUI

/// Stapelauswahl zum Aufklappen und Suchen. Bleibt auch bei Hunderten Stapeln übersichtlich.
struct DeckTreePanel: View {
    @Environment(Library.self) private var library
    let request: Menus.DeckRequest
    let limit: CGFloat
    @State private var open = Set<Int64>()
    @State private var query = ""
    @State private var row = 0
    /// Nur Pfeiltasten scrollen mit. Beim Überfahren mit der Maus bleibt die Liste stehen.
    @State private var jump: Int64?
    @FocusState private var focused: Bool

    private struct Line: Identifiable { let id: Int64; let name: String; var detail = ""; var level = 0; var deck: Deck? }

    private var lines: [Line] {
        let words = query.lowercased().split(separator: " ")
        if !words.isEmpty {
            let hits = library.flatDecks.filter { deck in !deck.filtered && words.allSatisfy { deck.path.lowercased().contains($0) } }
            // Treffer im eigenen Namen zuerst, danach solche, die nur im Pfad stehen.
            return hits.sorted { a, b in rank(a, words) < rank(b, words) }.map { .init(id: $0.id, name: $0.name, detail: $0.path.components(separatedBy: "::").dropLast().joined(separator: " / ")) }
        }
        func walk(_ decks: [Deck]) -> [Line] { decks.filter { !$0.filtered }.flatMap { [Line(id: $0.id, name: $0.name, level: $0.level - 1, deck: $0)] + (open.contains($0.id) ? walk($0.children ?? []) : []) } }
        return (request.all.map { [Line(id: 0, name: $0)] } ?? []) + walk(library.decks)
    }
    private func rank(_ deck: Deck, _ words: [Substring]) -> Int { words.allSatisfy { deck.name.lowercased().contains($0) } ? 0 : 1 }

    var body: some View {
        let lines = lines
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Icon(.search, size: 15).foregroundStyle(.secondary)
                TextField("Stapel suchen", text: $query).textFieldStyle(.plain).font(.system(size: 13.5)).focused($focused)
                    .onSubmit { if let line = lines[safe: row] { pick(line.id) } }
                    .onKeyPress(.downArrow) { row = min(row + 1, lines.count - 1); jump = lines[safe: row]?.id; return .handled }
                    .onKeyPress(.upArrow) { row = max(row - 1, 0); jump = lines[safe: row]?.id; return .handled }
                    .onKeyPress(.rightArrow) { fold(lines, true) }
                    .onKeyPress(.leftArrow) { fold(lines, false) }
            }
            .padding(.horizontal, 14).frame(height: 42)
            Color.primary.opacity(0.1).frame(height: 1)
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(lines.enumerated()), id: \.element.id) { i, line in view(i, line) }
                        if lines.isEmpty { Text("Kein Stapel gefunden").font(.system(size: 13)).foregroundStyle(.secondary).frame(height: 44) }
                    }
                    .padding(5)
                }
                // Feste Höhe, damit beim Aufklappen und Suchen nichts unter dem Zeiger wegspringt.
                .frame(height: min(CGFloat(library.flatDecks.count + (request.all == nil ? 0 : 1)) * 32 + 10, min(380, limit - 60)))
                .onChange(of: jump) { if let jump { scroll.scrollTo(jump); self.jump = nil } }
                .onAppear { start(); scroll.scrollTo(request.selected, anchor: .center) }
            }
        }
        .frame(width: 320)
        .background(Theme.menu).clipShape(.rect(cornerRadius: 15)).overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
        .onChange(of: query) { row = 0 }
        // Erst wenn das Fenster sichtbar ist, nimmt das Suchfeld den Fokus an.
        .task { try? await Task.sleep(for: .milliseconds(60)); focused = true }
    }

    private func view(_ i: Int, _ line: Line) -> some View {
        HStack(spacing: 0) {
            Button { if let deck = line.deck { toggle(deck.id) } } label: {
                Icon(.right, size: 15).foregroundStyle(.secondary).rotationEffect(.degrees(open.contains(line.id) ? 90 : 0)).frame(width: 22, height: 32).contentShape(.rect)
            }
            .buttonStyle(.plain).opacity(line.deck?.children == nil ? 0 : 1).disabled(line.deck?.children == nil).accessibilityLabel(open.contains(line.id) ? "Zuklappen" : "Aufklappen")
            Button { pick(line.id) } label: {
                HStack(spacing: 8) {
                    Text(line.name).font(.system(size: 13)).lineLimit(1).layoutPriority(1)
                    if !line.detail.isEmpty { Text(line.detail).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head) }
                    Spacer(minLength: 4)
                    if line.id == request.selected { Icon(.check, size: 15) }
                }
                .frame(height: 32).contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, CGFloat(line.level) * 14).padding(.trailing, 10)
        .background(row == i ? Color.primary.opacity(0.09) : .clear, in: .rect(cornerRadius: 10))
        .onHover { if $0 { row = i } }
        .tipIf(line.name.count > 30 ? line.name : "")
    }

    private func start() {
        if let path = library.deck(request.selected)?.path { open = Set(library.flatDecks.filter { path.hasPrefix($0.path + "::") }.map(\.id)) }
        row = lines.firstIndex { $0.id == request.selected } ?? 0
    }
    private func toggle(_ id: Int64) { if open.remove(id) == nil { open.insert(id) } }
    private func fold(_ lines: [Line], _ unfold: Bool) -> KeyPress.Result {
        guard query.isEmpty, let deck = lines[safe: row]?.deck, deck.children != nil else { return .ignored }
        if unfold { open.insert(deck.id) } else { open.remove(deck.id) }
        return .handled
    }
    private func pick(_ id: Int64) { Menus.shared.close(); request.pick(id) }
}
