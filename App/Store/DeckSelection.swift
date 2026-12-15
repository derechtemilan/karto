import AnkiCore
import Foundation

/// Mehrere Stapel auf einmal bearbeiten. Die Auswahl entsteht in der Seitenleiste mit Umschalt- oder Befehlstaste.
extension Library {
    /// Markiert alles zwischen der letzten und dieser Zeile.
    func mark(to id: Int64, in rows: [Int64]) {
        let start = markAnchor.flatMap { rows.contains($0) ? $0 : nil } ?? currentDeckID.flatMap { rows.contains($0) ? $0 : nil } ?? id
        guard let a = rows.firstIndex(of: start), let b = rows.firstIndex(of: id) else { return }
        markAnchor = start
        marked = Set(rows[min(a, b)...max(a, b)])
    }
    /// Nimmt eine einzelne Zeile dazu oder wieder heraus. Der offene Stapel gehört von Anfang an dazu.
    func toggleMark(_ id: Int64, in rows: [Int64]) {
        if !marked.isSubset(of: rows) { marked = [] }
        if marked.isEmpty, let current = currentDeckID, current != id, rows.contains(current) { marked = [current] }
        if marked.remove(id) == nil { marked.insert(id) }
        markAnchor = id
    }
    func clearMarks() { marked = []; markAnchor = nil }

    /// Die markierten Stapel in der Reihenfolge der Liste.
    var markedDecks: [Deck] { (flatDecks + flatArchive).filter { marked.contains($0.id) } }
    /// Ohne Kapitel, deren Oberstapel auch markiert ist. Sie gehen mit ihm mit.
    static func tops(_ decks: [Deck]) -> [Deck] { decks.filter { deck in !decks.contains { deck.path.hasPrefix($0.path + "::") } } }

    /// Alles in einem Schritt für „Rückgängig“. Nach jedem Teil wird zusammengefasst, weil Anki nur die letzten 30 Schritte behält.
    private func together(_ name: String, _ decks: [Deck], _ work: (Deck) throws -> Void) {
        var label = Anki_Generic_String(); label.val = name
        do {
            let entry = try client.addCustomUndoEntry(label)
            for deck in decks {
                try work(deck)
                if errorMessage != nil { break }
                _ = try client.mergeUndoEntries(entry)
            }
            reload()
            if errorMessage == nil { toast = name }
        } catch { reload(); errorMessage = error.localizedDescription }
        clearMarks()
    }

    func moveDecks(_ decks: [Deck], under parent: Int64) {
        let tops = Self.tops(decks), target = deck(parent)?.path
        guard !tops.contains(where: { $0.id == parent || target?.hasPrefix($0.path + "::") == true }) else { toast = L("Ein Stapel passt nicht in sich selbst"); return }
        let done: Void? = perform(tops.count == 1 ? nil : L("\(tops.count) Stapel verschoben"), { var r = Anki_Decks_ReparentDecksRequest(); r.deckIds = tops.map(\.id); r.newParent = parent; _ = try $0.reparentDecks(r) })
        if done != nil { clearMarks() }
    }
    func deleteDecks(_ decks: [Deck]) {
        let tops = Self.tops(decks)
        let done: Void? = perform(L("\(tops.count) Stapel gelöscht"), { var r = Anki_Decks_DeckIds(); r.dids = tops.map(\.id); _ = try $0.removeDecks(r) })
        if done != nil { clearMarks() }
    }
    func archiveDecks(_ decks: [Deck]) {
        let tops = Self.tops(decks.filter { !$0.filtered })
        together(L("\(tops.count) Stapel archiviert"), tops) { if let deck = deck($0.id) { archive(deck) } }
    }
    func unarchiveDecks(_ decks: [Deck]) {
        together(L("\(decks.count) Stapel wiederhergestellt"), decks) { if let deck = deck($0.id) { unarchive(deck) } }
    }
    func setPreset(_ preset: Int64, name: String, for decks: [Deck]) {
        together(L("\(name) für \(decks.count) Stapel"), decks.filter { !$0.filtered }) { deck in
            var key = DeckID(); key.did = deck.id
            var item = try client.getDeck(key)
            guard case .normal(var normal)? = item.kind, normal.configID != preset else { return }
            normal.configID = preset; item.kind = .normal(normal)
            _ = try client.updateDeck(item)
        }
    }
    private func presetID(of deck: Int64) -> Int64? {
        var key = DeckID(); key.did = deck
        guard case .normal(let normal)? = (try? client.getDeck(key))?.kind else { return nil }
        return normal.configID
    }

    /// Menü für mehrere Stapel. Die Zahl davor sagt, wie viele die Aktion betrifft.
    @MenuBuilder func menuForMarked() -> [MenuEntry] {
        let all = markedDecks
        if all.allSatisfy(isArchived) {
            MenuEntry.item(L("\(all.count) wiederherstellen"), keys: "W", glyph: .undo) { self.unarchiveDecks(all) }
        } else {
            let normal = all.filter { !$0.filtered }
            MenuEntry.item(L("\(all.count) verschieben"), keys: "V", glyph: .move) {
                Menus.shared.chooseDeck(all: L("Oberste Ebene")) { self.moveDecks(all, under: $0) }
            }
            if let first = normal.first, let data = try? presets(for: first.id) {
                let used = Set(normal.map { presetID(of: $0.id) })
                MenuEntry.menu(L("Profil für \(normal.count) festlegen"), glyph: .settings) {
                    for preset in data.allConfig.map(\.config).sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
                        MenuEntry.item(preset.name, checked: used == [preset.id]) { self.setPreset(preset.id, name: preset.name, for: normal) }
                    }
                }
            }
            MenuEntry.divider
            MenuEntry.item(L("\(normal.count) archivieren"), keys: "A", enabled: !normal.isEmpty, glyph: .archive) { self.archiveDecks(normal) }
        }
        MenuEntry.item(L("\(all.count) löschen"), keys: "⌫", destructive: true, glyph: .delete) {
            let cards = Self.tops(all).reduce(0) { $0 + $1.total }
            self.confirmation = .init(title: L("\(all.count) Stapel löschen?"), detail: L("\(cards.asCards) \(cards == 1 ? L("wird") : L("werden")) mit gelöscht. Mit ⌘Z lässt sich das widerrufen."), button: L("Löschen")) { self.deleteDecks(all) }
        }
    }
}
