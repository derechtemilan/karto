import AppKit
import SwiftUI
import WebKit
import XCTest

/// Misst mit einer großen Sammlung. Läuft nur mit TEST_RUNNER_KARTO_SPEED=<Ordner mit Sammlung>.
@MainActor
final class SpeedTests: XCTestCase {
    func testAllCards() async throws {
        guard let source = ProcessInfo.processInfo.environment["KARTO_SPEED"] else { throw XCTSkip("Nur auf Wunsch") }
        let root = FileManager.default.temporaryDirectory.appending(path: "karto-tempo-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.copyItem(atPath: source, toPath: root.path)
        let library = try Library(root: root)
        func time(_ name: String, _ work: () throws -> Void) rethrows { let t = ContinuousClock.now; try work(); print("TEMPO \(name): \(t.duration(to: .now).formatted(.units(allowed: [.milliseconds], fractionalPart: .show(length: 1))))") }
        var ids: [Int64] = []
        try time("Suche alle") { ids = try library.search("", sort: "noteCrt", reverse: true) }
        try time("Suche alle nochmal") { ids = try library.search("", sort: "noteCrt", reverse: true) }
        print("TEMPO Karten", ids.count)
        time("30 Karten+Notizen+Titel") { for id in ids.prefix(30) { if let c = library.card(id), let n = library.note(c.noteID) { _ = CardText.title(n) } } }
        time("Vorschau rendern") { _ = try? CardRenderer.render(card: ids[0], library: library) }

        NSApplication.shared.setActivationPolicy(.accessory)
        let window = NSWindow(contentRect: .init(x: 60, y: 60, width: 1400, height: 860), styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = NSHostingView(rootView: RootView().environment(library)); window.orderBack(nil); defer { window.close() }
        try await Task.sleep(for: .seconds(2))
        // Jede Seite zweimal: beim ersten Mal kalt, danach warm.
        let big = try XCTUnwrap(library.decks.max { $0.total < $1.total }).id
        let pages: [(String, Route)] = [("Heute", .today), ("Alle Karten", .cards), ("Analyse", .stats), ("Stapel", .deck(big)), ("Karten verwalten", .manage(big)), ("Stapeloptionen", .options(big)), ("Neue Karte", .compose), ("Anki-Import", .anki), ("Einstellungen", .settings)]
        for (name, route) in pages {
            for round in 1...2 {
                library.go(route == .today ? .settings : .today); try await Task.sleep(for: .seconds(1))
                if round == 1, ["Alle Karten", "Stapeloptionen"].contains(name) { try await profile(name) }
                try await stalls("Seite \(name) \(round)") { library.go(route) }
            }
        }
        library.go(.today); try await Task.sleep(for: .seconds(1))
        try await stalls("Lernen starten") { library.study(big) }
        try await stalls("Antwort zeigen") { library.session?.reveal() }
        try await stalls("Antwort bewerten") { library.session?.answer(.good) }
        library.go(.today); try await Task.sleep(for: .seconds(1))
        try await stalls("Agent öffnen") { library.showAgent = true }
        library.showAgent = false
        try await stalls("Suche öffnen") { library.showPalette = true }
        library.showPalette = false

        library.go(.cards); try await Task.sleep(for: .seconds(3))
        for i in [5, 40, 41, 42] {
            try await stalls("Andere Karte \(i)") { library.selection = [ids[i]] }
        }
        for i in [100, 101, 102, 900] { try await preview(ids[i], library, window) }
        try await stalls("Sortieren") { UserDefaults.standard.set("noteFld", forKey: "sort") }
        UserDefaults.standard.removeObject(forKey: "sort"); try await Task.sleep(for: .seconds(3))
        try await stalls("Neu laden") { library.reload() }
    }

    private func profile(_ name: String) async throws {
        guard let folder = ProcessInfo.processInfo.environment["KARTO_PROFILE"] else { return }
        let p = Process(); p.executableURL = URL(filePath: "/usr/bin/sample"); p.arguments = ["\(ProcessInfo.processInfo.processIdentifier)", "2", "1", "-file", "\(folder)/\(name).txt"]
        try p.run(); try await Task.sleep(for: .seconds(0.8))
    }

    /// Zeit, bis die Vorschau die neue Karte wirklich zeigt.
    private func preview(_ id: Int64, _ library: Library, _ window: NSWindow) async throws {
        func find(_ view: NSView) -> WKWebView? { view as? WKWebView ?? view.subviews.lazy.compactMap(find).first }
        guard let web = window.contentView.flatMap(find) else { print("TEMPO Vorschau: keine Webansicht"); return }
        let before = web.url; let start = ContinuousClock.now; library.selection = [id]
        var shown: Duration?
        while start.duration(to: .now) < .seconds(4) {
            try await Task.sleep(for: .milliseconds(4))
            if web.url != before, let state = try? await web.evaluateJavaScript("location.search + document.readyState") as? String, state == "?" + (web.url?.query() ?? "") + "complete" { shown = start.duration(to: .now); break }
        }
        print("TEMPO Vorschau \(id % 1000): fertig nach \(shown.map { Int($0 / .milliseconds(1)) } ?? -1) ms"); try await Task.sleep(for: .seconds(0.5))
    }

    /// Wie lange die Oberfläche nach einer Aktion steht.
    private func stalls(_ name: String, _ action: () -> Void) async throws {
        let start = ContinuousClock.now; var last = start, gaps: [Duration] = []
        action()
        while start.duration(to: .now) < .seconds(2.5) {
            try await Task.sleep(for: .milliseconds(4))
            let now = ContinuousClock.now, gap = last.duration(to: now); last = now
            if gap > .milliseconds(25) { gaps.append(gap) }
        }
        func ms(_ d: Duration) -> Int { Int(d / .milliseconds(1)) }
        print("TEMPO \(name): blockiert \(gaps.map(ms).reduce(0, +)) ms, Stücke \(gaps.map(ms))")
    }
}
