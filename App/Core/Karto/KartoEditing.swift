import Foundation
import KartoCore

#if os(macOS)
/// Kartos eigener Kern hinter `EditingCore`, siehe docs/ETAPPE-MAC.md in KartoCore.
extension KartoLearningCore: EditingCore {
    // MARK: Notizen

    private struct StoredNew: Encodable { let type, deck: Int64, fields, tags: [String] }
    func addNotes(_ notes: [NewNote]) throws -> [Int64] {
        try call("createNotes", ["notes": notes.map { StoredNew(type: $0.typeID, deck: $0.deckID, fields: $0.fields, tags: $0.tags) }], as: [String: [Int64]].self)["ids"] ?? []
    }
    private struct StoredChange: Encodable { let id: Int64, fields, tags: [String] }
    func updateNotes(_ notes: [Note]) throws { try run("updateNotes", ["notes": notes.map { StoredChange(id: $0.id, fields: $0.fields, tags: $0.tags) }]) }
    func removeNotes(_ ids: [Int64]) throws { try run("removeNotes", ["notes": ids]) }
    func problem(in note: Note) throws -> NoteProblem? {
        struct Input: Encodable { let type: Int64, id: Int64?, fields: [String] }
        return switch try call("checkNote", Input(type: note.typeID, id: note.id == 0 ? nil : note.id, fields: note.fields), as: [String: String].self)["state"] {
        case "empty": .empty
        case "missingGap": .missingGap
        case "typeWithoutGap": .typeWithoutGap
        case "fieldWithoutGap": .fieldWithoutGap
        case "duplicate": .duplicate
        default: nil
        }
    }
    func gapNumbers(in fields: [String]) throws -> [Int] { try call("gapNumbers", ["fields": fields], as: [String: [Int]].self)["numbers"] ?? [] }
    func addingDefaults() throws -> (deck: Int64, type: Int64) {
        struct Found: Decodable { let deck, type: Int64 }
        let found = try call("addingDefaults", as: Found.self)
        return (found.deck, found.type)
    }
    func tag(notes: [Int64], _ tags: String, remove: Bool) throws { struct Input: Encodable { let notes: [Int64], tags: String, remove: Bool }; try run("tagNotes", Input(notes: notes, tags: tags, remove: remove)) }
    func notes(of cards: [Int64]) throws -> [Int64] { try call("notesOf", ["cards": cards], as: [String: [Int64]].self)["notes"] ?? [] }
    func cards(of notes: [Int64]) throws -> [Int64] { notes.isEmpty ? [] : try search("nid:" + notes.map(String.init).joined(separator: ","), sort: nil, reverse: false) }
    func recentTypes(_ search: String, limit: Int) throws -> [Int64] {
        struct Input: Encodable { let query: String, limit: Int }
        return try call("recentTypes", Input(query: search, limit: limit), as: [String: [Int64]].self)["types"] ?? []
    }
    func setDue(_ cards: [Int64], days: String) throws { struct Input: Encodable { let cards: [Int64], days: String }; try run("setDue", Input(cards: cards, days: days)) }

    // MARK: Medien

    private func media() throws -> String { guard let place else { throw KartoCoreError.closed }; return place.media.path }
    func addMedia(_ file: URL, name: String) throws -> String { try call("addMedia", ["folder": media(), "source": file.path, "name": name], as: [String: String].self)["name"] ?? name }
    func addOcclusion(image: URL, shapes: String, header: String, deck: Int64) throws {
        struct Input: Encodable { let folder, source, name, shapes, header, back: String, tags: [String], deck: Int64 }
        _ = try call("addOcclusion", Input(folder: media(), source: image.path, name: image.lastPathComponent, shapes: shapes, header: header, back: "", tags: [], deck: deck), as: [String: Int64].self)
    }

    // MARK: Stapel

    func refill(_ deck: Int64) throws { _ = try call("refillDeck", ["deck": deck], as: [String: Int].self) }
    func empty(_ deck: Int64) throws { try run("emptyDeck", ["deck": deck]) }
    func assignPreset(_ preset: Int64, to decks: [Int64]) throws { struct Input: Encodable { let decks: [Int64], preset: Int64 }; try run("assignPreset", Input(decks: decks, preset: preset)) }

    // MARK: Notiztypen

    func noteType(_ id: Int64) throws -> NoteType { try call("typeGet", ["id": id], as: StoredType.self).type }
    func saveNoteType(_ type: NoteType) throws { try run("typeSave", StoredType(type)) }
    func addNoteType(_ type: NoteType, like original: Int64) throws -> Int64 {
        struct Input: Encodable { let type: StoredType, from: Int64 }
        return try call("typeAdd", Input(type: StoredType(type), from: original), as: [String: Int64].self)["id"] ?? 0
    }
    func removeNoteType(_ id: Int64) throws { try run("typeRemove", ["id": id]) }
    func render(_ note: Note, ordinal: Int, type: NoteType) throws -> RenderedCard {
        struct Input: Encodable { let type: StoredType, fields, tags: [String], ord: Int }
        return try call("renderDraft", Input(type: StoredType(type), fields: note.fields, tags: note.tags, ord: ordinal), as: StoredRendering.self).card
    }

