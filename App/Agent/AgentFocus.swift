import Foundation

struct Suggestion: Identifiable {
    let glyph: Glyph, title: String, prompt: String
    /// false: Der Text landet nur im Eingabefeld, weil noch eine Angabe fehlt.
    var sends = true
    var id: String { title }
}

/// Worauf sich der Agent gerade bezieht. Ergibt sich aus dem, was offen ist.
enum AgentFocus: Hashable {
    case card(Int64)
    case cards(Set<Int64>)
    case deck(Int64)
    case tag(String)
    case all, stats, settings
    case options(Int64)

    var glyph: Glyph {
        switch self { case .card, .cards, .all: .cards; case .deck: .deck; case .tag: .tag; case .stats: .stats; case .settings, .options: .settings }
    }

    @MainActor func title(_ library: Library) -> String {
        switch self {
        case .card: L("Offene Karte")
        case .cards(let ids): ids.count == 1 ? L("1 Karte") : L("\(ids.count) Karten")
        case .deck(let id): library.deck(id)?.name ?? L("Stapel")
        case .tag(let tag): tag
        case .all: L("Alle Stapel")
        case .stats: L("Analyse")
        case .settings: L("Einstellungen")
        case .options(let id): L("Optionen von \(library.deck(id)?.name ?? L("Stapel"))")
        }
    }

    /// Mit Unterlagen in der Ablage kommen Aufträge dazu, die sich auf sie beziehen.
    @MainActor func suggestions(_ library: Library) -> [Suggestion] {
        guard library.hasShelf(self) else { return standard(library) }
        let extra: [Suggestion] = switch self {
        case .card: [.init(glyph: .file, title: L("Mit Unterlagen abgleichen"), prompt: L("Stimmt diese Karte mit meinen Unterlagen überein? Nenne die Stelle. Ändere nichts."))]
        case .deck: [
            .init(glyph: .file, title: L("Karten aus der Ablage"), prompt: L("Erstelle 10 Karten zu den wichtigsten Punkten aus meinen Unterlagen, die es in diesem Stapel noch nicht gibt.")),
            .init(glyph: .target, title: L("Was fehlt in meinen Karten?"), prompt: L("Vergleiche meine Unterlagen mit den Karten dieses Stapels. Welche wichtigen Themen fehlen? Ändere nichts.")),
        ]
        default: []
        }
        return extra + standard(library)
    }
    @MainActor private func standard(_ library: Library) -> [Suggestion] {
        switch self {
        case .card: [
            .init(glyph: .edit, title: L("Überarbeiten"), prompt: L("Überarbeite diese Karte. Sie soll kürzer, klarer und eindeutiger werden.")),
            .init(glyph: .split, title: L("In kleinere Karten aufteilen"), prompt: L("Teile diese Karte in mehrere kleine Karten auf, jede mit genau einer Frage.")),
            .init(glyph: .bulb, title: L("Eselsbrücke ergänzen"), prompt: L("Ergänze auf der Rückseite dieser Karte eine kurze Eselsbrücke.")),
            .init(glyph: .chat, title: L("Erklären"), prompt: L("Erkläre mir diese Karte einfach und mit einem Beispiel. Ändere nichts.")),
        ]
        case .cards: [
            .init(glyph: .edit, title: L("Überarbeiten"), prompt: L("Überarbeite diese Karten. Sie sollen kürzer, klarer und eindeutiger werden.")),
            .init(glyph: .tag, title: L("Tags vergeben"), prompt: L("Vergib passende Tags für diese Karten. Nutze vorhandene Tags, wo es geht.")),
            .init(glyph: .move, title: L("In passende Stapel verschieben"), prompt: L("Verschiebe diese Karten in die Stapel, in die sie inhaltlich gehören.")),
        ]
        case .deck, .tag: [
            .init(glyph: .add, title: L("Karten erstellen"), prompt: L("Erstelle 10 Karten zu "), sends: false),
            .init(glyph: .copy, title: L("Doppelte finden"), prompt: L("Finde Karten, die dasselbe abfragen, und sag mir, welche ich behalten sollte. Lösche noch nichts.")),
            .init(glyph: .move, title: L("In Kapitel sortieren"), prompt: L("Sortiere die Karten in sinnvolle Unterstapel nach Kapiteln.")),
            .init(glyph: .edit, title: L("Formulierungen verbessern"), prompt: L("Verbessere die Karten, die unklar oder zu lang formuliert sind.")),
        ]
        case .all: [
            .init(glyph: .add, title: L("Karten erstellen"), prompt: L("Erstelle 10 Karten zu "), sends: false),
            .init(glyph: .time, title: L("Lernplan für diese Woche"), prompt: L("Mach mir einen kurzen Lernplan für die nächsten sieben Tage. Ändere nichts.")),
            .init(glyph: .move, title: L("Stapel ordnen"), prompt: L("Sieh dir meine Stapel an und schlag eine bessere Ordnung vor. Verschiebe Karten nur, wo es sich lohnt.")),
        ]
        case .stats: [
            .init(glyph: .target, title: L("Wo bin ich schwach?"), prompt: L("Wo bin ich gerade schwach und was sollte ich zuerst wiederholen? Ändere nichts.")),
            .init(glyph: .edit, title: L("Schwere Karten überarbeiten"), prompt: L("Überarbeite die Karten, die mir am schwersten fallen, damit ich sie mir besser merken kann.")),
        ]
        case .options: [
            .init(glyph: .time, title: L("Lernpensum anpassen"), prompt: L("Ich habe am Tag etwa 20 Minuten für diesen Stapel. Passe die Optionen an.")),
            .init(glyph: .calendar, title: L("Wochenende ruhiger"), prompt: L("Plane am Samstag und Sonntag weniger Wiederholungen ein.")),
            .init(glyph: .chat, title: L("Optionen erklären"), prompt: L("Erkläre mir kurz, welche Optionen hier wichtig sind und ob sie zu mir passen. Ändere nichts.")),
        ]
        case .settings: [
            .init(glyph: .time, title: L("Lernpensum anpassen"), prompt: L("Ich habe am Tag etwa 20 Minuten. Passe mein Lernpensum an.")),
            library.value(of: .appearance) == "dark"
                ? .init(glyph: .sun, title: L("Auf hell stellen"), prompt: L("Stell die App auf hell."))
                : .init(glyph: .moon, title: L("Auf dunkel stellen"), prompt: L("Stell die App auf dunkel.")),
            library.value(of: .fsrs) == "true"
                ? .init(glyph: .brain, title: L("Zielquote erklären"), prompt: L("Was bewirkt die Zielquote und passt sie zu mir? Ändere nichts."))
                : .init(glyph: .brain, title: L("FSRS einschalten"), prompt: L("Schalte FSRS ein und erkläre kurz, was sich dadurch ändert.")),
        ]
        }
    }
}

