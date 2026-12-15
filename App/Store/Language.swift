import Foundation

/// Text in der Sprache der App. Der deutsche Text ist zugleich der Schlüssel in Localizable.xcstrings.
/// SwiftUI übersetzt feste Texte in `Text("…")` oder `Button("…")` selbst. L() ist für alles, was als String weitergereicht wird.
func L(_ text: String.LocalizationValue) -> String { String(localized: text) }

enum Language {
    /// Sprache, in der die App gerade läuft: "de" oder "en".
    static let current = Bundle.main.preferredLocalizations.first.map { String($0.prefix(2)) } ?? "de"
    /// Name der Sprache für den Auftrag an den Agenten, der auf Deutsch geschrieben ist.
    static let name = current == "de" ? "Deutsch" : "Englisch"
    /// Für Ankis Kern, zum Beispiel Abstände, Fehler und die Namen neuer Notiztypen.
    static let anki = current == "de" ? ["de", "en"] : ["en"]
}

/// Wörter, die im Deutschen gleich lauten, im Englischen aber nicht.
enum Word {
    /// Karten im Lernschritt, neben Neu und Fällig.
    static var learning: String { String(localized: "wort.lernkarten", defaultValue: "Lernen") }
    /// Überschrift über mehreren Stapeln.
    static var decks: String { String(localized: "wort.stapel", defaultValue: "Stapel") }
    /// Hinter einer Zahl, mitten im Satz.
    static func card(_ n: Int) -> String { n == 1 ? String(localized: "wort.karte", defaultValue: "Karte") : String(localized: "wort.karten", defaultValue: "Karten") }
    static func day(_ n: Int) -> String { n == 1 ? String(localized: "wort.tag", defaultValue: "Tag") : String(localized: "wort.tage", defaultValue: "Tage") }
    /// Schlagwort an einer Notiz.
    static var tag: String { String(localized: "wort.schlagwort", defaultValue: "Tag") }
    /// Optionen, die sich mehrere Stapel teilen.
    static var preset: String { String(localized: "wort.optionsprofil", defaultValue: "Profil") }
}
