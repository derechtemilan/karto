import Foundation

/// Was die Widgets zeigen. Die App schreibt es in den gemeinsamen Ordner, das Widget liest nur.
struct WidgetSnapshot: Codable, Equatable {
    struct Day: Codable, Equatable {
        let start: Date
        let new: Int, learn: Int, due: Int, minutes: Int
        /// Die wichtigsten Stapel, in der Reihenfolge der Startseite. Fehlt in Dateien älterer Versionen.
        var decks: [Deck]?
        var left: Int { new + learn + due }
    }
    struct Deck: Codable, Equatable { let name: String; let left: Int }
    /// Heute und die nächsten Tage. So stimmen die Zahlen morgens auch dann, wenn die App noch nicht offen war.
    let days: [Day]
    /// Antworten je Tag, heute zuerst.
    let answers: [Int]
    /// Anteil gewusster Wiederholungen der letzten 30 Tage.
    let retention: Double?

    static let group = "group.app.karto"
    private static var file: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appending(path: "widget.json") }
    static func read() -> WidgetSnapshot? {
        file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(WidgetSnapshot.self, from: $0) }
    }
    /// Sagt, ob sich etwas geändert hat.
    func write() throws -> Bool {
        guard let file = Self.file, Self.read() != self else { return false }
        // Das Widget liest auch bei gesperrtem iPhone.
        try JSONEncoder().encode(self).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return true
    }

    /// Dieselben Daten aus Sicht eines späteren Tages. Bis die App wieder offen war, kamen keine Antworten dazu.
    func seen(from index: Int) -> WidgetSnapshot {
        WidgetSnapshot(days: Array(days.dropFirst(index)), answers: Array(repeating: 0, count: index) + answers, retention: retention)
    }
    /// Tage in Folge. Heute zählt erst mit, wenn schon gelernt wurde.
    var streak: Int { answers.dropFirst(answers.first ?? 0 > 0 ? 0 : 1).prefix { $0 > 0 }.count }
    var month: Int { answers.prefix(30).reduce(0, +) }
}
