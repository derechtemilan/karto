import AnkiCore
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
        perform(L("Archiviert")) { client in
            try step(L("Archivieren"), client) {
                if let placeholder {
                    try reparent(placeholder.children ?? [], under: deck.id, client)
                    try removeIfEmpty(placeholder.id, path: placeholder.path, client)
                }
                try rename(deck.id, to: name + "::" + deck.path, client)
                if root == nil {
                    var key = Anki_Generic_String(); key.val = name
                    var config = Anki_Config_SetConfigJsonRequest(); config.key = Self.archiveKey; config.undoable = true
                    config.valueJson = Data(String(try client.getDeckIdByName(key).did).utf8)
                    _ = try client.setConfigJson(config)
                }
            }
        }
    }

    func unarchive(_ deck: Deck) {
        guard let root = archiveRoot, isArchived(deck) else { return }
        let active = Dictionary(flatDecks.map { ($0.path, $0.id) }, uniquingKeysWith: { a, _ in a }), parts = deck.path.components(separatedBy: "::")
        perform(L("Wiederhergestellt")) { client in
            /// Gibt es den Stapel inzwischen wieder, werden beide zusammengelegt.
            @MainActor func bring(_ deck: Deck) throws {
                guard let target = active[originalPath(deck)] else { return try rename(deck.id, to: originalPath(deck), client) }
                let children = deck.children ?? []
                try reparent(children.filter { active[originalPath($0)] == nil }, under: target, client)
                for child in children where active[originalPath(child)] != nil { try bring(child) }
                let cards = try find("deck:" + quoted(deck.path), client)
                if !cards.isEmpty { var r = Anki_Cards_SetDeckRequest(); r.cardIds = cards; r.deckID = target; _ = try client.setDeck(r) }
                try removeIfEmpty(deck.id, path: deck.path, client)
            }
            try step(L("Wiederherstellen"), client) {
                try bring(deck)
                // Leere Oberstapel im Archiv räumt Karto weg, vom tiefsten bis zum Archiv selbst.
                for depth in stride(from: parts.count - 1, through: 1, by: -1) {
                    let path = parts.prefix(depth).joined(separator: "::")
                    guard let parent = path == root.path ? root : flatArchive.first(where: { $0.path == path }) else { continue }
                    try removeIfEmpty(parent.id, path: path, client)
                }
            }
        }
    }

    /// Fasst mehrere Änderungen zu einem Schritt für „Rückgängig“ zusammen.
    private func step(_ name: String, _ client: AnkiCoreBackendClient, _ work: () throws -> Void) throws {
        var label = Anki_Generic_String(); label.val = name
        let entry = try client.addCustomUndoEntry(label)
        try work()
        _ = try client.mergeUndoEntries(entry)
    }
    private func rename(_ id: Int64, to name: String, _ client: AnkiCoreBackendClient) throws {
        var r = Anki_Decks_RenameDeckRequest(); r.deckID = id; r.newName = name; _ = try client.renameDeck(r)
    }
    private func reparent(_ decks: [Deck], under parent: Int64, _ client: AnkiCoreBackendClient) throws {
        guard !decks.isEmpty else { return }
        var r = Anki_Decks_ReparentDecksRequest(); r.deckIds = decks.map(\.id); r.newParent = parent; _ = try client.reparentDecks(r)
    }
    private func find(_ query: String, _ client: AnkiCoreBackendClient) throws -> [Int64] {
        var request = Anki_Search_SearchRequest(); request.search = query
        return try client.searchCards(request).ids
    }
    /// Löscht nur, wenn wirklich weder Karten noch Unterstapel darin liegen.
    private func removeIfEmpty(_ id: Int64, path: String, _ client: AnkiCoreBackendClient) throws {
        guard try find("deck:" + quoted(path), client).isEmpty else { return }
        var names = Anki_Decks_GetDeckNamesRequest(); names.includeFiltered = true
        guard try !client.getDeckNames(names).entries.contains(where: { $0.name.hasPrefix(path + "::") }) else { return }
        var r = Anki_Decks_DeckIds(); r.dids = [id]; _ = try client.removeDecks(r)
    }
}
