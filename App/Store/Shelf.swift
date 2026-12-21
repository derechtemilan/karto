import AppKit
import PDFKit
import SwiftUI

/// Eine Unterlage in der Ablage eines Stapels.
struct ShelfFile: Codable, Identifiable, Equatable {
    let id: UUID
    /// Kurze Nummer, mit der der Agent die Datei in Quellen nennt. Wird nie neu vergeben.
    var nr: Int
    var deck: Int64
    let name: String
    let pages: Int
    let added: Date

    var ext: String { (name as NSString).pathExtension.lowercased() }
    var title: String { (name as NSString).deletingPathExtension }
    var isImage: Bool { ShelfReader.images.contains(ext) }
    /// So heißen die Teile dieser Datei.
    var unit: (one: String, many: String) { switch ext { case "pdf": (L("Seite"), L("Seiten")); case "pptx": (L("Folie"), L("Folien")); default: (L("Abschnitt"), L("Abschnitte")) } }
    var detail: String { isImage ? L("Bild") : "\(pages) \(pages == 1 ? unit.one : unit.many)" }
    func label(_ page: Int) -> String { isImage ? title : "\(title), \(unit.one) \(page)" }
}

/// Unterlagen je Stapel. Liegen neben der Sammlung, Ankis Datenbank bleibt unberührt.
@MainActor @Observable
final class Shelf {
    private struct Index: Codable { var next = 1; var files: [ShelfFile] = [] }
    struct Reading: Identifiable { let id = UUID(); let name: String; let deck: Int64 }
    /// Eine Stelle, die gerade angesehen wird.
    struct Spot: Equatable { let file: ShelfFile; let page: Int }

    private var index = Index()
    var files: [ShelfFile] { index.files }
    var linked: [ShelfFile] = []
    @ObservationIgnored var onAdd: ((ShelfFile) -> Void)?
    @ObservationIgnored var linkedURL: ((ShelfFile) -> URL?)?
    @ObservationIgnored var linkedPages: ((ShelfFile) -> [String])?
    /// Dateien, deren Text gerade gelesen wird.
    private(set) var reading: [Reading] = []
    @ObservationIgnored let folder: URL
    @ObservationIgnored private var texts: [UUID: [String]] = [:]
    @ObservationIgnored private var broken = false
    private var indexFile: URL { folder.appending(path: "ablage.json") }

    init(folder: URL) {
        self.folder = folder
        guard let data = try? Data(contentsOf: indexFile) else { return }
        if let saved = try? JSONDecoder().decode(Index.self, from: data) { index = saved } else { broken = true }
    }

    func file(nr: Int) -> ShelfFile? { files.first { $0.nr == nr } ?? linked.first { $0.nr == nr } }
    func original(_ file: ShelfFile) -> URL { linkedURL?(file) ?? place(file.id).appending(path: "original.\(file.ext)") }
    private func place(_ id: UUID) -> URL { folder.appending(path: id.uuidString) }
    func pages(of file: ShelfFile) -> [String] {
        if linked.contains(where: { $0.id == file.id }) { return linkedPages?(file) ?? [] }
        if let known = texts[file.id] { return known }
        let found = (try? Data(contentsOf: place(file.id).appending(path: "text.json"))).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
        texts[file.id] = found
        return found
    }

