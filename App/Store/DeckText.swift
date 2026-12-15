import AnkiCore
import Foundation

extension Library {
    func description(of deck: Int64) -> String? {
        var id = DeckID(); id.did = deck
        guard let full = try? client.getDeck(id), case .normal(let normal) = full.kind else { return nil }
        return normal.description_p.plain
    }
    func describe(_ deck: Int64, _ text: String) {
        perform {
            var id = DeckID(); id.did = deck
            var full = try $0.getDeck(id)
            guard case .normal(var normal) = full.kind else { return }
            normal.description_p = text; full.kind = .normal(normal)
            _ = try $0.updateDeck(full)
        }
    }
}
