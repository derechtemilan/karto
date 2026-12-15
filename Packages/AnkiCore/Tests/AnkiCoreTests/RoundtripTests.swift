import AnkiCore
import XCTest

final class RoundtripTests: XCTestCase {
    private func makeClient() throws -> (AnkiCoreBackendClient, URL) {
        let root = FileManager.default.temporaryDirectory.appending(path: "karto-\(UUID().uuidString)")
        let media = root.appending(path: "collection.media")
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        let client = try AnkiCoreBackendClient()
        var open = Anki_Collection_OpenCollectionRequest()
        open.collectionPath = root.appending(path: "collection.anki2").path
        open.mediaFolderPath = media.path
        open.mediaDbPath = root.appending(path: "media.db").path
        try client.openCollection(open)
        return (client, root)
    }

    private func addNote(_ client: AnkiCoreBackendClient, _ front: String, _ back: String) throws -> Int64 {
        let type = try client.getNotetypeNames().entries.first { $0.name == "Basic" }!
        var id = Anki_Notetypes_NotetypeId(); id.ntid = type.id
        var request = Anki_Notes_AddNoteRequest()
        request.note = try client.newNote(id)
        request.note.fields = [front, back]
        request.deckID = 1
        return try client.addNote(request).noteID
    }

    private func search(_ client: AnkiCoreBackendClient, _ text: String) throws -> [Int64] {
        var request = Anki_Search_SearchRequest(); request.search = text
        return try client.searchCards(request).ids
    }

    func testReviewUndoExportImport() throws {
        let (client, root) = try makeClient()
        _ = try addNote(client, "Hauptstadt", "Paris")
        let cards = try search(client, "deck:Default")
        XCTAssertEqual(cards.count, 1)

        var render = Anki_CardRendering_RenderExistingCardRequest(); render.cardID = cards[0]
        let page = try client.renderExistingCard(render)
        XCTAssertTrue(page.answerNodes.map(\.text).joined().contains("Paris"))

        var fetch = Anki_Scheduler_GetQueuedCardsRequest(); fetch.fetchLimit = 1
        let queued = try XCTUnwrap(client.getQueuedCards(fetch).cards.first)
        XCTAssertEqual(try client.describeNextStates(queued.states).vals.count, 4)
        var answer = Anki_Scheduler_CardAnswer()
        answer.cardID = queued.card.id
        answer.currentState = queued.states.current
        answer.newState = queued.states.easy
        answer.rating = .easy
        answer.answeredAtMillis = Int64(Date().timeIntervalSince1970 * 1000)
        _ = try client.answerCard(answer)
        XCTAssertTrue(try client.getQueuedCards(fetch).cards.isEmpty)
        _ = try client.undo()
        XCTAssertEqual(try client.getQueuedCards(fetch).newCount, 1)

        let file = root.appending(path: "deck.apkg")
        var export = Anki_ImportExport_ExportAnkiPackageRequest()
        export.outPath = file.path
        export.options.withScheduling = true; export.options.withMedia = true
        export.limit.wholeCollection = .init()
        XCTAssertEqual(try client.exportAnkiPackage(export).val, 1)
        let preview = try AnkiCoreBackendClient.inspectApkg(atPath: file.path)
        XCTAssertEqual(preview.noteCount, 1)

        let (other, _) = try makeClient()
        var load = Anki_ImportExport_ImportAnkiPackageRequest()
        load.packagePath = file.path; load.options.withScheduling = true
        XCTAssertEqual(try other.importAnkiPackage(load).log.new.count, 1)
        XCTAssertEqual(try search(other, "Paris").count, 1)
    }

    /// Ein Agent-Vorschlag muss sich mit einem einzigen Schritt zurücknehmen lassen.
    func testGroupedChangesUndoAsOne() throws {
        let (client, _) = try makeClient()
        var name = Anki_Generic_String(); name.val = "Vorschlag"
        let step = try client.addCustomUndoEntry(name)
        for i in 0..<5 { _ = try addNote(client, "Frage \(i)", "Antwort") }
        _ = try client.mergeUndoEntries(step)
        XCTAssertEqual(try search(client, "").count, 5)
        _ = try client.undo()
        XCTAssertEqual(try search(client, "").count, 0)
    }
}
