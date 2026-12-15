import AppKit
import SwiftUI
import XCTest

/// Öffnet die echte Oberfläche in einem Fenster und wechselt Ansichten, Breiten und Panels.
/// Eine Layout-Schleife wirft in AppKit eine Ausnahme und beendet den Testlauf.
@MainActor
final class LayoutTests: XCTestCase {
    /// Der Umschalter bleibt gleich breit, egal was gewählt ist. Sonst ruckelt er beim Klicken.
    func testSwitcherKeepsItsWidth() {
        for names in [["Nach Art", "Nach Stapel"], ["30 Tage", "90 Tage", "Jahr"], ["Felder", "Vorderseite", "Rückseite", "Stil"]] {
            let sizes = names.indices.map { NSHostingView(rootView: Switcher(options: Array(names.enumerated()).map { ($0.offset, $0.element) }, selection: .constant($0))).fittingSize }
            XCTAssertEqual(Set(sizes.map(\.width)).count, 1, "\(sizes)"); XCTAssertGreaterThan(sizes[0].width, 100)
        }
    }

    func testPanelsAtEveryWidth() throws {
        let library = try Library(root: FileManager.default.temporaryDirectory.appending(path: "karto-layout-\(UUID().uuidString)"))
        Samples.install(in: library)
        NSApplication.shared.setActivationPolicy(.accessory)
        let host = NSHostingView(rootView: RootView().environment(library).frame(minWidth: 980, minHeight: 640))
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 1240, height: 800),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }

        let deck = try XCTUnwrap(library.flatDecks.first { $0.path == "Mathematik" }).id
        for width in [1240.0, 980, 1100, 1500] {
            window.setContentSize(.init(width: width, height: 800)); settle()
            for route in [Route.today, .deck(deck), .manage(deck), .options(deck), .compose, .cards, .stats, .settings, .anki, .today] {
                library.go(route); step("\(width) \(route)")
                library.showAgent = true; step("\(width) \(route) + Agent")
                library.showAgent = false; settle()
            }
            library.showAgent = true; settle()
            for route in [Route.deck(deck), .today, .cards, .stats] { library.go(route); step("\(width) \(route), Agent offen") }
            library.study(deck); settle()
            library.session = nil; settle()
            library.showAgent = false; settle()
            step("\(width) fertig, Fenster \(window.frame.width)")
        }
    }

    private func step(_ name: String) {
        FileHandle.standardError.write(Data("LAYOUT \(name)\n".utf8)); settle()
    }

    private func settle() { RunLoop.main.run(until: .now + 0.35) }
}