/// Der Text, den der Agent zu sehen bekommt, und die Notizen, die er ändern darf.
@MainActor
struct AgentContext {
    let text: String
    let notes: Set<Int64>
    /// Kennung der neuen Karte, die gerade geschrieben wird und noch nicht in der Sammlung liegt.
    static let draftID = "neu"

    private static let noteLimit = 250, textLimit = 120_000

    init(_ focus: AgentFocus, library: Library, draft: NoteDraft? = nil) {
        func tagged(_ name: String, _ body: String) -> String { body.isEmpty ? "" : "<\(name)>\n\(body)\n</\(name)>" }
        var parts = [tagged("stapel", library.flatDecks.filter { !$0.filtered }.map { "\($0.path) | \($0.total) Karten | \($0.new) neu, \($0.learn) lernen, \($0.due) fällig" }.joined(separator: "\n"))]
        let aboutSettings: Bool = switch focus { case .settings, .options: true; default: false }
        if !aboutSettings {
            parts.append(tagged("notiztypen", library.noteTypes.compactMap { library.noteType($0.id) }.map { "\($0.name): \($0.fields.map(\.name).joined(separator: " | "))" }.joined(separator: "\n")))
            parts.append(tagged("tags", library.tags.prefix(200).joined(separator: " ")))
        }
        parts.append("<offen>\(focus.title(library))</offen>")
        if let draft, let type = library.noteType(draft.type) {
            let card: [String: Any] = ["note_id": Self.draftID, "type": type.name, "deck": library.deck(draft.deck)?.path ?? "", "feldnamen": type.fields.map(\.name),
                                       "fields": type.fields.indices.map { draft.fields[safe: $0] ?? "" }, "tags": draft.tags]
            if let data = try? JSONSerialization.data(withJSONObject: card) { parts.append(tagged("neue_karte", String(decoding: data, as: UTF8.self))) }
        }

        // Karten
        var cards: [Int64] = []
        func search(_ query: String, sort: String = "noteCrt") -> [Int64] { (try? library.search(query, sort: sort, reverse: true)) ?? [] }
        switch focus {
        case .card(let note): cards = search("nid:\(note)")
        case .cards(let ids): cards = Array(ids)
        case .deck(let id): cards = library.deck(id).map { search("deck:" + quoted($0.path)) } ?? []
        case .tag(let tag): cards = search("tag:" + quoted(tag))
        case .all: cards = search("")
        case .stats:
            cards = search("prop:lapses>0", sort: "cardLapses")
            if cards.count < 30 { cards += search("rated:30:1 or is:learn") }
            cards = Array(cards.prefix(40))
        case .settings, .options: break
        }
        var ids: [Int64] = [], lines: [String] = [], size = 0, seen = Set<Int64>()
        let total = cards.count
        for id in cards {
            guard let card = library.card(id), seen.insert(card.noteID).inserted, let note = library.note(card.noteID) else { continue }
            var entry: [String: Any] = ["note_id": String(note.id), "type": library.noteTypes.first { $0.id == note.typeID }?.name ?? "",
                                        "deck": library.deck(card.homeDeckID == 0 ? card.deckID : card.homeDeckID)?.path ?? "", "fields": note.fields, "tags": note.tags]
            if case .stats = focus { entry["fehler"] = card.lapses; entry["wiederholungen"] = card.reps }
            guard let data = try? JSONSerialization.data(withJSONObject: entry) else { continue }
            size += data.count
            if ids.count == Self.noteLimit || size > Self.textLimit { break }
            ids.append(note.id); lines.append(String(decoding: data, as: UTF8.self))
        }
        notes = Set(ids)
        if !lines.isEmpty { parts.append(tagged("notizen", lines.joined(separator: "\n"))) }
        if total > cards.prefix(lines.count).count, lines.count < seen.count { parts.append("<hinweis>Es gibt mehr Karten, als hier stehen: \(lines.count) Notizen gezeigt, \(total) Karten insgesamt.</hinweis>") }

        // Zahlen und Einstellungen
        switch focus {
        case .stats, .all:
            if let g = try? library.core.graphs("", days: 365) {
                let month = StudyStats(g, days: 30)
                parts.append(tagged("lernverhalten", "Letzte 30 Tage: \(month.answers) Antworten, \(month.minutes) Minuten, behalten \(month.retention.map { "\(Int(($0 * 100).rounded())) %" } ?? "unbekannt"). Im Schnitt \(Int(month.secondsPerAnswer.rounded())) Sekunden je Antwort. Heute \(g.answers(on: 0)) Antworten."))
            }
        case .settings, .options:
            let decks: [Deck] = if case .options(let id) = focus { [library.deck(id)].compactMap { $0 } } else { Array(library.decks.filter { !$0.filtered }.prefix(12)) }
            let general = Setting.allCases.filter { !$0.perDeck }.map { "\($0.rawValue) = \(library.value(of: $0)) (\($0.name), erlaubt: \($0.format))" }
            let perDeck = decks.map { deck in
                "\(deck.path), Profil „\(library.preset(for: deck.id)?.config.name ?? "")“: " + library.summary(of: deck.id)
            }
            let formats = Setting.allCases.filter(\.perDeck).map { "\($0.rawValue): \($0.name)\($0.help.isEmpty ? "" : " (\($0.help))"), \($0.format)" }
            parts.append(tagged("einstellungen", (general + ["", "Je Stapel:"] + perDeck + ["", "Erlaubte Werte je Stapel:"] + formats).joined(separator: "\n")))
        default: break
        }
        text = parts.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

extension Library {
    fileprivate func summary(of deck: Int64) -> String {
        guard let draft = try? presetDraft(for: deck) else { return "" }
        return Setting.all.filter(\.perDeck).map { "\($0.key) = \($0.read(draft))" }.joined(separator: ", ")
    }
    /// Die offene Seite „Neue Karte“, wenn der Agent in ihre Felder schreiben kann.
    var openDraft: NoteDraft? {
        guard session == nil, route == .compose, let type = noteType(draft.type), !type.occlusion else { return nil }
        return draft
    }
    /// Bezug des Agenten passend zur offenen Ansicht.
    var agentFocus: AgentFocus {
        if let session { return session.queued.map { .card($0.card.noteID) } ?? .deck(session.deckID) }
        if picked, !selection.isEmpty { return .cards(selection) }
        return switch route {
        case .deck(let id), .manage(let id): .deck(id)
        case .options(let id): .options(id)
        case .compose: deck(draft.deck) == nil ? .all : .deck(draft.deck)
        case .tag(let tag): .tag(tag)
        case .stats: .stats
        case .settings: .settings
        case .today, .cards, .anki: .all
        }
    }
}
