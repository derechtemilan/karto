import AnkiCore
import Foundation

#if os(macOS)
/// Ankis Kern hinter `EditingCore`.
extension AnkiLearningCore: EditingCore {
    private static func noteID(_ id: Int64) -> Anki_Notes_NoteId { var r = Anki_Notes_NoteId(); r.nid = id; return r }
    private static func typeID(_ id: Int64) -> Anki_Notetypes_NotetypeId { var r = Anki_Notetypes_NotetypeId(); r.ntid = id; return r }
    private static func deckID(_ id: Int64) -> Anki_Decks_DeckId { var r = Anki_Decks_DeckId(); r.did = id; return r }

    // MARK: Notizen

    func addNotes(_ notes: [NewNote]) throws -> [Int64] {
        var blank: [Int64: Anki_Notes_Note] = [:], batch = Anki_Notes_AddNotesRequest()
        batch.requests = try notes.map { new in
            if blank[new.typeID] == nil { blank[new.typeID] = try client.newNote(Self.typeID(new.typeID)) }
            var request = Anki_Notes_AddNoteRequest()
            // Jede Notiz braucht eine eigene Kennung, deshalb nicht den Vordruck kopieren.
            request.note = notes.count == 1 ? blank[new.typeID]! : try client.newNote(Self.typeID(new.typeID))
            request.note.fields = new.fields; request.note.tags = new.tags; request.deckID = new.deckID
            return request
        }
        return try client.addNotes(batch).nids
    }
    func updateNotes(_ notes: [Note]) throws {
        var request = Anki_Notes_UpdateNotesRequest()
        request.notes = try notes.map { new in var note = try client.getNote(Self.noteID(new.id)); note.fields = new.fields; note.tags = new.tags; return note }
        _ = try client.updateNotes(request)
    }
    func removeNotes(_ ids: [Int64]) throws { var r = Anki_Notes_RemoveNotesRequest(); r.noteIds = ids; _ = try client.removeNotes(r) }
    private static func full(_ note: Note) -> Anki_Notes_Note { var n = Anki_Notes_Note(); n.id = note.id; n.notetypeID = note.typeID; n.fields = note.fields; n.tags = note.tags; return n }
    func problem(in note: Note) throws -> NoteProblem? {
        switch try client.noteFieldsCheck(Self.full(note)).state {
        case .empty: .empty
        case .missingCloze: .missingGap
        case .notetypeNotCloze: .typeWithoutGap
        case .fieldNotCloze: .fieldWithoutGap
        case .duplicate: .duplicate
        default: nil
        }
    }
    func gapNumbers(in fields: [String]) throws -> [Int] { var n = Anki_Notes_Note(); n.fields = fields; return try client.clozeNumbersInNote(n).numbers.map(Int.init).sorted() }
    func addingDefaults() throws -> (deck: Int64, type: Int64) { let found = try client.defaultsForAdding(.init()); return (found.deckID, found.notetypeID) }
    func tag(notes: [Int64], _ tags: String, remove: Bool) throws {
        var r = Anki_Tags_NoteIdsAndTagsRequest(); r.noteIds = notes; r.tags = tags
        _ = remove ? try client.removeNoteTags(r) : try client.addNoteTags(r)
    }
    func notes(of cards: [Int64]) throws -> [Int64] { var seen = Set<Int64>(); return try cards.map { try card($0).noteID }.filter { seen.insert($0).inserted } }
    func cards(of notes: [Int64]) throws -> [Int64] { try notes.flatMap { try client.cardsOfNote(Self.noteID($0)).cids } }
    func recentTypes(_ search: String, limit: Int) throws -> [Int64] { try self.search(search, sort: "noteCrt", reverse: true).prefix(limit).map { try note(card($0).noteID).typeID } }
    func setDue(_ cards: [Int64], days: String) throws { var r = Anki_Scheduler_SetDueDateRequest(); r.cardIds = cards; r.days = days; _ = try client.setDueDate(r) }

    // MARK: Medien

    func addMedia(_ file: URL, name: String) throws -> String {
        var request = Anki_Media_AddMediaFileRequest()
        request.desiredName = name; request.data = try Data(contentsOf: file)
        return try client.addMediaFile(request).val
    }
    func addOcclusion(image: URL, shapes: String, header: String, deck: Int64) throws {
        func find() throws -> Int64? { try client.getNotetypeNames().entries.first { try client.getNotetype(Self.typeID($0.id)).config.originalStockKind == .imageOcclusion }?.id }
        if try find() == nil { _ = try client.addImageOcclusionNotetype() }
        _ = try client.setCurrentDeck(Self.deckID(deck))
        var request = Anki_ImageOcclusion_AddImageOcclusionNoteRequest()
        request.imagePath = image.path; request.occlusions = shapes; request.header = header; request.notetypeID = try find() ?? 0
        _ = try client.addImageOcclusionNote(request)
    }

