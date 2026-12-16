#if os(macOS)
import Foundation

/// Mit TEST_RUNNER_KARTO_KERN=karto läuft die ganze Testreihe mit dem eigenen Kern statt mit Ankis. XCTest legt diese Klasse beim Laden an.
@objc(KernWahl)
final class KernWahl: NSObject {
    static let usual: (() throws -> any AppCore)? = ProcessInfo.processInfo.environment["KARTO_KERN"] == "karto" ? { KartoLearningCore() } : nil
    override init() { super.init(); Cores.other = Self.usual }
}
#endif
