import AnkiCore
import Foundation

enum CardText {
    static func title(_ note: Anki_Notes_Note) -> String {
        let text = (note.fields.first { !$0.plain.isEmpty } ?? "").plain
            .replacingOccurrences(of: #"\{\{c\d+::(.*?)(::.*?)?\}\}"#, with: "$1", options: .regularExpression)
            .readableMath
        return text.isEmpty ? L("Bild") : text
    }
}

extension String {
    /// Macht einfache Formeln in einer Textzeile lesbar.
    var readableMath: String {
        guard contains("\\") else { return self }
        var text = replacingOccurrences(of: #"\\[dt]?frac\{([^{}]*)\}\{([^{}]*)\}"#, with: "$1/$2", options: .regularExpression)
            .replacingOccurrences(of: #"\\(displaystyle|left|right|[\(\)\[\]!])"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\\[,;: ]"#, with: " ", options: .regularExpression)
        for (name, sign) in ["int": "∫", "sum": "∑", "infty": "∞", "pi": "π", "alpha": "α", "beta": "β", "sigma": "σ", "mu": "μ", "lambda": "λ", "cdot": "·", "times": "×", "leq": "≤", "geq": "≥", "neq": "≠", "approx": "≈", "to": "→", "sqrt": "√"] {
            text = text.replacingOccurrences(of: "\\\\\(name)(?![a-zA-Z])", with: sign, options: .regularExpression)
        }
        return text.replacingOccurrences(of: #"\\([a-zA-Z]+)"#, with: "$1", options: .regularExpression).replacingOccurrences(of: #"[{}]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #" {2,}"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }
}

extension Library {
    /// Wann eine Karte wieder dran ist, in einem Wort.
    func dueText(_ card: Anki_Cards_Card) -> String {
        if card.queue == -1 { return L("Ausgesetzt") }
        if card.queue < -1 { return L("Morgen") }
        if card.ctype == 0 { return L("Neu") }
        if card.queue == 1 { return L("Heute") }
        guard let timing = try? client.schedTimingToday() else { return "" }
        let days = Int(card.originalDeckID != 0 ? card.originalDue : card.due) - Int(timing.daysElapsed)
        if days <= 0 { return L("Heute") }
        if days == 1 { return L("Morgen") }
        let date = Calendar.current.date(byAdding: .day, value: days, to: .now)!
        return date.formatted(days < 300 ? .dateTime.day().month(.abbreviated) : .dateTime.month(.abbreviated).year())
    }
}