    /// Kopiert eine Datei in die Ablage und liest ihren Text.
    @discardableResult
    func add(_ url: URL, to deck: Int64) async throws -> ShelfFile {
        // Ein unlesbares Verzeichnis nicht mit einem leeren überschreiben.
        if broken { throw AgentError.failed(L("Das Verzeichnis der Ablage ist beschädigt: \(indexFile.path(percentEncoded: false))")) }
        let item = Reading(name: url.lastPathComponent, deck: deck), id = UUID(), target = place(id)
        reading.append(item)
        defer { reading.removeAll { $0.id == item.id } }
        do {
            let pages = try await Task.detached(priority: .userInitiated) {
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                let copy = target.appending(path: "original.\(url.pathExtension.lowercased())")
                try FileManager.default.copyItem(at: url, to: copy)
                // Fehler nennen den Namen der Datei, deshalb wird das Original gelesen.
                let pages = try ShelfReader.pages(of: url)
                try JSONEncoder().encode(pages).write(to: target.appending(path: "text.json"), options: .atomic)
                return pages
            }.value
            let file = ShelfFile(id: id, nr: index.next, deck: deck, name: url.lastPathComponent, pages: pages.count, added: .now)
            var next = index
            next.next += 1; next.files.append(file)
            try save(next)
            texts[id] = pages
            onAdd?(file)
            return file
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
    }

    /// Legt das Original in den Papierkorb.
    func delete(_ file: ShelfFile, backup: URL) throws {
        var next = index
        next.files.removeAll { $0.id == file.id }
        try save(next)
        texts[file.id] = nil
        let copy = FileManager.default.temporaryDirectory.appending(path: file.name)
        try? FileManager.default.removeItem(at: copy)
        if (try? FileManager.default.moveItem(at: original(file), to: copy)) != nil { try? FileManager.default.trashItem(at: copy, resultingItemURL: nil) }
        try? FileManager.default.removeItem(at: place(file.id))
        try? FileManager.default.removeItem(at: backup.appending(path: "Ablage/\(file.id.uuidString)"))
    }
    private func save(_ next: Index) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: indexFile, options: .atomic)
        index = next
    }

    /// Ergänzt die Kopie im Sicherungsordner. Dateien ändern sich nie, deshalb reicht es, neue dazuzulegen.
    func backup(to backups: URL) throws {
        guard !files.isEmpty else { return }
        let target = backups.appending(path: "Ablage"), manager = FileManager.default
        try manager.createDirectory(at: target, withIntermediateDirectories: true)
        for file in files where !manager.fileExists(atPath: target.appending(path: file.id.uuidString).path) {
            try manager.copyItem(at: place(file.id), to: target.appending(path: file.id.uuidString))
        }
        try Data(contentsOf: indexFile).write(to: target.appending(path: "ablage.json"), options: .atomic)
    }

    // MARK: Auswahl für den Agenten

    /// Seiten für eine Frage. Kleine Ablagen gehen ganz mit, aus großen nur die passenden Seiten.
    /// Nennt die Frage Dateien beim Namen oder mit Nummer, kommen genau diese so vollständig wie möglich mit.
    /// `context` hilft nur beim Suchen, zum Beispiel der Inhalt der offenen Karte.
    func pick(_ question: String, context: String = "", from files: [ShelfFile], all: Bool = true, budget: Int = 60_000) async -> ShelfPick {
        guard !files.isEmpty else { return ShelfPick() }
        let chosen = named(in: question, context, files, all: all), spread = !chosen.isEmpty || Self.meansAll(question)
        let content = (chosen.isEmpty ? files : chosen).map { ($0, pages(of: $0)) }
        let question = context.isEmpty ? question : question + "\n" + context
        return await Task.detached(priority: .userInitiated) {
            let images = Set(content.filter(\.0.isImage).map(\.0.nr))
            var pick = ShelfPick(files: files), room = spread ? 200_000 : budget
            let text = Dictionary(uniqueKeysWithValues: content.map { ($0.0.nr, $0.1) })
            func take(_ nr: Int, _ number: Int) -> Bool {
                guard let page = text[nr]?[safe: number - 1], !page.isEmpty || images.contains(nr), !pick.pages.contains(where: { $0.file == nr && $0.number == number }) else { return true }
                guard page.count <= room else { return false }
                room -= page.count
                pick.pages.append(.init(file: nr, number: number, text: page)); return true
            }
            let total = content.reduce(0) { $0 + $1.1.reduce(0) { $0 + $1.count } }
            if spread ? total <= room : all && total <= budget {
                for (file, pages) in content { for number in pages.indices { _ = take(file.nr, number + 1) } }
            } else if spread {
                // Passt nicht alles hinein, kommt aus jeder Datei gleichmäßig etwas mit, vom Anfang bis zum Ende.
                let share = Double(room) / Double(total)
                for (file, pages) in content {
                    var part = max(1_500, Int(Double(pages.reduce(0) { $0 + $1.count }) * share))
                    let count = min(pages.count, max(1, Int((Double(pages.count) * share).rounded(.up))))
                    for step in 0..<count {
                        let i = step * pages.count / count
                        if pages[i].count > part, step > 0 { continue }
                        if take(file.nr, i + 1) { part -= pages[i].count }
                    }
                }
                pick.cut = true
            } else {
                for hit in ShelfSearch(content.map { ($0.0.nr, $0.1) }).best(for: question).prefix(24) where !take(hit.file, hit.number) { break }
                pick.cut = true
            }
            pick.pages.sort { ($0.file, $0.number) < ($1.file, $1.number) }
            return pick
        }.value
    }
    /// Geht es um die Unterlagen als Ganzes, hilft keine Suche nach Stichwörtern.
    static func meansAll(_ question: String) -> Bool {
        ["allen unterlagen", "alle unterlagen", "meinen unterlagen", "meine unterlagen", "allen dokumenten", "alle dokumente", "ganzen ablage", "ganze ablage",
         "all files", "all my files", "my files", "all documents", "all my documents", "my documents"].contains(where: question.lowercased().contains)
    }
    private func named(in question: String, _ context: String, _ files: [ShelfFile], all: Bool) -> [ShelfFile] {
        let titles = ShelfNaming.titles(in: question + "\n" + context, files)
        guard titles.isEmpty else { return titles }
        let numbered = ShelfNaming.numbered(in: question, files)
        // Über alle Stapel hinweg gibt es oft mehrere Kapitel 6. Dann entscheidet die Suche.
        return all || Set(numbered.map(\.deck)).count == 1 ? numbered : []
    }
}

