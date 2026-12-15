import SwiftUI

/// Archivierte Stapel. Sie zählen nirgends mit, bis man sie wiederherstellt.
struct ArchivePage: View {
    @Environment(Library.self) private var library
    @Binding var path: [Place]

    var body: some View {
        List { DeckRows(decks: library.archive, origins: true) { path.append(.deck($0)) } }
            .navigationTitle("Archiv").navigationBarTitleDisplayMode(.inline)
            // Ist alles wiederhergestellt, gibt es hier nichts mehr zu sehen.
            .onChange(of: library.archive.isEmpty) { _, empty in if empty { path = [] } }
    }
}

/// Archivieren oder Wiederherstellen, für Menüs und Wischgesten.
struct ArchiveButton: View {
    @Environment(Library.self) private var library
    let deck: Deck
    var done: () -> Void = {}

    var body: some View {
        // Auswahlstapel leiht sich Anki nur aus anderen Stapeln, die lassen sich nicht archivieren.
        if !deck.filtered {
            let archived = library.isArchived(deck)
            Button { done(); library.toggleArchive(deck) } label: { Label(archived ? L("Wiederherstellen") : L("Archivieren"), glyph: archived ? .undo : .archive) }
        }
    }
}

extension Library {
    /// Archiviert oder stellt wieder her.
    func toggleArchive(_ deck: Deck) {
        withAnimation { if isArchived(deck) { unarchive(deck) } else { archive(deck) } }
        share()
    }
    /// Stapel, in dem ein archiviertes Kapitel vorher lag.
    func origin(_ deck: Deck) -> String? {
        let parts = originalPath(deck).components(separatedBy: "::").dropLast()
        return parts.isEmpty ? nil : parts.joined(separator: " / ")
    }
}
