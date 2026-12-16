import AppKit

/// Bearbeiten auf dem Mac. Was beide Geräte brauchen, steht in `Library`.
extension Library {
    /// Führt eine lange Arbeit mit Fortschritt und Abbrechen aus.
    func changeSlow<T: Sendable>(_ title: String, reloading: Bool = true, job: CoreJob, _ work: @escaping @Sendable (any AppCore) throws -> T) async -> T? {
        self.job = job
        defer { self.job = nil }
        return await changeSlow(title, reloading: reloading, work)
    }

    func noteType(_ id: Int64) -> NoteType? { try? core.noteType(id) }
    func setDue(_ ids: [Int64], days: String) { change(L("Fälligkeit gesetzt")) { try $0.setDue(ids, days: days) } }
    func tag(_ ids: [Int64], _ tags: String, remove: Bool = false) { change { try $0.tag(notes: $0.notes(of: ids), tags, remove: remove) } }
    func addMedia(_ data: Data, name: String) -> String? {
        let file = FileManager.default.temporaryDirectory.appending(path: "karto-medium-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        do { try data.write(to: file); return try core.addMedia(file, name: name) } catch { errorMessage = error.localizedDescription; return nil }
    }

    /// Jeder Bereich (relativ zur Bildgröße) wird eine Karte.
    func addOcclusion(image: URL, masks: [CGRect], hideAll: Bool, header: String, deck: Int64) -> Void? {
        func f(_ v: CGFloat) -> String { String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), v) }
        let text = masks.enumerated().map { i, r in
            "{{c\(i + 1)::image-occlusion:rect:left=\(f(r.minX)):top=\(f(r.minY)):width=\(f(r.width)):height=\(f(r.height))\(hideAll ? ":oi=1" : "")}}<br>"
        }.joined(separator: "\n")
        return change(L("Karten erstellt")) { try $0.addOcclusion(image: image, shapes: text, header: header, deck: deck) }
    }
}

extension CardRenderer {
    @MainActor static func render(note: Note, ordinal: Int, type: NoteType, library: Library) throws -> RenderedCard { try library.core.render(note, ordinal: ordinal, type: type) }
}
