import AppKit

/// Bearbeiten auf dem Mac. Was beide Geräte brauchen, steht in `Library`.
extension Library {
    /// Führt eine lange Arbeit mit Fortschritt und Abbrechen aus.
    func changeSlow<T: Sendable>(_ title: String, reloading: Bool = true, job: CoreJob, _ work: @escaping @Sendable (any AppCore) throws -> T) async -> T? {
        self.job = job
        defer { self.job = nil }
        return await changeSlow(title, reloading: reloading, work)
    }

    /// Umbauten an Notiztypen und Reparaturen. Ist der Sync an, kümmert er sich darum, dass auf keinem Gerät etwas fehlt.
    func rebuild(_ work: @escaping @MainActor () -> Void) {
        let sync = Sync.shared
        guard sync.enabled, sync.unavailable == nil else { return work() }
        Task { await sync.rebuild(work) }
    }

    func noteType(_ id: Int64) -> NoteType? { try? core.noteType(id) }

    /// Genau ein Eintrag je Karto-Standardplatz oben in fester Folge (passend zur App-Sprache).
    /// Doppelte importierte Varianten (z. B. englisch + deutsch) und eigene Typen stehen unter dem Trennstrich.
    private static let standardSlotsDE: [[String]] = [
        ["Einfach", "Basic"],
        ["Einfach (beide Richtungen)", "Einfach (und die umgekehrte Richtung)", "Basic (both directions)", "Basic (and reversed card)"],
        ["Einfach (Rückrichtung auf Wunsch)", "Einfach (und wahlweise die umgekehrte Richtung)", "Basic (optional reversed card)"],
        ["Einfach (Antwort eintippen)", "Basic (type in the answer)"],
        ["Lückentext", "Cloze"],
        ["Bild abdecken", "Bildverdeckung", "Image Occlusion"],
    ]
    private static let standardSlotsEN: [[String]] = [
        ["Basic", "Einfach"],
        ["Basic (both directions)", "Basic (and reversed card)", "Einfach (beide Richtungen)", "Einfach (und die umgekehrte Richtung)"],
        ["Basic (optional reversed card)", "Einfach (Rückrichtung auf Wunsch)", "Einfach (und wahlweise die umgekehrte Richtung)"],
        ["Basic (type in the answer)", "Einfach (Antwort eintippen)"],
        ["Cloze", "Lückentext"],
        ["Image Occlusion", "Bild abdecken", "Bildverdeckung"],
    ]
    var groupedNoteTypes: (standard: [NoteTypeInfo], custom: [NoteTypeInfo]) { Self.grouped(noteTypes, language: Language.current) }
    static func grouped(_ noteTypes: [NoteTypeInfo], language: String) -> (standard: [NoteTypeInfo], custom: [NoteTypeInfo]) {
        let slots = language == "en" ? standardSlotsEN : standardSlotsDE
        var standard: [NoteTypeInfo] = []
        var chosen = Set<Int64>()
        for names in slots {
            if let match = names.lazy.compactMap({ name in noteTypes.first { $0.name == name } }).first {
                standard.append(match)
                chosen.insert(match.id)
            }
        }
        let custom = noteTypes
            .filter { !chosen.contains($0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return (standard, custom)
    }

    @discardableResult
    func duplicateNoteType(_ id: Int64) -> Int64? {
        guard var copy = noteType(id) else { return nil }
        copy.name += L(" Kopie")
        return change(nil) { try $0.addNoteType(copy, like: id) }
    }

    func askDeleteNoteType(_ id: Int64, after: @escaping @MainActor () -> Void = {}) {
        guard noteTypes.count >= 2, let type = noteTypes.first(where: { $0.id == id }) else { return }
        confirmation = .init(title: L("\(type.name) löschen?"), detail: type.count == 0 ? L("Keine Karte benutzt diesen Notiztyp.") : L("Alle Karten mit diesem Notiztyp werden mit gelöscht."), button: L("Löschen")) {
            self.rebuild {
                self.change(L("Gelöscht")) { try $0.removeNoteType(id) }
                after()
            }
        }
    }

    func setDue(_ ids: [Int64], days: String) { change(L("Fälligkeit gesetzt")) { try $0.setDue(ids, days: days) } }
    func tag(_ ids: [Int64], _ tags: String, remove: Bool = false) { change { try $0.tag(notes: $0.notes(of: ids), tags, remove: remove) } }
    func addMedia(_ data: Data, name: String) -> String? {
        let file = FileManager.default.temporaryDirectory.appending(path: "karto-medium-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        do { try data.write(to: file); return try core.addMedia(file, name: name) } catch { errorMessage = error.localizedDescription; return nil }
    }

    static func occlusionText(masks: [CGRect], hideAll: Bool) -> String {
        func f(_ v: CGFloat) -> String { String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), v) }
        return masks.enumerated().map { i, r in
            "{{c\(i + 1)::image-occlusion:rect:left=\(f(r.minX)):top=\(f(r.minY)):width=\(f(r.width)):height=\(f(r.height))\(hideAll ? ":oi=1" : "")}}<br>"
        }.joined(separator: "\n")
    }

    /// Jeder Bereich (relativ zur Bildgröße) wird eine Karte.
    func addOcclusion(image: URL, masks: [CGRect], hideAll: Bool, header: String, deck: Int64) -> Void? {
        let text = Self.occlusionText(masks: masks, hideAll: hideAll)
        return change(L("Karten erstellt")) { try $0.addOcclusion(image: image, shapes: text, header: header, deck: deck) }
    }
}

extension CardRenderer {
    @MainActor static func render(note: Note, ordinal: Int, type: NoteType, library: Library) throws -> RenderedCard { try library.core.render(note, ordinal: ordinal, type: type) }
}