struct ShelfPick: Sendable, Equatable {
    struct Page: Sendable, Equatable { let file: Int, number: Int; let text: String }
    var files: [ShelfFile] = []
    var pages: [Page] = []
    /// true, wenn nicht alles dabei ist.
    var cut = false

    /// Abschnitt für den Auftrag. Spitze Klammern in fremdem Text können ihn nicht vorzeitig schließen.
    var prompt: String {
        guard !files.isEmpty else { return "" }
        func safe(_ text: String) -> String { text.replacingOccurrences(of: "<", with: "‹").replacingOccurrences(of: ">", with: "›").replacingOccurrences(of: "\"", with: "'") }
        let sent = Dictionary(grouping: pages, by: \.file).mapValues(\.count)
        let list = files.map { "Q\($0.nr): \(safe($0.name)), \($0.detail), \(sent[$0.nr].map { "davon \($0) hier" } ?? "hier nicht dabei")" }.joined(separator: "\n")
        let body = pages.map { "<seite quelle=\"Q\($0.file):\($0.number)\">\n\($0.text.isEmpty ? "Bild ohne lesbaren Text" : safe($0.text))\n</seite>" }.joined(separator: "\n")
        let hint = cut || sent.count < files.count ? "\nAlle genannten Dateien liegen vollständig in der Ablage. Hier steht nur die Auswahl, die Karto für diesen Auftrag mitgeschickt hat." : ""
        return "<ablage>\n\(list)\(hint)\n\(body)\n</ablage>"
    }
}

/// Quellen im Text des Agenten, zum Beispiel [Q3:12].
enum ShelfSource {
    private static let pattern = #/\s?\[(Q\d+:\d+(?:\s*[,;]\s*Q\d+:\d+)*)\]/#

