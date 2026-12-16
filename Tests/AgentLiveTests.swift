import NaturalLanguage
import XCTest

/// Echte Aufträge an Claude Code, nur mit Beispielkarten. Läuft mit TEST_RUNNER_KARTO_LIVE=1.
@MainActor
final class AgentLiveTests: XCTestCase {
    private var library: Library!
    private var store: AgentStore { library.agent }

    override func setUp() async throws {
        guard ProcessInfo.processInfo.environment["KARTO_LIVE"] != nil else { throw XCTSkip("Nur auf Wunsch") }
        library = try Library(root: FileManager.default.temporaryDirectory.appending(path: "karto-live-\(UUID().uuidString)"))
        Samples.install(in: library)
        store.provider = .claude
        store.set(.init(id: "haiku", name: "Haiku"), for: .claude)
        store.effort = .low
    }
    private func deck(_ name: String) throws -> Deck { try XCTUnwrap(library.flatDecks.first { $0.path == name }) }
    private func ask(_ text: String) async throws -> AgentEntry {
        var live = 0
        let watch = Task { while !Task.isCancelled { if !store.live.isEmpty { live = max(live, store.live.count) }; try? await Task.sleep(for: .milliseconds(30)) } }
        await store.send(text, library: library); watch.cancel()
        let entry = try XCTUnwrap(store.chat.entries.last)
        XCTAssertEqual(entry.role, .agent, entry.text)
        XCTAssertGreaterThan(live, 0, "Antwort lief nicht live mit")
        print("LIVE [\(library.agentFocus)] \(entry.text.prefix(160)) | neu \(entry.changes?.create.count ?? 0) ändern \(entry.changes?.update.count ?? 0) verschieben \(entry.changes?.move.count ?? 0) einstellungen \(entry.changes?.settings.map { "\($0.key)=\($0.value)" } ?? []) | \(entry.tokens)")
        return entry
    }
    private func suggestion(_ title: String) throws -> String { try XCTUnwrap(library.agentFocus.suggestions(library).first { $0.title == title }).prompt }

    func testOpenDraft() async throws {
        library.compose(in: try deck("Mathematik").id); library.draft.type = try XCTUnwrap(library.groupedNoteTypes.standard.first).id; library.draft.fields = ["", ""]
        let notes = library.noteTypes.reduce(0) { $0 + $1.count }
        let entry = try await ask("Kannst du in die offene Karte eine binomische Formel als LaTeX einfügen?")
        print("LIVE FELDER", library.draft.fields)
        XCTAssertNotNil(entry.filled); XCTAssertNil(entry.changes); XCTAssertTrue(library.draft.fields.joined().contains("\\("))
        XCTAssertEqual(library.noteTypes.reduce(0) { $0 + $1.count }, notes)
        let more = try await ask("Erstelle 3 Karten zu Ableitungen.")
        XCTAssertEqual(more.changes?.create.count, 3); XCTAssertNil(more.filled)
    }

    func testOpenCard() async throws {
        library.study(try deck("Hauptstädte").id)
        let note = try XCTUnwrap(library.session?.queued?.card.noteID)
        let before = library.note(note)?.fields
        let entry = try await ask(suggestion("Eselsbrücke ergänzen"))
        XCTAssertEqual(entry.changes?.update.map(\.note_id), [String(note)]); XCTAssertEqual(entry.status, .applied, "Gilt bei der offenen Karte sofort")
        XCTAssertNil(library.errorMessage); XCTAssertNotEqual(library.note(note)?.fields, before)
        library.session?.refresh(); XCTAssertTrue(library.session?.showsAnswer == true)
        store.restore(entry.id, library: library); XCTAssertEqual(library.note(note)?.fields, before)
        XCTAssertFalse(store.usage["claude"]?.windows.isEmpty ?? true, "Verbrauch kommt mit der Antwort"); print("LIVE Verbrauch", store.usage["claude"]?.windows.map { "\($0.name) \($0.used)" } ?? [])
        store.newChat()
        let explained = try await ask(suggestion("Erklären"))
        XCTAssertNil(explained.changes); XCTAssertGreaterThan(explained.text.count, 40)
    }

    /// Geantwortet wird in der Sprache der Frage, Karten bleiben in der Sprache des Stapels.
    func testLanguage() async throws {
        library.go(.deck(try deck("Hauptstädte").id))
        let english = try await ask("Which countries are covered in this deck? Answer in one full sentence. Don't change anything.")
        XCTAssertEqual(NLLanguageRecognizer.dominantLanguage(for: english.text), .english, english.text)
        let german = try await ask("Und welches davon liegt am weitesten im Süden? Antworte in einem ganzen Satz. Ändere nichts.")
        XCTAssertEqual(NLLanguageRecognizer.dominantLanguage(for: german.text), .german, german.text)
        let card = try await ask("Please add one card for Spain.")
        // Der Satz nennt deutsche Wörter von der Karte, das täuscht die Spracherkennung.
        XCTAssertTrue(card.text.contains("card") && !card.text.contains("Karte "), card.text)
        let fields = try XCTUnwrap(card.changes?.create.first).fields.joined(separator: " ")
        print("LIVE Karte:", fields); XCTAssertTrue(fields.contains("Spanien"), fields)
    }