    // MARK: Zahlen

    func figures(_ searches: [String], days: Int) throws -> [Figures] {
        struct Input: Encodable { let searches: [String], days: Int }
        return try call("figures", Input(searches: searches, days: days), as: [StoredFigures].self).map(\.figures)
    }
    func facts(of card: Int64) throws -> CardFacts {
        struct Stored: Decodable { struct Entry: Decodable { let time: Int64, rating: Int, taken: Double }; let deck, type: String, added: Int64, reviews, lapses, interval: Int, stability, difficulty, recall: Double?, log: [Entry] }
        let s = try call("cardFacts", ["card": card], as: Stored.self)
        return CardFacts(deck: s.deck, type: s.type, added: s.added, reviews: s.reviews, lapses: s.lapses, interval: s.interval, stability: s.stability, difficulty: s.difficulty, recall: s.recall,
                         log: s.log.map { .init(time: $0.time, rating: $0.rating, seconds: $0.taken) })
    }
    func optimize(_ search: String, current: [Float], relearnSteps: Int, job: CoreJob) throws -> (params: [Float], reviews: Int) {
        struct Input: Encodable { let search: String, current: [Float], relearnSteps: Int }
        struct Found: Decodable { let params: [Float], items: Int }
        let found = try aside(job) { engine, _ in try engine.call("optimize", Input(search: search, current: current, relearnSteps: relearnSteps), as: Found.self) }
        return (found.params, found.items)
    }

    // MARK: Dateien

    func inspect(text file: URL, type: Int64?) throws -> TextPlan {
        struct Input: Encodable { let file: String, type: Int64? }
        struct Home: Decodable { let id: Int64? }
        struct Seen: Decodable { let preview: [[String]], type, deck: Home }
        let raw = try named { try engine.raw("textInspect", Input(file: file.path, type: type)) }, seen = try JSONDecoder().decode(Seen.self, from: raw)
        let defaults = seen.type.id == nil || seen.deck.id == nil ? try addingDefaults() : (deck: 1, type: 0)
        return TextPlan(preview: seen.preview, type: seen.type.id ?? defaults.type, deck: seen.deck.id ?? defaults.deck, ticket: raw)
    }
    func importText(_ file: URL, _ plan: TextPlan, deck: Int64, job: CoreJob) throws -> ImportCounts {
        guard let raw = plan.ticket as? Data else { throw KartoCoreError.closed }
        struct Input: Encodable { let file: String, plan: AnyJSON, deck: Int64? }
        struct Column: Decodable { struct Home: Decodable { let column: Int? }; let deck: Home }
        struct Counts: Decodable { let new, updated, same: Int }
        let input = Input(file: file.path, plan: try JSONDecoder().decode(AnyJSON.self, from: raw),
                          // Nennt die Datei zu jeder Zeile den Stapel, gilt der, solange niemand einen anderen wählt.
                          deck: try JSONDecoder().decode(Column.self, from: raw).deck.column != nil && deck == plan.deck ? nil : deck)
        let counts = try watched(job, engine) { try call("textImport", input, as: Counts.self) }
        return ImportCounts(new: counts.new, updated: counts.updated, same: counts.same)
    }
    private struct Notes: Decodable { let notes: Int }
    func exportText(to file: URL, deck: Int64?, job: CoreJob) throws {
        struct Input: Encodable { let target: String, deck: Int64? }
        // Dauert auch bei 50.000 Karten unter einer Zehntelsekunde, eine Momentaufnahme wäre länger als die Arbeit.
        _ = try watched(job, engine) { try call("textExport", Input(target: file.path, deck: deck), as: Notes.self) }
    }
    func exportPackage(to file: URL, deck: Int64?, progress: Bool, options: Bool, media: Bool, job: CoreJob) throws {
        struct Input: Encodable { let target: String, deck: Int64?, media: String?, progress, options: Bool }
        let folder = media ? try self.media() : nil
        _ = try aside(job) { engine, _ in try engine.call("packageExport", Input(target: file.path, deck: deck, media: folder, progress: progress, options: options), as: Notes.self) }
    }
    func exportAll(to file: URL, media: Bool, job: CoreJob) throws {
        struct Input: Encodable { let target, collection: String, media: String? }
        let folder = media ? try self.media() : nil
        try aside(job) { engine, copy in
            try engine.run("close")
            try engine.run("exportCollection", Input(target: file.path, collection: copy.path, media: folder))
        }
    }
    func resetAll() throws { try run("resetAll") }

