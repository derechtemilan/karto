import AnkiCore
import Foundation

/// Direkter Weg zu Ankis Kern, für alles, was nur der Mac kann, und für Tests. Geteilter Code benutzt `library.core`.
extension Library {
    var client: AnkiCoreBackendClient {
        #if KARTO_KERN
        if let core = core as? KartoLearningCore { return core.anki.client }
        #endif
        return (core as! AnkiLearningCore).client
    }

    /// Führt eine Änderung aus, meldet Fehler und lädt danach neu.
    @discardableResult
    func perform<T>(_ message: String? = nil, _ work: (AnkiCoreBackendClient) throws -> T) -> T? {
        change(message) { core in
            #if KARTO_KERN
            // Die Sammlung gehört KartoCore. Ankis Kern darf nur dazwischen daran.
            if let core = core as? KartoLearningCore { return try core.withAnki(work) }
            #endif
            return try work((core as! AnkiLearningCore).client)
        }
    }
    func performSlow<T: Sendable>(_ title: String, reloading: Bool = true, _ work: @escaping @Sendable (AnkiCoreBackendClient) throws -> T) async -> T? {
        await changeSlow(title, reloading: reloading) { core in
            #if KARTO_KERN
            if let core = core as? KartoLearningCore { return try core.withAnki(work) }
            #endif
            return try work((core as! AnkiLearningCore).client)
        }
    }

    /// Sync läuft heute ganz über Ankis Kern.
    func syncRun(store: any CloudStore, media: Bool, provider: String) -> SyncRun {
        SyncRun(client: client, store: store, home: root, mediaFolder: mediaFolder, media: media, provider: provider)
    }
}

#if os(macOS)
typealias DeckID = Anki_Decks_DeckId

extension Library {
    /// Notiz und Notiztyp zum Bearbeiten, mit allem, was Anki dazu speichert.
    func editableNote(_ id: Int64) -> Anki_Notes_Note? { var request = Anki_Notes_NoteId(); request.nid = id; return try? client.getNote(request) }
    func noteType(_ id: Int64) -> Anki_Notetypes_Notetype? { var request = Anki_Notetypes_NotetypeId(); request.ntid = id; return try? client.getNotetype(request) }

    func setDue(_ ids: [Int64], days: String) {
        perform(L("Fälligkeit gesetzt")) { var r = Anki_Scheduler_SetDueDateRequest(); r.cardIds = ids; r.days = days; _ = try $0.setDueDate(r) }
    }
    func tag(_ ids: [Int64], _ tags: String, remove: Bool = false) {
        let notes = noteIDs(for: ids)
        perform {
            var r = Anki_Tags_NoteIdsAndTagsRequest(); r.noteIds = notes; r.tags = tags
            _ = remove ? try $0.removeNoteTags(r) : try $0.addNoteTags(r)
        }
    }
    func addMedia(_ data: Data, name: String) -> String? {
        var request = Anki_Media_AddMediaFileRequest()
        request.desiredName = name; request.data = data
        do { return try client.addMediaFile(request).val } catch { errorMessage = error.localizedDescription; return nil }
    }

    /// Jeder Bereich (relativ zur Bildgröße) wird eine Karte.
    func addOcclusion(image: URL, masks: [CGRect], hideAll: Bool, header: String, deck: Int64) -> Void? {
        func f(_ v: CGFloat) -> String { String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), v) }
        let text = masks.enumerated().map { i, r in
            "{{c\(i + 1)::image-occlusion:rect:left=\(f(r.minX)):top=\(f(r.minY)):width=\(f(r.width)):height=\(f(r.height))\(hideAll ? ":oi=1" : "")}}<br>"
        }.joined(separator: "\n")
        return perform(L("Karten erstellt")) { client in
            func find() throws -> Int64? {
                try client.getNotetypeNames().entries.first { entry in
                    var id = Anki_Notetypes_NotetypeId(); id.ntid = entry.id
                    return try client.getNotetype(id).config.originalStockKind == .imageOcclusion
                }?.id
            }
            if try find() == nil { _ = try client.addImageOcclusionNotetype() }
            var target = DeckID(); target.did = deck
            _ = try client.setCurrentDeck(target)
            var request = Anki_ImageOcclusion_AddImageOcclusionNoteRequest()
            request.imagePath = image.path; request.occlusions = text; request.header = header
            request.notetypeID = try find() ?? 0
            _ = try client.addImageOcclusionNote(request)
        }
    }
}

extension CardRenderer {
    @MainActor static func render(note: Anki_Notes_Note, ordinal: Int, type: Anki_Notetypes_Notetype, library: Library) throws -> RenderedCard {
        try (library.core as! AnkiLearningCore).render(note: note, ordinal: ordinal, type: type)
    }
}

// Die Statistik auf dem Mac zeigt mehr, als die Schnittstelle kennt, und nimmt Ankis Antwort direkt.
extension StudyStats { init(_ g: Anki_Stats_GraphsResponse, days: Int) { self.init(StudyGraphs(g), days: days) } }
extension Anki_Stats_GraphsResponse {
    /// Antworten an einem Tag, 0 ist heute, -1 gestern.
    func answers(on day: Int) -> Int {
        guard let r = reviews.count[Int32(day)] else { return 0 }
        return Int(r.learn + r.relearn + r.young + r.mature + r.filtered)
    }
    var streak: Int { StudyGraphs(self).streak }
}
#endif
