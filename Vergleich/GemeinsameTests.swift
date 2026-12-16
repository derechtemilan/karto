#if os(macOS)
import XCTest

/// Die geteilten Tests noch einmal, diesmal mit dem eigenen Kern.
final class ExamKernTests: ExamTests {
    override func setUp() async throws { Cores.other = { KartoLearningCore() } }
    override func tearDown() async throws { Cores.other = KernWahl.usual }
}

@MainActor
final class LibraryKernTests: XCTestCase {
    override func setUp() async throws { Cores.other = { KartoLearningCore() } }
    override func tearDown() async throws { Cores.other = KernWahl.usual }

    func testReviewSession() throws { try LibraryTests().testReviewSession() }
    func testEveryDeckOption() throws { try LibraryTests().testEveryDeckOption() }
    func testLimitOnlyForThisDeck() throws { try LibraryTests().testLimitOnlyForThisDeck() }
    func testArchive() throws { try LibraryTests().testArchive() }
}
#endif
