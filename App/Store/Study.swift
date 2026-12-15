import AnkiCore
import Foundation

enum Steps {
    static func format(_ minutes: [Float]) -> String {
        minutes.map { m in
            if m >= 1440, m.truncatingRemainder(dividingBy: 1440) == 0 { return "\(Int(m / 1440))d" }
            if m >= 60, m.truncatingRemainder(dividingBy: 60) == 0 { return "\(Int(m / 60))h" }
            return m < 1 ? "\(Int((m * 60).rounded()))s" : "\(m.formatted(.number.grouping(.never).locale(Locale(identifier: "en"))))m"
        }.joined(separator: " ")
    }
    static func parse(_ text: String) -> [Float]? {
        var result: [Float] = []
        for part in text.split(separator: " ") {
            let unit = part.last!.isLetter ? part.last! : "m"
            guard let value = Float(part.last!.isLetter ? part.dropLast() : part), value > 0,
                  let factor: Float = ["s": 1 / 60, "m": 1, "h": 60, "d": 1440][unit] else { return nil }
            result.append(value * factor)
        }
        return result
    }
}

/// Zusätzliche Lernrunde außerhalb der Tageslimits.
enum StudyMode: String, CaseIterable, Identifiable {
    case new = "Mehr neue Karten", review = "Mehr Wiederholungen", forgot = "Vergessene Karten", ahead = "Vorauslernen", all = "Alle Karten üben"
    var id: String { rawValue }
    var name: String { L(.init(rawValue)) }
    var unit: String { switch self { case .new, .review, .all: Word.card(2); case .forgot, .ahead: Word.day(2) } }
    var question: String { switch self { case .new, .review: L("Heute zusätzlich"); case .forgot: L("Aus den letzten"); case .ahead: L("Fällig in den nächsten"); case .all: L("Höchstens") } }
    var start: Int { switch self { case .new: 10; case .review: 50; case .all: 100; case .forgot, .ahead: 1 } }
    func unit(for amount: Int) -> String { self == .forgot || self == .ahead ? Word.day(amount) : Word.card(amount) }
}

extension Library {
    /// Legt die Runde an und nennt den Stapel, in dem sie liegt. nil, wenn es nichts zu lernen gibt.
    func prepare(_ mode: StudyMode, amount: Int, deck: Int64) -> Int64? {
        var request = Anki_Scheduler_CustomStudyRequest()
        request.deckID = deck
        let n = max(1, amount)
        switch mode {
        case .new: request.newLimitDelta = Int32(n)
        case .review: request.reviewLimitDelta = Int32(n)
        case .forgot: request.forgotDays = UInt32(n)
        case .ahead: request.reviewAheadDays = UInt32(n)
        case .all: request.cram.kind = .all; request.cram.cardLimit = UInt32(n)
        }
        let before = Set(flatDecks.map(\.id))
        guard perform(nil, { try $0.customStudy(request) }) != nil else { return nil }
        guard ![.new, .review].contains(mode) else { return deck }
        return (flatDecks.first { !before.contains($0.id) } ?? flatDecks.first { $0.filtered && $0.ready > 0 })?.id ?? deck
    }
}
