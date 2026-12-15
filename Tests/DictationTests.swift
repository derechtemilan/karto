import XCTest

/// Spricht auf Zuruf, ohne Mikrofon.
final class Speaker: Dictation.Source, @unchecked Sendable {
    var emit: (@Sendable (Dictation.Event) -> Void)?
    var stopped = false, problem: Error?
    func start(words: [String], _ emit: @escaping @Sendable (Dictation.Event) -> Void) async throws { if let problem { throw problem }; self.emit = emit }
    func stop() { stopped = true }
}

@MainActor
final class DictationTests: XCTestCase {
    private var speaker = Speaker(), draft = "", failure = ""
    private let dictation = Dictation()

    private func begin(_ text: String) async { speaker = Speaker(); Dictation.makeSource = { [speaker] in speaker }; draft = text; await start() }
    private func start() async { dictation.start(draft, words: []) { [unowned self] in draft = $0; dictation.edited($0) } failed: { [unowned self] in failure = $0 }; await settle() }
    private func settle() async { try? await Task.sleep(for: .milliseconds(60)) }
    private func say(_ text: String, ended: Bool = false) async { speaker.emit?(.text(text, ended: ended)); await settle() }

    func testWritesBehindTheDraft() async {
        await begin("Erstelle"); XCTAssertTrue(dictation.listening)
        await say("drei"); XCTAssertEqual(draft, "Erstelle drei")
        await say("drei Karten.", ended: true); await say("Zu"); XCTAssertEqual(draft, "Erstelle drei Karten. Zu", "Abgeschlossenes bleibt stehen")
        await say("Zu Ableitungen und Integralen"); await say("Und"); XCTAssertEqual(draft, "Erstelle drei Karten. Zu Ableitungen und Integralen Und", "Neuanfang nach einer Pause")
    }
    func testFinishKeepsTheLastSentence() async {
        await begin(""); await say("Hal"); dictation.finish()
        XCTAssertFalse(dictation.listening); XCTAssertTrue(speaker.stopped)
        await say("Hallo.", ended: true); speaker.emit?(.finished(nil)); await settle()
        await say("zu spät"); XCTAssertEqual(draft, "Hallo."); XCTAssertEqual(failure, "")
    }
    func testTypingWins() async {
        await begin(""); await say("Hallo"); draft = "Hallo du"; dictation.edited(draft)
        XCTAssertFalse(dictation.listening); await say("Hallo Welt"); XCTAssertEqual(draft, "Hallo du")
    }
    func testProblemIsShown() async {
        speaker = Speaker(); speaker.problem = URLError(.notConnectedToInternet); Dictation.makeSource = { [speaker] in speaker }
        await start(); XCTAssertFalse(dictation.listening); XCTAssertFalse(failure.isEmpty)
    }
}