    // MARK: Stapel

    func refill(_ deck: Int64) throws { _ = try client.rebuildFilteredDeck(Self.deckID(deck)) }
    func empty(_ deck: Int64) throws { _ = try client.emptyFilteredDeck(Self.deckID(deck)) }
    func assignPreset(_ preset: Int64, to decks: [Int64]) throws {
        for id in decks {
            var deck = try client.getDeck(Self.deckID(id))
            guard case .normal(var normal)? = deck.kind, normal.configID != preset else { continue }
            normal.configID = preset; deck.kind = .normal(normal)
            _ = try client.updateDeck(deck)
        }
    }

    // MARK: Notiztypen

    func noteType(_ id: Int64) throws -> NoteType {
        let t = try client.getNotetype(Self.typeID(id))
        return NoteType(id: t.id, name: t.name, cloze: t.config.kind == .cloze, occlusion: t.config.originalStockKind == .imageOcclusion, css: t.config.css, sortField: Int(t.config.sortFieldIdx),
                        fields: t.fields.enumerated().map { .init(ord: $0, name: $1.name, sticky: $1.config.sticky, locked: $1.config.preventDeletion, font: $1.config.fontName, size: Int($1.config.fontSize)) },
                        templates: t.templates.enumerated().map { .init(ord: $0, name: $1.name, front: $1.config.qFormat, back: $1.config.aFormat) })
    }
    /// Setzt nur, was Karto kennt. Alles andere bleibt, wie es gespeichert war.
    private func merged(_ type: NoteType, into old: Anki_Notetypes_Notetype, fresh: Bool) -> Anki_Notetypes_Notetype {
        var new = old
        new.name = type.name; new.config.css = type.css; new.config.sortFieldIdx = UInt32(type.sortField)
        new.fields = type.fields.map { item in
            var field = item.ord.flatMap { old.fields[safe: $0] } ?? .init()
            field.name = item.name; field.config.sticky = item.sticky; field.config.fontName = item.font; field.config.fontSize = UInt32(item.size)
            if fresh || item.ord == nil { field.clearOrd() }
            return field
        }
        new.templates = type.templates.map { item in
            var template = item.ord.flatMap { old.templates[safe: $0] } ?? .init()
            template.name = item.name; template.config.qFormat = item.front; template.config.aFormat = item.back
            if fresh || item.ord == nil { template.clearOrd() }
            return template
        }
        return new
    }
    func saveNoteType(_ type: NoteType) throws { _ = try client.updateNotetype(merged(type, into: client.getNotetype(Self.typeID(type.id)), fresh: false)) }
    func addNoteType(_ type: NoteType, like original: Int64) throws -> Int64 {
        var new = merged(type, into: try client.getNotetype(Self.typeID(original)), fresh: true); new.id = 0
        return try client.addNotetype(new).id
    }
    func removeNoteType(_ id: Int64) throws { _ = try client.removeNotetype(Self.typeID(id)) }
    func render(_ note: Note, ordinal: Int, type: NoteType) throws -> RenderedCard {
        guard let item = type.cloze ? type.templates.first : type.templates[safe: ordinal] else { return RenderedCard() }
        var template = Anki_Notetypes_Notetype.Template(); template.name = item.name; template.config.qFormat = item.front; template.config.aFormat = item.back
        var card = try render(note: Self.full(note), ordinal: ordinal, template: template)
        card.css = type.css
        return card
    }

    // MARK: Zahlen