    /// Arbeitet auf einer Momentaufnahme mit einem zweiten Kern. Die Sammlung bleibt so lange frei zum Lernen.
    private func aside<T>(_ job: CoreJob, _ work: (KartoEngine, URL) throws -> T) throws -> T {
        guard let place else { throw KartoCoreError.closed }
        // Neben der Sammlung, damit die Aufnahme ein Klon ist und keinen Platz kostet.
        let folder = place.root.appending(path: ".momentaufnahme-\(UUID().uuidString)"), copy = folder.appending(path: "collection.anki2")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try run("snapshot", ["target": copy.path])
        let second = KartoEngine()
        defer { try? second.run("close") }
        return try named(free: true) { try second.run("open", ["path": copy.path]); return try watched(job, second) { try work(second, copy) } }
    }
    private func watched<T>(_ job: CoreJob, _ engine: KartoEngine, _ work: () throws -> T) throws -> T {
        try job.run(progress: { engine.progress }, cancel: { engine.cancel() }, work)
    }

    // MARK: Wartung

    private struct Problems: Decodable { struct Problem: Decodable { let kind: String, count: Int }; let problems: [Problem] }
    func needsRepair() throws -> Bool { try !call("check", ["repair": false], as: Problems.self).problems.isEmpty }
    func repair() throws -> [String] {
        try call("check", ["repair": true], as: Problems.self).problems.map { problem in
            let n = problem.count.formatted()
            return switch problem.kind {
            case "highPosition": L("Positionen neuer Karten verkleinert: \(n).")
            case "cardValues": L("Ungültige Werte an Karten berichtigt: \(n).")
            case "lastReview": L("Zeit der letzten Antwort ergänzt: \(n).")
            case "noNote": L("Karten ohne Notiz gelöscht: \(n).")
            case "noDeck": L("Fehlende Stapel angelegt: \(n).")
            case "noType": L("Fehlende Notiztypen ersetzt: \(n). Die neuen heißen „db-check“, Feldnamen und Gestaltung sind verloren.")
            case "twoCards": L("Doppelte Karten gelöscht: \(n).")
            case "noTemplate": L("Karten ohne Vorlage gelöscht: \(n).")
            case "fieldCount": L("Notizen mit falscher Zahl an Feldern berichtigt: \(n).")
            case "badText": L("Unlesbare Zeichen ersetzt: \(n) Notizen.")
            case "logValues": L("Ungültige Einträge im Verlauf berichtigt: \(n).")
            case "future": L("Daten aus der Zukunft berichtigt: \(n).")
            default: "\(problem.kind): \(n)"
            }
        }
    }
}

// MARK: Formen der Antworten

private struct StoredType: Codable {
    /// Neue Felder und Vorlagen haben keinen Platz. Der Kern will das ausdrücklich hören, sonst könnte ein vergessener Platz Inhalt kosten.
    struct Ord: Codable {
        let value: Int?
        init(_ value: Int?) { self.value = value }
        init(from decoder: any Decoder) throws { let box = try decoder.singleValueContainer(); value = box.decodeNil() ? nil : try box.decode(Int.self) }
        func encode(to encoder: any Encoder) throws { var box = encoder.singleValueContainer(); if let value { try box.encode(value) } else { try box.encodeNil() } }
    }
    struct Field: Codable { let ord: Ord, name: String, sticky, locked: Bool, font: String, size: Int }
    struct Template: Codable { let ord: Ord, name, front, back: String }
    let id: Int64, name: String, cloze, occlusion: Bool, css: String, sortField: Int, fields: [Field], templates: [Template]
    init(_ t: NoteType) {
        id = t.id; name = t.name; cloze = t.cloze; occlusion = t.occlusion; css = t.css; sortField = t.sortField
        fields = t.fields.map { .init(ord: Ord($0.ord), name: $0.name, sticky: $0.sticky, locked: $0.locked, font: $0.font, size: $0.size) }
        templates = t.templates.map { .init(ord: Ord($0.ord), name: $0.name, front: $0.front, back: $0.back) }
    }
    var type: NoteType {
        NoteType(id: id, name: name, cloze: cloze, occlusion: occlusion, css: css, sortField: sortField, fields: fields.map { .init(ord: $0.ord.value, name: $0.name, sticky: $0.sticky, locked: $0.locked, font: $0.font, size: $0.size) },
                 templates: templates.map { .init(ord: $0.ord.value, name: $0.name, front: $0.front, back: $0.back) })
    }
}

private struct StoredFigures: Decodable {
    struct Counts: Decodable { let new, learn, relearn, young, mature, suspended, buried: Int }
    struct Hours: Decodable { let month, quarter, year: [Int] }
    let counts: Counts, hours: Hours, intervals: [String: Int], study: StoredGraphs
    private enum Keys: String, CodingKey { case counts, hours, intervals }
    init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: Keys.self)
        counts = try box.decode(Counts.self, forKey: .counts); hours = try box.decode(Hours.self, forKey: .hours); intervals = try box.decode([String: Int].self, forKey: .intervals)
        study = try StoredGraphs(from: decoder)
    }
    var figures: Figures {
        Figures(study: study.graphs, counts: .init(new: counts.new, learn: counts.learn, relearn: counts.relearn, young: counts.young, mature: counts.mature, suspended: counts.suspended, buried: counts.buried),
                month: hours.month, quarter: hours.quarter, year: hours.year, intervals: .init(uniqueKeysWithValues: intervals.compactMap { key, value in Int(key).map { ($0, value) } }))
    }
}
#endif
