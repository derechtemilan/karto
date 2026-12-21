import Foundation

struct PipMove: Codable, Identifiable {
    let id: String
    let number: Int64
    let title: String
    let from: String
    var to = ""
    var mergeCards: [Int64]?
    var isDeck: Bool { id.hasPrefix("d") }
}

/// Nur vollständige, unformatierte Antworten einfacher Karten vorschlagen.
/// Die Frage, Tags, Medien und der Lernstand gehören weiterhin dem Nutzer.
struct PipAnswer: Codable, Identifiable {
    let id: Int64
    let note: Int64
    let deck: Int64
    let question: String
    let previous: String
    var replacement = ""

    static func plain(_ text: String) -> Bool {
        !text.isEmpty && text == text.plain && !text.contains("<") && !text.contains("&")
            && !text.lowercased().contains("[sound:") && !text.contains("{{")
    }

    @MainActor func update(_ library: Library, scope: PipScope) throws -> Changeset.Update {
        guard let card = library.card(id), card.noteID == note, card.deckID == deck,
              card.homeDeckID == 0, scope.paths[deck] != nil,
              let original = library.note(note), original.fields == [question, previous],
              original.typeID == library.simpleNoteTypeForPip?.id,
              Self.plain(replacement), try library.core.cards(of: [note]) == [id] else {
            throw AgentError.failed(L("Die Karte wurde inzwischen geändert. Bitte erneut prüfen."))
        }
        return .init(note_id: String(note), fields: [question, replacement], tags: original.tags)
    }
}

/// Nur der nächste aktivierte Regelbereich. Unterstapel mit eigener Regel sind eigenständig.
@MainActor struct PipScope {
    let root: Deck
    let paths: [Int64: String]
    let blocked: Set<String>
    let children: Bool

    init(root focus: Deck, library: Library) {
        let rule = library.pip.rule(focus.id)
        let base = library.deck(rule.owner) ?? focus
        root = base
        children = rule.value.children
        let permitted = library.flatDecks.filter { !$0.filtered && library.pip.rule($0.id).owner == base.id }
        let paths = Dictionary(uniqueKeysWithValues: permitted.map { ($0.id, $0.path) })
        self.paths = paths
        blocked = Set((library.flatDecks + library.flatArchive).filter { paths[$0.id] == nil }.map { $0.path.lowercased() })
    }

    func allows(_ path: String) -> Bool {
        guard paths[root.id] != nil else { return false }
        if paths.values.contains(path) { return true }
        guard children, path.hasPrefix(root.path + "::") else { return false }
        var parent = root.path
        let parts = path.dropFirst(parent.count + 2).components(separatedBy: "::")
        for part in parts {
            guard !part.isEmpty, part.count < 100, ![".", ".."].contains(part),
                  part.trimmingCharacters(in: .whitespacesAndNewlines) == part,
                  part.rangeOfCharacter(from: CharacterSet(charactersIn: ":/<>\\").union(.controlCharacters)) == nil else { return false }
            parent += "::" + part
            guard !blocked.contains(parent.lowercased()),
                  !paths.values.contains(where: { $0.lowercased() == parent.lowercased() && $0 != parent }) else { return false }
        }
        return parts.count <= 12
    }

    func canMove(_ path: String) -> Bool {
        path != root.path && !blocked.contains(where: { $0.hasPrefix(path.lowercased() + "::") })
    }

