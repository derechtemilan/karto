import AppKit

/// Bearbeiten auf dem Mac. Was beide Geräte brauchen, steht in `Library`.
extension Library {
    /// Führt eine lange Arbeit mit Fortschritt und Abbrechen aus.
    func changeSlow<T: Sendable>(_ title: String, reloading: Bool = true, job: CoreJob, _ work: @escaping @Sendable (any AppCore) throws -> T) async -> T? {
        self.job = job
        defer { self.job = nil }
        return await changeSlow(title, reloading: reloading, work)
    }

    /// Umbauten an Notiztypen und Reparaturen kann der Sync nicht zusammenführen, danach gilt eine Seite ganz.
    /// Deshalb vorher abgleichen und sichern, damit auf der anderen nichts mehr fehlt.
    func rebuild(_ work: @escaping @MainActor () -> Void) {
        let sync = Sync.shared
        guard sync.enabled, sync.unavailable == nil else { return work() }
        confirmation = .init(title: L("Erst synchronisieren?"), detail: L("Diese Änderung kann der Sync nicht zusammenführen. Karto gleicht jetzt ab, sichert und ändert dann. Beim nächsten Sync wählst du „Mac behalten“."), button: L("Synchronisieren und ändern"), destructive: false) {
            Task {
                await sync.settle()
                await sync.now()
                guard sync.problem == nil, !sync.choosing else { return }
                do { try self.backup() } catch { self.errorMessage = error.localizedDescription; return }
                work()
            }
        }
    }

    func noteType(_ id: Int64) -> NoteType? { try? core.noteType(id) }

    /// Standard-Notiztypen oben in fester Folge, eigene und importierte darunter.
    private static let standardNoteTypeOrder: [String: Int] = [
        "Einfach": 0, "Basic": 0,
        "Einfach (und die umgekehrte Richtung)": 1, "Einfach (beide Richtungen)": 1, "Basic (and reversed card)": 1,
        "Einfach (und wahlweise die umgekehrte Richtung)": 2, "Basic (optional reversed card)": 2,
        "Einfach (Antwort eintippen)": 3, "Basic (type in the answer)": 3,
        "Lückentext": 4, "Cloze": 4,
        "Bild abdecken": 5, "Bildverdeckung": 5, "Image Occlusion": 5,
    ]
    var groupedNoteTypes: (standard: [NoteTypeInfo], custom: [NoteTypeInfo]) {
        var standard: [NoteTypeInfo] = [], custom: [NoteTypeInfo] = []
        for item in noteTypes {
            if Self.standardNoteTypeOrder[item.name] != nil { standard.append(item) } else { custom.append(item) }
        }
        standard.sort {
            let a = Self.standardNoteTypeOrder[$0.name] ?? 99, b = Self.standardNoteTypeOrder[$1.name] ?? 99
            return a != b ? a < b : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        custom.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return (standard, custom)
    }

    @discardableResult
    func duplicateNoteType(_ id: Int64) -> Int64? {
        guard var copy = noteType(id) else { return nil }
        copy.name += L(" Kopie")
        return change(nil) { try $0.addNoteType(copy, like: id) }
    }

    func askDeleteNoteType(_ id: Int64, after: @escaping @MainActor () -> Void = {}) {
        guard noteTypes.count >= 2, let name = noteTypes.first(where: { $0.id == id })?.name else { return }
        confirmation = .init(title: L("\(name) löschen?"), detail: L("Alle Karten mit diesem Notiztyp werden mit gelöscht."), button: L("Löschen")) {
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
