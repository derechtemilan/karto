import Foundation

extension Library {
    func description(of deck: Int64) -> String? {
        guard let details = try? core.details(of: deck), !details.filtered else { return nil }
        return details.text.plain
    }
    func describe(_ deck: Int64, _ text: String) { change { try $0.describe(deck, text) } }
}