    /// Die Folie widerspricht der Karte bewusst nicht, nennt aber etwas, das nur dort steht.
    func testShelf() async throws {
        let id = try deck("Hauptstädte").id, file = FileManager.default.temporaryDirectory.appending(path: "Vorlesung Geografie.md")
        let filler = String(repeating: "Allgemeines zur Vorlesung und zur Organisation.\n", count: 45)
        try (filler + "Merksatz der Vorlesung zu Portugal: Lissabon liegt auf sieben Hügeln am Tejo, Kennwort Azulejo.\n" + filler).write(to: file, atomically: true, encoding: .utf8)
        _ = try await library.shelf.add(file, to: id)
        library.go(.deck(id))
        let answer = try await ask("Welches Kennwort nennt die Vorlesung zu Portugal? Ändere nichts.")
        XCTAssertTrue(answer.text.contains("Azulejo"))
        XCTAssertNotNil(answer.text.firstMatch(of: /\[Q1:\d+\]/), answer.text)
        XCTAssertTrue(ShelfSource.linked(answer.text, library.shelf).contains("karto-ablage://1/"))
        store.newChat()
        let cards = try await ask("Erstelle 1 Karte aus „Vorlesung Geografie“ zum Kennwort.")
        XCTAssertEqual(cards.changes?.create.count, 1); XCTAssertFalse(cards.changes?.create[0].fields.joined().contains("[Q") ?? true)
        store.newChat()
        let missing = try await ask("Was sagt die Vorlesung zur Einwohnerzahl von Oslo? Ändere nichts.")
        print("LIVE fehlt:", missing.text)
    }

    /// Große Ablage: „Kapitel sechs und sieben“ liefert Karten daraus. Fehlt etwas, verlangt der Agent kein Hochladen.
    func testChaptersInLargeShelf() async throws {
        let id = try deck("Hauptstädte").id, folder = library.root.appending(path: "quelle")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let topics = ["Einführung", "Explorative Forschung", "Befragung", "Skalen", "Experimente", "Regression", "Varianzanalyse: F-Test vergleicht Streuung zwischen und innerhalb der Gruppen", "Clusteranalyse: Ward-Verfahren minimiert die Fehlerquadratsumme"]
        for (i, topic) in topics.enumerated() {
            let url = folder.appending(path: "0\(i)_\(topic.prefix { $0 != ":" }).txt")
            try (1...12).map { "\(topic). Abschnitt \($0). " + String(repeating: "Beispiel aus der Vorlesung. ", count: 50) }.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            try await library.shelf.add(url, to: id)
        }
        library.go(.deck(id))
        let made = try await ask("Ich will Anke Karten aus den Kapiteln sechs und sieben erstellen")
        XCTAssertGreaterThan(made.changes?.create.count ?? 0, 1)
        let text = (made.changes?.create.flatMap(\.fields) ?? []).joined(separator: " ")
        XCTAssertTrue(text.contains("F-Test") || text.contains("Varianz"), text); XCTAssertTrue(text.contains("Ward") || text.contains("Cluster"), text)
        let other = try await ask("Was steht am Ende der Datei zu Experimenten genau? Zitiere den letzten Abschnitt.")
        print("LIVE Antwort", other.text)
        XCTAssertNil(other.text.range(of: "hochlad|nicht geladen|in die Ablage", options: [.regularExpression, .caseInsensitive]), other.text)
    }

    func testSelectedCards() async throws {
        library.go(.deck(try deck("Hauptstädte").id))
        library.selection = Set(try library.search("deck:Hauptstädte", sort: "noteCrt", reverse: false).prefix(3)); library.picked = true
        let entry = try await ask(suggestion("Tags vergeben"))
        XCTAssertEqual(entry.changes?.update.count, 3)
        store.apply(entry.id, library: library); XCTAssertNil(library.errorMessage); XCTAssertFalse(library.tags.isEmpty)
    }

    func testDeckWithFollowUp() async throws {
        library.go(.deck(try deck("Mathematik").id))
        let entry = try await ask(suggestion("Karten erstellen") + "Ableitungsregeln, aber nur 3")
        XCTAssertEqual(entry.changes?.create.count, 3); XCTAssertEqual(entry.changes?.create.first?.deck, "Mathematik")
        let second = try await ask("Mach daraus nur die erste Karte und gib ihr den Tag regel")
        XCTAssertEqual(second.changes?.create.count, 1)
        store.apply(second.id, library: library); XCTAssertNil(library.errorMessage)
        XCTAssertEqual(try library.search("tag:regel", sort: "noteCrt", reverse: false).count, 1)
    }

    func testToday() async throws {
        library.go(.today)
        let entry = try await ask(suggestion("Lernplan für diese Woche"))
        XCTAssertNil(entry.changes); XCTAssertTrue(entry.text.contains("Mathematik") || entry.text.contains("Hauptstädte"))
    }

    func testStats() async throws {
        library.go(.stats)
        let entry = try await ask(suggestion("Wo bin ich schwach?"))
        XCTAssertNil(entry.changes)
    }