    func figures(_ searches: [String], days: Int) throws -> [Figures] {
        try searches.map { search in
            var request = Anki_Stats_GraphsRequest(); request.days = UInt32(days); request.search = search
            let g = try client.graphs(request), c = g.cardCounts.excludingInactive
            return Figures(study: StudyGraphs(g),
                           counts: .init(new: Int(c.newCards), learn: Int(c.learn), relearn: Int(c.relearn), young: Int(c.young), mature: Int(c.mature), suspended: Int(c.suspended), buried: Int(c.buried)),
                           month: g.hours.oneMonth.map { Int($0.total) }, quarter: g.hours.threeMonths.map { Int($0.total) }, year: g.hours.oneYear.map { Int($0.total) },
                           intervals: .init(uniqueKeysWithValues: g.intervals.intervals.map { (Int($0), Int($1)) }))
        }
    }
    func facts(of card: Int64) throws -> CardFacts {
        var request = Anki_Cards_CardId(); request.cid = card
        let s = try client.cardStats(request)
        return CardFacts(deck: s.deck, type: s.notetype, added: s.added, reviews: Int(s.reviews), lapses: Int(s.lapses), interval: Int(s.interval),
                         stability: s.hasMemoryState ? Double(s.memoryState.stability) : nil, difficulty: s.hasMemoryState ? Double(s.memoryState.difficulty) : nil,
                         recall: s.hasFsrsRetrievability ? Double(s.fsrsRetrievability) : nil, log: s.revlog.map { .init(time: $0.time, rating: Int($0.buttonChosen), seconds: Double($0.takenSecs)) })
    }
    func optimize(_ search: String, current: [Float], relearnSteps: Int, job: CoreJob) throws -> (params: [Float], reviews: Int) {
        var request = Anki_Scheduler_ComputeFsrsParamsRequest()
        request.search = search; request.currentParams = current; request.numOfRelearningSteps = UInt32(relearnSteps)
        let found = try client.computeFsrsParams(request)
        return (found.params, Int(found.fsrsItems))
    }

    // MARK: Dateien

    func inspect(text file: URL, type: Int64?) throws -> TextPlan {
        var request = Anki_ImportExport_CsvMetadataRequest(); request.path = file.path
        if let type { request.notetypeID = type }
        let found = try client.getCsvMetadata(request)
        return TextPlan(preview: found.preview.map(\.vals), type: found.globalNotetype.id, deck: found.deckID == 0 ? 1 : found.deckID, ticket: found)
    }
    func importText(_ file: URL, _ plan: TextPlan, deck: Int64, job: CoreJob) throws -> ImportCounts {
        guard var metadata = plan.ticket as? Anki_ImportExport_CsvMetadata else { throw AnkiCoreError.invalidArgument("ticket") }
        metadata.deckID = deck
        var request = Anki_ImportExport_ImportCsvRequest(); request.path = file.path; request.metadata = metadata
        let log = try client.importCsv(request).log, matched = log.firstFieldMatch.count
        // Treffer über das erste Feld zählt Anki getrennt. Was mit ihnen geschah, hängt an der Einstellung.
        return switch metadata.dupeResolution {
        case .update: ImportCounts(new: log.new.count, updated: log.updated.count + matched, same: log.duplicate.count)
        case .duplicate: ImportCounts(new: log.new.count + matched, updated: log.updated.count, same: log.duplicate.count)
        default: ImportCounts(new: log.new.count, updated: log.updated.count, same: log.duplicate.count + matched)
        }
    }
    private static func limit(_ deck: Int64?) -> Anki_ImportExport_ExportLimit { var l = Anki_ImportExport_ExportLimit(); if let deck { l.deckID = deck } else { l.wholeCollection = .init() }; return l }
    func exportText(to file: URL, deck: Int64?, job: CoreJob) throws {
        var r = Anki_ImportExport_ExportNoteCsvRequest()
        r.outPath = file.path; r.limit = Self.limit(deck); r.withHtml = true; r.withTags = true; r.withDeck = true; r.withNotetype = true
        _ = try client.exportNoteCsv(r)
    }
    func exportPackage(to file: URL, deck: Int64?, progress: Bool, options: Bool, media: Bool, job: CoreJob) throws {
        var r = Anki_ImportExport_ExportAnkiPackageRequest()
        r.outPath = file.path; r.limit = Self.limit(deck); r.options.withScheduling = progress; r.options.withDeckConfigs = options; r.options.withMedia = media
        _ = try client.exportAnkiPackage(r)
    }
    func exportAll(to file: URL, media: Bool, job: CoreJob) throws { try exportCollection(to: file, media: media) }
    func resetAll() throws {
        var search = Anki_Search_SearchRequest(); search.search = ""; search.order.none = .init()
        var reset = Anki_Scheduler_ScheduleCardsAsNewRequest()
        reset.cardIds = try client.searchCards(search).ids; reset.log = false; reset.restorePosition = true; reset.resetCounts = true
        if !reset.cardIds.isEmpty { _ = try client.scheduleCardsAsNew(reset) }
    }

    func needsRepair() -> Bool { true }
    func repair() throws -> [String] { try client.checkDatabase().problems }
}
#endif
