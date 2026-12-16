import AnkiCore
import Foundation

/// Direkter Weg zu Ankis Kern, nur für Tests. Die App spricht über `library.core` mit ihrem Kern.
typealias DeckID = Anki_Decks_DeckId
extension Library {
    var client: AnkiCoreBackendClient { (core as! AnkiLearningCore).client }
    @discardableResult
    func perform<T>(_ message: String? = nil, _ work: (AnkiCoreBackendClient) throws -> T) -> T? { change(message) { try work(($0 as! AnkiLearningCore).client) } }
}
