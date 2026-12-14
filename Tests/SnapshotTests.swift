import AppKit
import SwiftUI
import XCTest

/// Fotografiert die Oberfläche. Läuft nur mit TEST_RUNNER_KARTO_SHOTS=<Ordner> und TEST_RUNNER_KARTO_DEMO=<Sammlung>.
@MainActor
final class SnapshotTests: XCTestCase {
    private typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

    func testShots() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let folder = env["KARTO_SHOTS"], let demo = env["KARTO_DEMO"] else { throw XCTSkip("Nur auf Wunsch") }
        let only = env["KARTO_ONLY"]?.split(separator: ",").map(String.init)
        let root = FileManager.default.temporaryDirectory.appending(path: "karto-shots-\(UUID().uuidString)")
        try FileManager.default.copyItem(atPath: demo, toPath: root.path)
        for key in ["openDecks", "detailOpen", "sidebarOpen", "agentWidth", "sidebarWidth", "detailWidth"] { UserDefaults.standard.removeObject(forKey: key) }
        let library = try Library(root: root)
        NSApplication.shared.setActivationPolicy(.accessory)
        let host = NSHostingView(rootView: RootView().environment(library).frame(minWidth: 980, minHeight: 640))
        let window = NSWindow(contentRect: .init(x: 60, y: 60, width: 1240, height: 800), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host; window.orderBack(nil)
        defer { window.close() }

        // Für öffentliche Bilder bleiben nur die Beispielstapel.
        if env["KARTO_SAMPLES"] != nil { for deck in library.decks where !["Hauptstädte", "Mathematik"].contains(deck.name) { library.deleteDeck(deck.id) }; library.toast = nil }
        let decks = library.decks
        let big = try XCTUnwrap(decks.max { $0.total < $1.total }), math = decks.first { $0.name == "Mathematik" } ?? big
        let scenes: [(String, CGFloat, () async -> Void)] = [
            ("heute", 1240, { library.go(.today) }),
            ("heute-agent", 1240, { library.go(.today); library.showAgent = true }),
            ("stapel", 1240, { library.go(.deck(big.id)) }),
            ("stapel-agent", 1240, { library.go(.deck(big.id)); library.showAgent = true }),
            ("unterstapel", 1240, { library.go(.deck(big.children?.first?.id ?? big.id)) }),
            ("karten-schmal", 980, { library.go(.cards); library.showAgent = true }),
            ("frage", 1240, { library.study(big.id) }),
            ("antwort", 1240, { library.study(big.id); try? await Task.sleep(for: .seconds(1)); library.session?.reveal() }),
            ("antwort-agent", 1100, { library.study(big.id); library.showAgent = true; try? await Task.sleep(for: .seconds(1)); library.session?.reveal() }),
            ("mathe", 1240, { library.study(math.id); try? await Task.sleep(for: .seconds(1)); library.session?.reveal() }),
            ("analyse", 1240, { library.go(.stats) }),
            ("analyse-hoch", 1240, { library.go(.stats); window.setContentSize(.init(width: 1240, height: 1300)) }),
            ("einstellungen", 1240, { library.settingsPage = .learning; library.go(.settings) }),
            ("einstellungen-agent", 1240, { library.settingsPage = .agent; library.go(.settings); library.showAgent = true; await library.agent.check() }),
            ("chat-vorschlag", 1240, {
                library.go(.deck(math.id)); library.showAgent = true
                let ids = library.noteIDs(for: (try? library.search("deck:Mathematik", sort: "noteCrt", reverse: false)) ?? [])
                library.agent.newChat()
                library.agent.chat.title = "Ableitungen ergänzen"
                library.agent.chat.entries = [.init(role: .user, text: "Erstelle zwei Karten zu Ableitungen und mach die erste Karte klarer", files: ["Skript Analysis.pdf"])]
                library.agent.chat.entries.append(.init(role: .agent, text: "Klar, ich sehe mir deine vier Karten an.", tokens: 1840, model: "Sonnet", provider: "claude"))
                library.agent.propose(Changeset(message: "Ich habe zwei Karten zu **Potenz- und Kettenregel** vorgeschlagen und eine Karte klarer formuliert.",
                    create: [.init(deck: "Mathematik", notetype: library.noteTypes.first { $0.name == "Einfach" }?.name ?? "", fields: ["Wie lautet die Potenzregel?", "Aus x hoch n wird n mal x hoch n minus 1"], tags: []),
                             .init(deck: "Mathematik", notetype: "Einfach", fields: ["Wie lautet die Kettenregel?", "Äußere Ableitung mal innere Ableitung"], tags: [])],
                    update: [.init(note_id: String(ids.first ?? 0), fields: ["Was ist die Ableitung von ln(x)?", "1/x"], tags: [])],
                    delete: ids.last.map { [String($0)] } ?? []), allowed: Set(ids))
            }),
            ("chat-einstellungen", 1240, {
                library.settingsPage = .learning; library.go(.settings); library.showAgent = true; library.agent.newChat()
                library.agent.chat.title = "Lernpensum anpassen"
                library.agent.chat.entries = [.init(role: .user, text: "Ich habe am Tag etwa 20 Minuten. Passe mein Lernpensum an.")]
                let id = library.agent.propose(Changeset(message: "Mit 12 neuen Karten am Tag landest du bei etwa 20 Minuten. Ich würde die Zielquote leicht senken.\n- weniger Wiederholungen\n- kaum mehr Vergessen",
                    settings: [.init(key: "new_per_day", deck: big.path, value: "12"), .init(key: "desired_retention", deck: big.path, value: "0.88")]), allowed: [])
                library.agent.apply(id, library: library); library.toast = nil
            }),
            ("chat-fehler", 1240, {
                library.go(.stats); library.showAgent = true; library.agent.newChat(); library.agent.chat.title = "Schwächen"
                library.agent.chat.entries = [.init(role: .user, text: "Wo bin ich gerade schwach?"), .init(role: .failure, text: "Grok ist nicht angemeldet. Im Terminal „grok login“ ausführen.")]
            }),
            ("gescrollt", 1240, {
                library.go(.cards); library.showAgent = true; library.agent.chat.title = "Ein langer Chat mit viel Inhalt"
                library.agent.chat.entries = (1...14).flatMap { [.init(role: .user, text: "Frage \($0)"), .init(role: .agent, text: "Antwort \($0) mit etwas mehr Text, damit es etwas zu scrollen gibt.", provider: "claude")] }
                try? await Task.sleep(for: .seconds(0.6))
                func visit(_ view: NSView) { if let scroll = view as? NSScrollView { scroll.contentView.scroll(to: .init(x: 0, y: scroll.contentView.bounds.minY + 130)); scroll.reflectScrolledClipView(scroll.contentView) }; view.subviews.forEach(visit) }
                visit(window.contentView!)
            }),
            ("gescrollt-analyse", 1240, {
                library.go(.stats); try? await Task.sleep(for: .seconds(0.8))
                func visit(_ view: NSView) { if let scroll = view as? NSScrollView { scroll.contentView.scroll(to: .init(x: 0, y: 260)); scroll.reflectScrolledClipView(scroll.contentView) }; view.subviews.forEach(visit) }
                visit(window.contentView!)
            }),
            ("menue-stapel", 1240, {
                library.go(.today); try? await Task.sleep(for: .seconds(0.3))
                Menus.shared.show(library.menu(for: big, delete: {}), at: .init(x: 216, y: 333, width: 26, height: 24), owner: UUID()); Menus.shared.row = 4
            }),
            ("menue-markierung", 1240, {
                library.study(big.id); try? await Task.sleep(for: .seconds(0.5))
                Menus.shared.show([.item("Bearbeiten", keys: "E", glyph: .edit) {}, .item("Mit Agent überarbeiten", keys: "A", glyph: .agent) {}, .menu("Markierung", glyph: .flag) { library.flagMenu(current: 2) { _ in } }, .divider, .item("Aussetzen", keys: "S", glyph: .pause) {}, .item("Löschen", keys: "⌫", destructive: true, glyph: .delete) {}], at: .init(x: 1160, y: 11, width: 30, height: 30), owner: UUID())
                Menus.shared.row = 2; Menus.shared.open = 2; Menus.shared.subrow = 2
            }),
            ("palette", 1240, { library.go(.today); library.showPalette = true }),
            ("neue-karte", 1240, { library.go(.today); library.sheet = .addNote(deck: big.id) }),
        ]
        for dark in [true, false] {
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            for (name, width, prepare) in scenes where only.map({ $0.contains { name.hasPrefix($0) } }) ?? true {
                Menus.shared.close(); library.session = nil; library.agent.newChat(); library.showAgent = false; library.showPalette = false; library.sheet = nil
                window.setContentSize(.init(width: width, height: 800))
                await prepare()
                try await Task.sleep(for: .seconds(0.3))
                keepDrawing(window)
                try await Task.sleep(for: .seconds(1.4))
                let target = window.attachedSheet ?? window
                try shoot(target).write(to: URL(filePath: folder).appending(path: "\(name)-\(dark ? "dunkel" : "hell").png"))
                if let sheet = window.attachedSheet { window.endSheet(sheet); library.sheet = nil; try await Task.sleep(for: .seconds(0.5)) }
            }
        }
        XCTAssertNil(library.errorMessage)
    }

    /// Verdeckte Webansichten zeichnen sonst nicht.
    private func keepDrawing(_ window: NSWindow) {
        func visit(_ view: NSView) {
            let off = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
            if view.responds(to: off), let method = view.method(for: off) {
                unsafeBitCast(method, to: (@convention(c) (NSObject, Selector, Bool) -> Void).self)(view, off, false)
            }
            view.subviews.forEach(visit)
        }
        (window.attachedSheet ?? window).contentView.map(visit)
    }

    /// Eigene Fenster darf jede App abbilden, auch die Webansichten darin.
    private func shoot(_ window: NSWindow) throws -> Data {
        let symbol = try XCTUnwrap(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"))
        let capture = unsafeBitCast(symbol, to: Capture.self)
        let image = try XCTUnwrap(capture(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0)).takeRetainedValue()
        return try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }
}
