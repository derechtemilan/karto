import AppKit
import SwiftUI
import XCTest

/// Öffnet die echte Oberfläche in einem Fenster und wechselt Ansichten, Breiten und Panels.
/// Eine Layout-Schleife wirft in AppKit eine Ausnahme und beendet den Testlauf.
@MainActor
final class LayoutTests: XCTestCase {
    func testPanelsAtEveryWidth() throws {
        let library = try Library(root: FileManager.default.temporaryDirectory.appending(path: "karto-layout-\(UUID().uuidString)"))
        Samples.install(in: library)
        NSApplication.shared.setActivationPolicy(.accessory)
        let host = NSHostingView(rootView: RootView().environment(library).frame(minWidth: 980, minHeight: 640))
        host.sceneBridgingOptions = .all
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 1240, height: 800),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }

        let deck = try XCTUnwrap(library.flatDecks.first { $0.path == "Mathematik" }).id
        for width in [1240.0, 980, 1100, 1500] {
            window.setContentSize(.init(width: width, height: 800)); settle()
            for route in [Route.today, .deck(deck), .cards, .stats, .deck(deck), .today] {
                library.route = route; step("\(width) \(route)")
                library.showAgent = true; step("\(width) \(route) + Agent")
                library.showAgent = false; settle()
            }
            library.showAgent = true; settle()
            for route in [Route.deck(deck), .today, .cards, .stats] { library.route = route; step("\(width) \(route), Agent offen") }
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