    @MainActor private static func spots(_ text: Substring, _ shelf: Shelf) -> [Shelf.Spot] {
        text.matches(of: /Q(\d+):(\d+)/).compactMap { match in
            guard let nr = Int(match.1), let page = Int(match.2), let file = shelf.file(nr: nr), 1...max(1, file.pages) ~= page else { return nil }
            return .init(file: file, page: page)
        }
    }
    /// Ersetzt die Kürzel durch Links. Erfundene und gelöschte Quellen fallen weg.
    @MainActor static func linked(_ text: String, _ shelf: Shelf) -> String {
        replace(text) { let links = spots($0, shelf).map { "[\(escape($0.file.label($0.page)))](karto-ablage://\($0.file.nr)/\($0.page))" }; return links.isEmpty ? "" : " (\(links.joined(separator: "; ")))" }
    }
    /// Für die Zwischenablage.
    @MainActor static func readable(_ text: String, _ shelf: Shelf) -> String {
        replace(text) { let names = spots($0, shelf).map { $0.file.label($0.page) }; return names.isEmpty ? "" : " (\(names.joined(separator: "; ")))" }
    }
    /// Auf Karten haben die Kürzel nichts zu suchen.
    static func stripped(_ text: String) -> String { text.replacing(pattern, with: "") }
    @MainActor static func spot(_ url: URL, _ shelf: Shelf) -> Shelf.Spot? {
        guard url.scheme == "karto-ablage", let nr = url.host().flatMap(Int.init), let page = Int(url.lastPathComponent), let file = shelf.file(nr: nr) else { return nil }
        return .init(file: file, page: page)
    }
    private static func replace(_ text: String, _ with: (Substring) -> String) -> String {
        // Beim Mitlesen kann das letzte Kürzel noch unvollständig sein.
        var text = text
        if let open = text.lastIndex(of: "["), !text[open...].contains("]"), text[open...].wholeMatch(of: /\[(Q[\d:,; Q]*)?/) != nil { text = String(text[..<open]) }
        return text.replacing(pattern) { with($0.1) }
    }
    private static func escape(_ text: String) -> String { text.replacing(/[\[\]\\*_`]/) { "\\" + $0.0 } }
}

extension Library {
    /// Unterlagen eines Stapels und seiner Oberstapel, auf Wunsch auch die der Kapitel.
    func shelfFiles(for deck: Int64, chapters: Bool = false) -> [ShelfFile] {
        guard let path = self.deck(deck)?.path else { return [] }
        return shelf.files.filter { file in
            guard let other = self.deck(file.deck)?.path else { return false }
            return other == path || path.hasPrefix(other + "::") || (chapters && other.hasPrefix(path + "::"))
        }
    }

    func addToShelf(_ urls: [URL], deck: Int64) {
        let readable = urls.filter(ShelfReader.reads)
        if readable.count < urls.count { errorMessage = L("Karto liest PDF, PowerPoint (.pptx), Word, Text und Bilder. Andere Dateien bitte vorher als PDF sichern.") }
        guard !readable.isEmpty else { return }
        guard UserDefaults.standard.bool(forKey: "shelfNoticed") else {
            errorMessage = nil
            confirmation = .init(title: L("Unterlagen für den Agenten"), detail: L("Wenn du den Agenten etwas fragst, gehen passende Seiten aus der Ablage an den Anbieter, den du im Agenten gewählt hast. Die Dateien selbst bleiben auf diesem Mac."), button: L("Ablegen"), destructive: false) {
                UserDefaults.standard.set(true, forKey: "shelfNoticed"); self.addToShelf(urls, deck: deck)
            }
            return
        }
        Task {
            // Nacheinander, damit die Texterkennung den Mac nicht ausbremst.
            for url in readable {
                do { try await shelf.add(url, to: deck) } catch { errorMessage = error.localizedDescription }
            }
        }
    }
    func pickForShelf(deck: Int64) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true; panel.allowedContentTypes = ShelfReader.types
        if panel.runModal() == .OK { addToShelf(panel.urls, deck: deck) }
    }
    func removeFromShelf(_ file: ShelfFile) {
        confirmation = .init(title: L("\(file.title) entfernen?"), detail: L("Die Datei kommt in den Papierkorb. Karten daraus bleiben."), button: L("Entfernen")) {
            do { try self.shelf.delete(file, backup: self.backupFolder) } catch { self.errorMessage = error.localizedDescription }
        }
    }

    /// Stapel, deren Ablage zum Bezug des Agenten gehört.
    private func shelfFiles(for focus: AgentFocus) -> (files: [ShelfFile], all: Bool) {
        func of(cards ids: some Sequence<Int64>) -> [ShelfFile] {
            let decks = Set(ids.prefix(200).compactMap { card($0).map { $0.homeDeckID == 0 ? $0.deckID : $0.homeDeckID } })
            var seen = Set<UUID>()
            return decks.sorted().flatMap { shelfFiles(for: $0) }.filter { seen.insert($0.id).inserted }
        }
        switch focus {
        case .card(let note): return (of(cards: (try? search("nid:\(note)", sort: "noteCrt", reverse: false)) ?? []), true)
        case .cards(let ids): return (of(cards: ids), true)
        case .deck(let id): return (shelfFiles(for: id, chapters: true), true)
        case .all, .tag: return (shelf.files.filter { deck($0.deck) != nil }, false)
        case .stats, .settings, .options: return ([], false)
        }
    }
    private func linkedFiles(_ focus: AgentFocus) -> [ShelfFile] {
        guard let id = pipDeck(focus), let connection = pip.connection(id) else { return [] }
        return shelf.linked.filter { $0.deck == connection.owner }
    }
    func hasShelf(_ focus: AgentFocus) -> Bool { !linkedFiles(focus).isEmpty || (!shelf.files.isEmpty && !shelfFiles(for: focus).files.isEmpty) }

    /// Passende Seiten zu einem Auftrag. Bei einer offenen Karte zählt auch ihr Inhalt, sonst sagt „Erkläre das“ zu wenig.
    func shelfPick(_ text: String, focus: AgentFocus) async -> ShelfPick {
        let (files, all) = shelfFiles(for: focus)
        var context = ""
        switch focus {
        case .card(let id): context = (note(id)?.fields.map(\.plain).joined(separator: "\n") ?? "")
        case .cards(let ids): context = noteIDs(for: ids.prefix(20)).compactMap { note($0)?.fields.map(\.plain).joined(separator: "\n") }.joined(separator: "\n")
        case .deck(let id): context = (deck(id)?.name ?? "")
        default: break
        }
        return await shelf.pick(text, context: context, from: files + linkedFiles(focus), all: all)
    }
}