    /// „06 - Analysis of Variance“, „06 Analysis of Variance“ und „Analysis of Variance“
    /// gehören zusammen. Unterschiedliche Kapitelnummern bleiben getrennt.
    private static func chapter(_ path: String) -> (title: String, number: Int?, separator: Bool) {
        let name = path.components(separatedBy: "::").last ?? path
        let digits = name.prefix(while: \.isNumber)
        let rest = name.dropFirst(digits.count)
        let delimiters = " .-–—_"
        let numbered = !digits.isEmpty && rest.first.map(delimiters.contains) == true
        let prefix = numbered ? String(rest.prefix(while: delimiters.contains)) : ""
        let title = numbered ? String(rest.dropFirst(prefix.count)) : name
        return (title.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " "),
                numbered ? Int(digits) : nil, prefix.contains(where: { "-–—".contains($0) }))
    }

    func preferredChapter(_ path: String, pending: Set<String> = []) -> String {
        let parts = path.components(separatedBy: "::")
        guard parts.count > 1, path != root.path else { return path }
        let source = Self.chapter(path)
        guard !source.title.isEmpty else { return path }
        let candidates = Set(paths.values).union(pending).filter { candidate in
            candidate.components(separatedBy: "::").dropLast() == parts.dropLast()
                && Self.chapter(candidate).title == source.title
        }
        let numbers = Set(candidates.compactMap { Self.chapter($0).number })
        if source.number == nil && numbers.count > 1 { return path }
        let matching = candidates.filter { candidate in
            let n = Self.chapter(candidate).number
            return source.number == nil || n == source.number || (n == nil && numbers.isEmpty)
        }
        func score(_ name: String) -> Int {
            let item = Self.chapter(name)
            return (paths.values.contains(name) ? 4 : 0) + (item.number != nil ? 2 : 0) + (item.separator ? 1 : 0)
        }
        return matching.sorted { score($0) == score($1) ? $0 < $1 : score($0) > score($1) }.first ?? path
    }

    /// Nur eigenständige Blattstapel ohne eigene Daten dürfen ins Archiv.
    private func canArchive(_ source: Deck, library: Library, accepting: Set<UUID> = []) -> Bool {
        let id = source.id
        guard paths[id] == source.path, canMove(source.path), source.children?.isEmpty != false,
              library.exam(for: id) == nil, library.pip.state.rules[id] == nil,
              library.pip.state.folders[id] == nil, !library.shelf.files.contains(where: { $0.deck == id }),
              !library.pip.state.jobs.contains(where: { $0.file.deck == id }) else { return false }
        for proposal in library.pip.state.proposals where !accepting.contains(proposal.id) {
            func inside(_ path: String) -> Bool { path == source.path || path.hasPrefix(source.path + "::") }
            if proposal.deck == id || proposal.cards.contains(where: { inside($0.deck) }) ||
                (proposal.moves ?? []).contains(where: { inside($0.from) || inside($0.to) }) { return false }
        }
        if let archive = library.archiveRoot,
           library.flatArchive.contains(where: { $0.path.lowercased() == (archive.path + "::" + source.path).lowercased() }) { return false }
        return true
    }

    func emptiedSources(_ moves: [PipMove], accepting: Set<UUID>, library: Library) -> [Deck] {
        let outgoing = Dictionary(grouping: moves.filter { !$0.isDeck }, by: \.from)
        guard !outgoing.isEmpty else { return [] }
        return library.flatDecks.filter { source in
            guard let cards = outgoing[source.path], cards.count == source.total,
                  canArchive(source, library: library, accepting: accepting) else { return false }
            return !moves.contains { $0.to == source.path || $0.to.hasPrefix(source.path + "::") }
        }
    }

    func emptyChapters(in library: Library) -> [Deck] {
        library.flatDecks.filter { $0.total == 0 && canArchive($0, library: library) }
    }

    func merge(_ id: Int64, into target: String, library: Library, accepting: Set<UUID> = []) -> PipMove? {
        guard let source = library.deck(id), canArchive(source, library: library, accepting: accepting),
              paths.values.contains(target), source.path != target, !target.hasPrefix(source.path + "::"),
              let ids = try? library.search("deck:" + quoted(source.path), sort: "noteCrt", reverse: false),
              ids.count == source.total, ids.allSatisfy({ library.card($0)?.deckID == id && library.card($0)?.homeDeckID == 0 })
        else { return nil }
        return PipMove(id: "d\(id)", number: id, title: source.name, from: source.path, to: target, mergeCards: ids.sorted())
    }

    var duplicates: [(id: Int64, target: String)] {
        paths.compactMap { id, path in
            guard canMove(path) else { return nil }
            let target = preferredChapter(path)
            return path == target ? nil : (id, target)
        }.sorted { $0.target.localizedStandardCompare($1.target) == .orderedAscending }
    }

    func proposedMerges(in library: Library) -> [PipMove] {
        duplicates.compactMap { merge($0.id, into: $0.target, library: library) }
    }

    func validate(_ moves: [PipMove], cards: [Changeset.Create], library: Library, accepting: Set<UUID> = []) throws {
        let failure = AgentError.failed(L("Die Stapelstruktur hat sich geändert. Bitte erneut prüfen."))
        guard Set(moves.map(\.id)).count == moves.count else { throw failure }
        for item in moves {
            guard allows(item.to), item.from != item.to else { throw failure }
            if item.isDeck {
                guard paths[item.number] == item.from, canMove(item.from) else { throw failure }
                if let ids = item.mergeCards {
                    guard merge(item.number, into: item.to, library: library, accepting: accepting)?.mergeCards == ids,
                          !cards.contains(where: { $0.deck == item.from || $0.deck.hasPrefix(item.from + "::") }),
                          !moves.contains(where: {
                              $0.id != item.id && ($0.from == item.from || $0.to == item.from ||
                              $0.to.hasPrefix(item.from + "::") || ($0.isDeck && $0.from == item.to))
                          }) else { throw failure }
                    continue
                }
                guard !paths.values.contains(item.to) else { throw failure }
                let source = item.from.lowercased(), target = item.to.lowercased()
                func under(_ path: String, _ prefix: String) -> Bool {
                    path.lowercased() == prefix || path.lowercased().hasPrefix(prefix + "::")
                }
                guard !under(target, source),
                      !cards.contains(where: { under($0.deck, source) || under($0.deck, target) }),
                      !moves.contains(where: {
                          $0.id != item.id && (under($0.from, source) || under($0.to, source) || under($0.to, target))
                      }) else { throw failure }
            } else {
                guard let card = library.card(item.number), card.homeDeckID == 0, paths[card.deckID] == item.from,
                      library.note(card.noteID)?.fields.first?.plain == item.title else { throw failure }
            }
        }
    }

    struct Inventory {
        var entries: [String: PipMove] = [:]
        var answers: [String: PipAnswer] = [:]
        var lines: [String] = []
        var known = Set<String>()
    }

    func inventory(_ library: Library, material: String) async throws -> Inventory {
        var result = Inventory()
        var counts = [Int64: Int]()
        let terms = Set(material.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 4 })
        var rows: [(Int, PipMove, String)] = []
        let simple = library.simpleNoteTypeForPip?.id
        let ids = try library.search("deck:" + quoted(root.path), sort: "noteCrt", reverse: true)
        for (i, id) in ids.enumerated() {
            if i.isMultiple(of: 100) { await Task.yield(); try Task.checkCancellation() }
            guard let card = library.card(id), let path = paths[card.deckID], card.homeDeckID == 0,
                  let note = library.note(card.noteID), let front = note.fields.first?.plain else { continue }
            let fields = note.fields
            result.known.insert(PipStore.key(front))
            counts[card.deckID, default: 0] += 1
            let item = PipMove(id: "c\(id)", number: id, title: front, from: path)
            if note.typeID == simple, fields.count == 2, fields[0].count <= 200, fields[1].count <= 120,
               fields.allSatisfy(PipAnswer.plain) {
                result.answers[item.id] = PipAnswer(id: id, note: note.id, deck: card.deckID, question: front, previous: fields[1])
            }
            let question = String(front.prefix(200))
            let overlap = Set(question.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)).intersection(terms).count
            let score = counts[card.deckID]! <= 3 ? Int.max : overlap
            rows.append((score, item, "\(item.id) \(path) | \(question) | \((fields.dropFirst().first?.plain ?? "").prefix(120))"))
        }
        for (id, path) in paths.sorted(by: { $0.value < $1.value }) {
            let item = PipMove(id: "d\(id)", number: id, title: library.deck(id)?.name ?? path, from: path)
            let movable = canMove(path)
            if movable { result.entries[item.id] = item }
            result.lines.append("\(movable ? item.id : "-") \(path) [\(counts[id] ?? 0)]")
        }
        var budget = 78_000
        for (_, item, line) in rows.sorted(by: { $0.0 > $1.0 }) {
            budget -= line.count
            if budget < 0 { break }
            result.entries[item.id] = item
            result.lines.append(result.answers[item.id] != nil ? line + " [edit]" : line)
        }
        return result
    }
}