    func testSettings() async throws {
        library.go(.settings)
        let entry = try await ask("Stell auf 5 neue Karten am Tag für Mathematik und schalte den Ton beim Lernen aus.")
        XCTAssertEqual(Set(entry.changes?.settings.map(\.key) ?? []), ["new_per_day", "autoplay"])
        store.apply(entry.id, library: library); XCTAssertNil(library.errorMessage)
        XCTAssertEqual(library.value(of: .newPerDay, deck: try deck("Mathematik").id), "5"); XCTAssertEqual(library.value(of: Setting(rawValue: "autoplay")!, deck: try deck("Mathematik").id), "false")
        store.revert(entry.id, library: library)
        XCTAssertEqual(library.value(of: Setting(rawValue: "autoplay")!, deck: try deck("Mathematik").id), "true"); XCTAssertNotEqual(library.value(of: .newPerDay, deck: try deck("Mathematik").id), "5")
    }

    func testImageAndFile() async throws {
        library.go(.deck(try deck("Mathematik").id))
        let file = library.root.appending(path: "notiz.txt"), picture = library.root.appending(path: "schild.png")
        try Data("Das Geheimwort der Vorlesung lautet Zitronenfalter.".utf8).write(to: file)
        let image = NSImage(size: .init(width: 400, height: 160), flipped: false) { rect in
            NSColor.white.setFill(); rect.fill()
            ("KARTO 42" as NSString).draw(at: .init(x: 40, y: 50), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 60), .foregroundColor: NSColor.black]); return true
        }
        try NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: picture)
        store.files = [try Attachment(file), try Attachment(picture)]
        let entry = try await ask("Wie lautet das Geheimwort aus der Datei, und was steht auf dem Bild? Erstelle dann eine Karte, die das Bild auf der Vorderseite zeigt.")
        XCTAssertTrue(entry.text.contains("Zitronenfalter") && entry.text.contains("42"), entry.text)
        store.apply(entry.id, library: library); XCTAssertNil(library.errorMessage)
        let media = try FileManager.default.contentsOfDirectory(atPath: library.mediaFolder.path)
        XCTAssertTrue(media.contains { $0.hasPrefix("schild") }, "\(media)")
    }

    /// Nur mit TEST_RUNNER_KARTO_GEMINI=<Pfad zu agy>.
    func testGemini() async throws {
        guard let path = ProcessInfo.processInfo.environment["KARTO_GEMINI"] else { throw XCTSkip("Nur auf Wunsch") }
        Provider.gemini.customPath = path; defer { Provider.gemini.customPath = "" }
        store.provider = .gemini; await store.check()
        XCTAssertTrue(store.status["gemini"]?.ready == true); print("LIVE Modelle", store.models(of: .gemini).map(\.name), "Verbrauch", store.usage["gemini"]?.windows.map { "\($0.group) \($0.name) \($0.used)" } ?? [])
        if let cheap = store.models(of: .gemini).first(where: { $0.name.contains("Hydrogen") }) { store.set(cheap, for: .gemini) }
        library.go(.deck(try deck("Mathematik").id))
        let entry = try await ask("Erstelle genau 2 Karten zu Ableitungsregeln.")
        XCTAssertEqual(entry.changes?.create.count, 2); store.apply(entry.id, library: library); XCTAssertNil(library.errorMessage)
    }

    /// Der Verbrauch ist da, ohne dass je ein Auftrag lief.
    func testUsageWithoutRequest() async throws {
        await store.check()
        let windows = store.usage["claude"]?.windows ?? []; print("LIVE Verbrauch", windows.map { "\($0.group) \($0.name) \($0.used) \(String(describing: $0.resets))" })
        XCTAssertGreaterThanOrEqual(windows.count, 2); XCTAssertTrue(windows.prefix(2).allSatisfy { $0.resets != nil }); XCTAssertTrue(store.chat.entries.isEmpty)
    }

    /// Nur mit TEST_RUNNER_KARTO_GROK=1.
    func testGrok() async throws {
        guard ProcessInfo.processInfo.environment["KARTO_GROK"] != nil else { throw XCTSkip("Nur auf Wunsch") }
        store.provider = .grok; await store.check()
        XCTAssertTrue(store.status["grok"]?.ready == true); print("LIVE Modelle", store.models(of: .grok).map(\.name))
        library.go(.deck(try deck("Mathematik").id))
        let entry = try await ask("Erstelle genau 2 Karten zu Ableitungsregeln.")
        XCTAssertEqual(entry.changes?.create.count, 2); store.apply(entry.id, library: library); XCTAssertNil(library.errorMessage)
    }

    func testStop() async throws {
        library.go(.today)
        let task = Task { await store.send("Erstelle 40 ausführliche Karten zur Geschichte Roms.", library: library) }
        for _ in 0..<200 { if store.liveChanges > 0 || !store.live.isEmpty { break }; try await Task.sleep(for: .milliseconds(100)) }
        store.stop(); await task.value
        XCTAssertFalse(store.running); XCTAssertNil(store.chat.entries.last?.changes)
    }
}
