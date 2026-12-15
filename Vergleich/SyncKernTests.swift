#if os(macOS)
import XCTest

// Alle Sync-Tests noch einmal: der Mac mit Ankis Kern, das iPhone mit Kartos eigenem, dann getauscht und mit dem eigenen auf beiden.
final class SyncKernTests: SyncTests {
    override func core(for device: String) -> (any LearningCore)? { device == "bbbb" ? KartoLearningCore() : nil }
}
final class SyncSettingsKernTests: SyncSettingsTests {
    override func core(for device: String) -> (any LearningCore)? { device == "iphone" ? KartoLearningCore() : nil }
}
/// Umgekehrt verteilt, damit auch die Abläufe vom Mac aus durch den eigenen Kern gehen.
final class SyncKernTauschTests: SyncSettingsTests {
    override func core(for device: String) -> (any LearningCore)? { device == "mac" ? KartoLearningCore() : nil }
}
final class SyncSettingsNurKernTests: SyncSettingsTests {
    override func core(for device: String) -> (any LearningCore)? { KartoLearningCore() }
}
#endif
