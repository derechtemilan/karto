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

    init(_ g: StudyGraphs, days: Int) {
        let today = Calendar.current.startOfDay(for: .now), step = days > 90 ? 7 : 1
        buckets = (0..<(days / step)).reversed().map { bucket in
            var new = 0, review = 0, again = 0
            for offset in 0..<step { if let r = g.answers[-(bucket * step + offset)] { new += r.learn; again += r.relearn; review += r.young + r.mature + r.filtered } }
            return Bucket(date: Calendar.current.date(byAdding: .day, value: -bucket * step, to: today)!, new: new, review: review, again: again)
        }
        answers = (0..<days).reduce(0) { $0 + g.answers(on: -$1) }
        before = days > 180 ? nil : (days..<(2 * days)).reduce(0) { $0 + g.answers(on: -$1) }
        let millis = (0..<days).reduce(0) { $0 + (g.milliseconds[-$1] ?? 0) }
        minutes = Int((Double(millis) / 60_000).rounded())
        secondsPerAnswer = answers == 0 ? 8 : min(60, max(2, Double(millis) / 1000 / Double(answers)))
        let r = days > 90 ? g.year : g.month
        retention = r.passed + r.failed == 0 ? nil : Double(r.passed) / Double(r.passed + r.failed)
    }

    /// Sekunden je Antwort für Schätzungen. Überall dieselbe Grundlage: alle Stapel, letzte 30 Tage.
    var pace: Double { answers > 20 ? secondsPerAnswer : 8 }

    /// Neue Karten kommen am selben Tag mehrmals dran, deshalb zählen sie doppelt.
    func minutes(for deck: Deck) -> Int { Self.minutes(new: deck.new, learn: deck.learn, due: deck.due, seconds: secondsPerAnswer) }
    static func minutes(new: Int, learn: Int, due: Int, seconds: Double) -> Int {
        new + learn + due == 0 ? 0 : max(1, Int((Double(new * 2 + learn + due) * seconds / 60).rounded()))
    }
}

extension Int {
    var asMinutes: String { self == 1 ? L("1 Minute") : L("\(self) Minuten") }
    /// Für Schätzungen: ab zwei Stunden in Stunden, genauer ist die Zahl ohnehin nicht.
    var asEffort: String { self < 120 ? asMinutes : L("\(Int((Double(self) / 60).rounded())) Stunden") }
    var asCards: String { self == 1 ? L("1 Karte") : L("\(formatted()) Karten") }
    var asDuration: String { self >= 120 ? L("\(self / 60) Std \(self % 60) Min") : L("\(self) Min") }
}
