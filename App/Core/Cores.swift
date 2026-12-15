import Foundation

/// Wählt den Lernkern.
enum Cores {
    static func make() throws -> any LearningCore { try AnkiLearningCore(languages: Language.anki) }
}
