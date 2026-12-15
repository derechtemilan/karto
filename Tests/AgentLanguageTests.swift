import XCTest

@MainActor
final class AgentLanguageTests: XCTestCase {
    func testAnswerLanguage() {
        XCTAssertTrue(AgentStore.answerLanguage("Please add one card for Spain.").contains("Englisch"))
        XCTAssertTrue(AgentStore.answerLanguage("Erstelle mir bitte drei Karten zur Kettenregel.").contains("Deutsch"))
        XCTAssertTrue(AgentStore.answerLanguage("¿Puedes crear tres tarjetas sobre este tema?").contains("Spanisch"))
        XCTAssertEqual(AgentStore.answerLanguage("42"), "", "Ohne erkennbare Sprache entscheidet der Agent")
    }
}
