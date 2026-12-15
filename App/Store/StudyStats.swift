import AnkiCore
import Foundation

/// Auswertung der Antworten eines Zeitraums.
struct StudyStats {
    struct Bucket: Identifiable { let date: Date; let new: Int, review: Int, again: Int; var id: Date { date }; var total: Int { new + review + again } }
    let buckets: [Bucket]
    let answers: Int, minutes: Int
    /// Antworten im gleich langen Zeitraum davor, sofern die Daten so weit reichen.
    let before: Int?
    let retention: Double?
    let secondsPerAnswer: Double

    init(_ g: Anki_Stats_GraphsResponse, days: Int) {
        let today = Calendar.current.startOfDay(for: .now), step = days > 90 ? 7 : 1
        func day(_ offset: Int) -> Anki_Stats_GraphsResponse.ReviewCountsAndTimes.Reviews? { g.reviews.count[Int32(-offset)] }
        buckets = (0..<(days / step)).reversed().map { bucket in
            var new = 0, review = 0, again = 0
            for offset in 0..<step { if let r = day(bucket * step + offset) { new += Int(r.learn); again += Int(r.relearn); review += Int(r.young + r.mature + r.filtered) } }
            return Bucket(date: Calendar.current.date(byAdding: .day, value: -bucket * step, to: today)!, new: new, review: review, again: again)
        }
        func sum(_ r: Anki_Stats_GraphsResponse.ReviewCountsAndTimes.Reviews?) -> Int { r.map { Int($0.learn) + Int($0.relearn) + Int($0.young) + Int($0.mature) + Int($0.filtered) } ?? 0 }
        answers = (0..<days).reduce(0) { $0 + sum(day($1)) }
        before = days > 180 ? nil : (days..<(2 * days)).reduce(0) { $0 + sum(day($1)) }
        let millis = (0..<days).reduce(0) { $0 + sum(g.reviews.time[Int32(-$1)]) }
        minutes = Int((Double(millis) / 60_000).rounded())
        secondsPerAnswer = answers == 0 ? 8 : min(60, max(2, Double(millis) / 1000 / Double(answers)))
        let r = days > 90 ? g.trueRetention.year : g.trueRetention.month
        let passed = Int(r.youngPassed + r.maturePassed), all = passed + Int(r.youngFailed + r.matureFailed)
        retention = all == 0 ? nil : Double(passed) / Double(all)
    }

    /// Sekunden je Antwort für Schätzungen. Überall dieselbe Grundlage: alle Stapel, letzte 30 Tage.
    var pace: Double { answers > 20 ? secondsPerAnswer : 8 }

    /// Neue Karten kommen am selben Tag mehrmals dran, deshalb zählen sie doppelt.
    func minutes(for deck: Deck) -> Int { Self.minutes(new: deck.new, learn: deck.learn, due: deck.due, seconds: secondsPerAnswer) }
    static func minutes(new: Int, learn: Int, due: Int, seconds: Double) -> Int {
        new + learn + due == 0 ? 0 : max(1, Int((Double(new * 2 + learn + due) * seconds / 60).rounded()))
    }
}

extension Anki_Stats_GraphsResponse {
    /// Antworten an einem Tag, 0 ist heute, -1 gestern.
    func answers(on day: Int) -> Int {
        guard let r = reviews.count[Int32(day)] else { return 0 }
        return Int(r.learn + r.relearn + r.young + r.mature + r.filtered)
    }
    /// Tage in Folge. Heute zählt erst mit, wenn schon gelernt wurde.
    var streak: Int {
        var day = answers(on: 0) > 0 ? 0 : -1, n = 0
        while answers(on: day) > 0 { n += 1; day -= 1 }
        return n
    }
}

extension Int {
    var asMinutes: String { self == 1 ? L("1 Minute") : L("\(self) Minuten") }
    var asCards: String { self == 1 ? L("1 Karte") : L("\(formatted()) Karten") }
    var asDuration: String { self >= 120 ? L("\(self / 60) Std \(self % 60) Min") : L("\(self) Min") }
}
