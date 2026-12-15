import Foundation

/// Wählt den Lernkern. Auf dem iPhone läuft Kartos eigener, auf dem Mac Ankis.
enum Cores {
    #if DEBUG && !KARTO_KERN
    nonisolated(unsafe) static var other: (() throws -> any LearningCore)?
    #endif
    static func make() throws -> any LearningCore {
        #if KARTO_KERN
        KartoLearningCore()
        #else
        #if DEBUG
        // Die gemeinsamen Tests laufen auf dem Mac auch mit dem eigenen Kern.
        if let other { return try other() }
        #endif
        return try AnkiLearningCore(languages: Language.anki)
        #endif
    }
}
