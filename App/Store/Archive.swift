import Foundation

/// Archivierte Stapel liegen unter einem eigenen Anki-Stapel. Karten und Lernstand bleiben, wie sie sind,
/// nur zählt der Stapel nirgends mehr mit. Auch Anki selbst zeigt ihn dann unter „Archiv“.
extension Library {
    nonisolated static let archiveKey = "kartoArchive"

    func isArchived(_ deck: Deck) -> Bool { archiveRoot.map { deck.path.hasPrefix($0.path + "::") } ?? false }
    /// Suche, die alles außer dem Archiv meint.
    var activeScope: String { archive.isEmpty ? "" : archiveRoot.map { "-deck:" + quoted($0.path) } ?? "" }
    /// Pfad, unter dem der Stapel vor dem Archivieren lag.
    func originalPath(_ deck: Deck) -> String { archiveRoot.map { String(deck.path.dropFirst($0.path.count + 2)) } ?? deck.path }

    /// Die archivierten Stapel selbst, ohne Oberstapel, die nur den Pfad halten.
    static func archived(in root: Deck?, active: [Deck]) -> [Deck] {
        guard let root else { return [] }
        let paths = Set(active.map(\.path))
        func walk(_ deck: Deck) -> [Deck] {
            guard paths.contains(String(deck.path.dropFirst(root.path.count + 2))) else { return [deck] }
            return (own(deck) > 0 ? [deck] : []) + (deck.children ?? []).flatMap(walk)
        }
        return (root.children ?? []).flatMap(walk)
    }
    private static func own(_ deck: Deck) -> Int { deck.total - (deck.children ?? []).reduce(0) { $0 + $1.total } }

    func archive(_ deck: Deck) {
        guard !deck.filtered, !isArchived(deck) else { return }
        let root = archiveRoot
        // Kapitel, die schon vorher einzeln archiviert wurden, kommen wieder zu ihrem Stapel.
        let placeholder = root.flatMap { root in flatArchive.first { $0.path == root.path + "::" + deck.path } }.flatMap { Self.own($0) == 0 ? $0 : nil }
        var name = root?.path ?? L("Archiv"), n = 2
        while root == nil, flatDecks.contains(where: { $0.path.lowercased() == name.lowercased() }) { name = L("Archiv \(n)"); n += 1 }
        change(L("Archiviert")) { core in
            try step(L("Archivieren"), core) {
                if let placeholder {
                    try reparent(placeholder.children ?? [], under: deck.id, core)
                    try removeIfEmpty(placeholder.id, path: placeholder.path, core)
                }
                try core.renameDeck(deck.id, to: name + "::" + deck.path)
                if root == nil { try core.setValue(Self.archiveKey, Data(String(try core.deckID(path: name)).utf8), undoable: true) }
            }
        }
    }

    func unarchive(_ deck: Deck) {
        guard let root = archiveRoot, isArchived(deck) else { return }
        let active = Dictionary(flatDecks.map { ($0.path, $0.id) }, uniquingKeysWith: { a, _ in a }), parts = deck.path.components(separatedBy: "::")
        change(L("Wiederhergestellt")) { core in
            /// Gibt es den Stapel inzwischen wieder, werden beide zusammengelegt.
            @MainActor func bring(_ deck: Deck) throws {
                guard let target = active[originalPath(deck)] else { return try core.renameDeck(deck.id, to: originalPath(deck)) }
                let children = deck.children ?? []
                try reparent(children.filter { active[originalPath($0)] == nil }, under: target, core)
                for child in children where active[originalPath(child)] != nil { try bring(child) }
                let cards = try core.search("deck:" + quoted(deck.path), sort: nil, reverse: false)
                if !cards.isEmpty { try core.move(cards: cards, to: target) }
                try removeIfEmpty(deck.id, path: deck.path, core)
            }
            try step(L("Wiederherstellen"), core) {
                try bring(deck)
                // Leere Oberstapel im Archiv räumt Karto weg, vom tiefsten bis zum Archiv selbst.
                for depth in stride(from: parts.count - 1, through: 1, by: -1) {
                    let path = parts.prefix(depth).joined(separator: "::")
                    guard let parent = path == root.path ? root : flatArchive.first(where: { $0.path == path }) else { continue }
                    try removeIfEmpty(parent.id, path: path, core)
                }
            }
        }
    }

    /// Fasst mehrere Änderungen zu einem Schritt für „Rückgängig“ zusammen.
    private func step(_ name: String, _ core: any LearningCore, _ work: () throws -> Void) throws {
        let step = try core.beginStep(name)
        try work()
        try core.mergeStep(step)
    }
    private func reparent(_ decks: [Deck], under parent: Int64, _ core: any LearningCore) throws {
        if !decks.isEmpty { try core.moveDecks(decks.map(\.id), under: parent) }
    }
    /// Löscht nur, wenn wirklich weder Karten noch Unterstapel darin liegen.
    private func removeIfEmpty(_ id: Int64, path: String, _ core: any LearningCore) throws {
        guard try core.search("deck:" + quoted(path), sort: nil, reverse: false).isEmpty, try !core.deckPaths().contains(where: { $0.hasPrefix(path + "::") }) else { return }
        try core.removeDecks([id])
    }
}
