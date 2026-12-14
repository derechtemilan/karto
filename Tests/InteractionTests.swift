import AnkiCore
import AppKit
import SwiftUI
import WebKit
import XCTest

/// Schickt echte Tasten- und Mausereignisse an die Oberfläche.
@MainActor
final class InteractionTests: XCTestCase {
    /// Verhält sich wie das aktive Fenster, ohne anderen Programmen den Fokus zu nehmen.
    private final class KeyWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
        override var canBecomeKey: Bool { true }
    }
    private var library: Library!
    private var window: KeyWindow!

    override func setUp() async throws {
        library = try Library(root: FileManager.default.temporaryDirectory.appending(path: "karto-klick-\(UUID().uuidString)"))
        Samples.install(in: library)
        for key in ["openDecks", "sidebarOpen", "detailOpen", "agentWidth", "sidebarWidth", "agent.claude.path", "agentProvider"] { UserDefaults.standard.removeObject(forKey: key) }
        NSApplication.shared.setActivationPolicy(.accessory)
        window = KeyWindow(contentRect: .init(x: 80, y: 80, width: 1240, height: 800), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: RootView().environment(library!).frame(minWidth: 980, minHeight: 640))
        window.orderBack(nil)
        await pause(0.6)
    }
    override func tearDown() async throws {
        Menus.shared.close()
        UserDefaults.standard.removeObject(forKey: "agent.claude.path")
        window.close(); window = nil; library = nil
    }

    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
    private func press(_ text: String, code: UInt16 = 0, _ flags: NSEvent.ModifierFlags = []) async {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                         context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
            if type == .keyDown, flags.contains(.command), window.performKeyEquivalent(with: event) { continue }
            window.sendEvent(event)
        }
        await pause(0.12)
    }
    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
        window.sendEvent(NSEvent.mouseEvent(with: type, location: .init(x: x, y: window.frame.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
    }
    private func drag(from: CGFloat, to: CGFloat, y: CGFloat = 400) async {
        mouse(.leftMouseDown, from, y); await pause(0.05)
        for step in 1...12 { mouse(.leftMouseDragged, from + (to - from) * CGFloat(step) / 12, y); await pause(0.03) }
        mouse(.leftMouseUp, to, y); await pause(0.2)
    }
    private func click(_ x: CGFloat, _ y: CGFloat) async {
        // Wie in der App: Erst prüft die Menüebene den Klick, dann die Oberfläche.
        let down = NSEvent.mouseEvent(with: .leftMouseDown, location: .init(x: x, y: window.frame.height - y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        if !RightClickArea.handle(down) { mouse(.leftMouseDown, x, y); mouse(.leftMouseUp, x, y) }
        await pause(0.35)
    }
    private func deck(_ name: String) throws -> Int64 { try XCTUnwrap(library.flatDecks.first { $0.path == name }).id }

    func testReviewKeys() async throws {
        library.study(try deck("Hauptstädte")); await pause(0.6)
        let session = try XCTUnwrap(library.session)
        await press(" ", code: 49); await pause(0.3)
        XCTAssertTrue(session.showsAnswer, "Leertaste zeigt die Antwort")
        await press("3", code: 20)
        XCTAssertEqual(session.answered, 1, "Taste 3 bewertet mit Gut")
        await press("\r", code: 36); await pause(0.3)
        XCTAssertTrue(session.showsAnswer, "Return zeigt die Antwort")
        await press(" ", code: 49)
        XCTAssertEqual(session.answered, 2, "Leertaste bewertet mit Gut")
        await press("\u{1b}", code: 53)
        XCTAssertNil(library.session, "Esc beendet das Lernen")
    }

    func testTypingInTheAgentNeverRatesCards() async throws {
        library.study(try deck("Hauptstädte")); library.showAgent = true; await pause(0.6)
        let session = try XCTUnwrap(library.session)
        session.reveal(); await pause(0.4)
        library.composing += 1; await pause(0.3)
        XCTAssertTrue(library.typing)
        for (key, code) in [("1", UInt16(18)), (" ", 49), ("3", 20)] { await press(key, code: code) }
        XCTAssertEqual(library.agent.draft, "1 3")
        XCTAssertEqual(session.answered, 0)
        await press("\u{1b}", code: 53)
        XCTAssertNotNil(library.session, "Esc verlässt nur das Eingabefeld"); XCTAssertFalse(library.typing)
        await press("3", code: 20)
        XCTAssertEqual(session.answered, 1, "Danach gelten die Tasten wieder")
    }

    /// Return schickt den Auftrag ab und startet nicht nebenbei das Lernen.
    func testReturnSendsTheRequest() async throws {
        let script = library.root.appending(path: "claude")
        try """
        #!/bin/sh
        cat > /dev/null
        echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"input_json_delta","partial_json":"{\\"message\\":\\"Hal"}}}'
        sleep 0.4
        echo '{"type":"result","is_error":false,"usage":{"output_tokens":5},"structured_output":{"message":"Hallo","create":[],"update":[],"move":[],"delete":[],"settings":[]}}'
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        Provider.claude.customPath = script.path
        library.go(.today); library.showAgent = true; await pause(0.6)
        library.composing += 1; await pause(0.3)
        await press("h", code: 4); await press("i", code: 34); await press("\r", code: 36)
        XCTAssertNil(library.session)
        XCTAssertEqual(library.agent.chat.entries.first?.text, "hi")
        await pause(0.25)
        XCTAssertEqual(library.agent.live, "Hal", "Antwort läuft live mit")
        await pause(1)
        XCTAssertEqual(library.agent.chat.entries.last?.text, "Hallo"); XCTAssertFalse(library.agent.running)
    }

    func testSidebarClicks() async throws {
        library.createDeck("Mathematik::Analysis"); library.go(.today); await pause(0.5)
        let math = try deck("Mathematik"), chapter = try deck("Mathematik::Analysis")
        await click(80, 233); XCTAssertEqual(library.route, .stats)
        await click(80, 312); XCTAssertEqual(library.session?.deckID, try deck("Hauptstädte"), "Klick beginnt sofort mit den Karten")
        XCTAssertNotNil(library.session?.queued); XCTAssertTrue(library.sidebarOpen)
        await click(80, 345); XCTAssertEqual(library.session?.deckID, math, "Wechsel wie zwischen Chats")
        await click(90, 378); XCTAssertEqual(library.route, .deck(chapter), "Leeres Kapitel zeigt die Kartenliste"); XCTAssertNil(library.session)
        await click(80, 345); XCTAssertEqual(library.session?.deckID, math)
        await click(80, 345); await click(90, 378); XCTAssertEqual(library.session?.deckID, math, "Zweiter Klick klappt die Kapitel zu")
        await click(80, 775); XCTAssertEqual(library.route, .settings)
        await press("\u{1b}", code: 53); XCTAssertEqual(library.route, .deck(chapter))
        await click(229, 26); XCTAssertFalse(library.sidebarOpen)
        await click(96, 26); XCTAssertTrue(library.sidebarOpen)
        await click(1213, 26); XCTAssertTrue(library.showAgent)
        await click(1213, 26); XCTAssertFalse(library.showAgent)
    }

    /// Scrollbereiche dürfen die Kopfzeile nicht verdecken.
    func testHeaderButtonsWorkOnEveryPage() async throws {
        for route in [Route.today, .cards, .stats, .settings, .deck(try deck("Mathematik"))] {
            library.go(route); await pause(0.5)
            let target = window.contentView!.superview!.hitTest(.init(x: 1213, y: window.frame.height - 26))
            XCTAssertFalse(target is NSScrollView || String(describing: type(of: target!)).contains("Scroll"), "\(route): \(type(of: target!))")
            await click(1213, 26); XCTAssertTrue(library.showAgent, "\(route) öffnen")
            library.agent.chat.entries = [.init(role: .user, text: "Hallo")]; await pause(0.3)
            await click(1213, 26); XCTAssertFalse(library.showAgent, "\(route) schließen")
            library.agent.newChat()
        }
    }

    func testOwnMenus() async throws {
        let math = try deck("Mathematik")
        library.go(.deck(math)); await pause(0.5)
        var ran = ""
        Menus.shared.show([.item("Eins", keys: "E") { ran = "eins" }, .divider, .menu("Mehr") { MenuEntry.item("Innen") { ran = "innen" } }, .item("Aus", enabled: false) { ran = "aus" }], at: .init(x: 600, y: 300, width: 30, height: 30), owner: UUID())
        await pause(0.3)
        func key(_ text: String, _ code: UInt16) -> Bool {
            Menus.shared.handle(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!)
        }
        XCTAssertTrue(key("", 125)); XCTAssertEqual(Menus.shared.row, 0)
        _ = key("", 125); XCTAssertEqual(Menus.shared.row, 2, "Trennlinie wird übersprungen")
        _ = key("", 125); XCTAssertEqual(Menus.shared.row, 2, "Gesperrtes auch")
        _ = key("", 124); await pause(0.2); _ = key("\r", 36); XCTAssertEqual(ran, "innen"); XCTAssertNil(Menus.shared.owner)
        Menus.shared.show([.item("Eins", keys: "E") { ran = "eins" }], at: .init(x: 600, y: 300, width: 30, height: 30), owner: UUID()); await pause(0.3)
        _ = key("e", 14); XCTAssertEqual(ran, "eins")
        Menus.shared.show([.item("Eins") { ran = "nein" }], at: .init(x: 600, y: 300, width: 30, height: 30), owner: UUID()); await pause(0.3)
        await click(300, 600); XCTAssertNil(Menus.shared.owner, "Klick daneben schließt"); XCTAssertEqual(ran, "eins")
        XCTAssertFalse(key("x", 7), "Ohne Menü bleiben Tasten frei")
    }

    func testRightClick() async throws {
        library.go(.today); await pause(0.3)
        func right(_ x: CGFloat, _ y: CGFloat) -> Bool {
            RightClickArea.handle(NSEvent.mouseEvent(with: .rightMouseDown, location: .init(x: x, y: window.frame.height - y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
        }
        XCTAssertTrue(right(80, 345)); await pause(0.3)
        XCTAssertEqual(Menus.shared.entries.first?.title, "Lernen")
        await click(130, 395)
        XCTAssertNil(Menus.shared.owner); XCTAssertEqual(library.route, .deck(try deck("Mathematik")), "Zweiter Eintrag: Karten verwalten")
        await pause(0.4)
        XCTAssertTrue(right(420, 150 + 36)); XCTAssertEqual(library.selection.count, 1); XCTAssertEqual(Menus.shared.entries.first?.title, "Bearbeiten")
        Menus.shared.close(); XCTAssertFalse(right(700, 26))
    }

    func testResizingColumns() async throws {
        library.showAgent = true; await pause(0.4)
        await drag(from: 879.5, to: 779.5)
        XCTAssertEqual(UserDefaults.standard.double(forKey: "agentWidth"), 460, accuracy: 12)
        await drag(from: 256.5, to: 306.5)
        XCTAssertEqual(UserDefaults.standard.double(forKey: "sidebarWidth"), 306, accuracy: 12)
    }

    func testEditorTypingAndImage() async throws {
        let id = try deck("Mathematik")
        library.go(.deck(id)); await pause(0.4)
        let card = try library.search("deck:Mathematik", sort: "noteCrt", reverse: false)[0], noteID = try XCTUnwrap(library.card(card)).noteID
        let controller = FieldEditorController(library: library)
        var fields: [String] = []
        controller.onChange = { fields = $0 }
        let host = NSWindow(contentRect: .init(x: 80, y: 80, width: 500, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false; host.contentView = controller.web; host.orderBack(nil); defer { host.close() }
        let note = try XCTUnwrap(library.note(noteID))
        controller.load(names: ["Vorderseite", "Rückseite"], values: note.fields, key: "a"); await pause(1)
        _ = try await controller.web.evaluateJavaScript("els[0].focus();getSelection().selectAllChildren(els[0]);getSelection().collapseToEnd();document.execCommand('insertText',false,' & mehr');0")
        await pause(0.2)
        XCTAssertTrue(fields.first?.hasSuffix(" &amp; mehr") == true, "\(fields)")
        controller.command("cloze"); await pause(0.2)
        XCTAssertTrue(fields.first?.contains("{{c1::}}") == true, "\(fields)")
        // Ein Bild aus der Zwischenablage landet in den Medien und als Verweis im Feld.
        let png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
        _ = try await controller.web.evaluateJavaScript("last=els[1];post({image:'\(png)',ext:'png'});0"); await pause(0.5)
        XCTAssertTrue(fields.last?.contains("<img src=\"karto-") == true, "\(fields)")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: library.mediaFolder.path).filter { $0.hasSuffix(".png") }.count, 1)
    }
}
