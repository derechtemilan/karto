import Foundation

/// Wählt den Lernkern. Die Fassung „Karto Kern“ nutzt den eigenen, alle anderen Ankis.
enum Cores {
    static func make() throws -> any LearningCore {
        #if KARTO_KERN
        try KartoLearningCore(languages: Language.anki)
        #else
        try AnkiLearningCore(languages: Language.anki)
        #endif
    }
}
