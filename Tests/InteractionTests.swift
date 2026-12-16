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
        Account.shared = Account(file: library.root.appending(path: "konto.json")) { _ in throw URLError(.notConnectedToInternet) }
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
            if type == .keyDown, library.agent.handlePopup(event) { continue }
            if type == .keyDown, flags.contains(.command), window.performKeyEquivalent(with: event) { continue }
            window.sendEvent(event)
        }
        await pause(0.12)
    }
    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ flags: NSEvent.ModifierFlags = []) {
        window.sendEvent(NSEvent.mouseEvent(with: type, location: .init(x: x, y: window.frame.height - y), modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
    }
    private func drag(from: CGFloat, to: CGFloat, y: CGFloat = 400) async {
        mouse(.leftMouseDown, from, y); await pause(0.05)
        for step in 1...12 { mouse(.leftMouseDragged, from + (to - from) * CGFloat(step) / 12, y); await pause(0.03) }
        mouse(.leftMouseUp, to, y); await pause(0.2)
    }
    private func click(_ x: CGFloat, _ y: CGFloat) async {
        // Wie in der App: Erst prüft die Menüebene den Klick, dann die Oberfläche.
        let down = NSEvent.mouseEvent(with: .leftMouseDown, location: .init(x: x, y: window.frame.height - y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        if !library.agent.handlePopup(down), !Menus.shared.handleMouse(down), !RightClickArea.handle(down) { mouse(.leftMouseDown, x, y); mouse(.leftMouseUp, x, y) }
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

    /// Umschalttaste wählt einen Bereich, Befehlstaste einzelne Stapel. Das Menü gilt dann für alle.
    func testMarkingDecks() async throws {
        for name in ["A", "B", "C", "D"] { library.createDeck(name) }
        library.createDeck("A::Kapitel"); library.go(.today); await pause(0.5)
        func marked() -> [String] { library.markedDecks.map(\.path) }
        func with(_ flags: NSEvent.ModifierFlags, _ y: CGFloat) async { mouse(.leftMouseDown, 60, y, flags); mouse(.leftMouseUp, 60, y, flags); await pause(0.35) }
        // Zeilen: A, B, C, D, Hauptstädte, Mathematik
        await click(60, 356); XCTAssertEqual(library.route, .deck(try deck("B")))
        await with(.shift, 424); XCTAssertEqual(marked(), ["B", "C", "D"]); XCTAssertEqual(library.route, .deck(try deck("B")), "Markieren öffnet nichts")
        await with(.shift, 390); XCTAssertEqual(marked(), ["B", "C"], "Der Anfang bleibt stehen")
        await with(.command, 458); XCTAssertEqual(marked(), ["B", "C", "Hauptstädte"])
        await with(.command, 390); XCTAssertEqual(marked(), ["B", "Hauptstädte"])
        XCTAssertEqual(library.rowMenu(for: try XCTUnwrap(library.deck(try deck("B")))).filter { $0.kind == .item }.map(\.title), ["2 verschieben", "Profil für 2 festlegen", "2 archivieren", "2 löschen"])
        await press("\u{1b}", code: 53); XCTAssertTrue(library.marked.isEmpty, "Esc hebt die Auswahl auf")
        await with(.shift, 424); await click(60, 322)
        XCTAssertTrue(library.marked.isEmpty); XCTAssertEqual(library.route, .deck(try deck("A")), "Ein einfacher Klick öffnet wieder")
        XCTAssertNil(library.errorMessage)
    }

    /// Ein Klick auf die Prüfung führt von der Startseite zum Stapel und dort zum Ändern.
    func testExamCardOpensTheDeck() async throws {
        let math = try deck("Mathematik")
        library.setExam(Exam(deck: math, date: library.studyDay.addingTimeInterval(86_400 * 9))); library.go(.cards); library.go(.today); await pause(0.8)
        await click(700, 186); XCTAssertEqual(library.route, .deck(math))
        await pause(0.5); await click(700, 350)
        guard case .exam(math) = library.sheet else { return XCTFail("Termin ändern") }
        library.sheet = nil; XCTAssertNil(library.errorMessage)
    }

    func testSidebarClicks() async throws {
        library.createDeck("Mathematik::Analysis"); library.go(.today); await pause(0.5)
        let math = try deck("Mathematik"), chapter = try deck("Mathematik::Analysis")
        await click(80, 134); XCTAssertEqual(library.route, .stats)
        await click(80, 322); XCTAssertEqual(library.route, .deck(try deck("Hauptstädte")), "Klick öffnet die Übersicht"); XCTAssertNil(library.session)
        await press("\r", code: 36); XCTAssertEqual(library.session?.deckID, try deck("Hauptstädte"), "Return beginnt mit den Karten")
        await press("\u{1b}", code: 53); XCTAssertNil(library.session); XCTAssertEqual(library.route, .deck(try deck("Hauptstädte")), "Danach wieder die Übersicht")
        await click(80, 355); XCTAssertEqual(library.route, .deck(math))
        await click(90, 388); XCTAssertEqual(library.route, .deck(chapter), "Kapitel sind aufgeklappt")
        await click(80, 355); XCTAssertEqual(library.route, .deck(math))
        await click(80, 355); await click(90, 388); XCTAssertEqual(library.route, .deck(math), "Zweiter Klick klappt die Kapitel zu")
        await click(80, 177); XCTAssertEqual(library.route, .compose)
        await press("\u{1b}", code: 53); XCTAssertEqual(library.route, .deck(math), "Esc geht zurück")
        await click(80, 771); XCTAssertEqual(Menus.shared.entries.first?.title, "Profil", "Profilzeile öffnet das Menü")
        await click(700, 500); XCTAssertNil(Menus.shared.owner, "Ein Klick daneben genügt")
        await click(253, 26); XCTAssertFalse(library.sidebarOpen)
        await click(96, 26); XCTAssertTrue(library.sidebarOpen)
        await click(1213, 26); XCTAssertTrue(library.showAgent)
        await click(1213, 26); XCTAssertFalse(library.showAgent)
    }

    /// Scrollbereiche dürfen die Kopfzeile nicht verdecken.
    func testHeaderButtonsWorkOnEveryPage() async throws {
        for route in [Route.today, .cards, .stats, .settings, .compose, .anki, .deck(try deck("Mathematik")), .manage(try deck("Mathematik")), .options(try deck("Mathematik"))] {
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

    /// Absturz vom 14.12.: Der Zeiger meldet sich, nachdem das Menü schon zu ist.
    func testLateHoverAfterClosing() async throws {
        Menus.shared.show([.item("Eins") {}, .menu("Mehr") { MenuEntry.item("Innen") {} }], at: .init(x: 600, y: 300, width: 30, height: 30), owner: UUID()); await pause(0.2)
        Menus.shared.hover(1); XCTAssertEqual(Menus.shared.open, 1)
        Menus.shared.close()
        Menus.shared.hover(0); Menus.shared.hover(1); Menus.shared.hover(sub: 0)
        XCTAssertNil(Menus.shared.row); XCTAssertNil(Menus.shared.open)
        Menus.shared.show([.item("Kurz") {}], at: .init(x: 600, y: 300, width: 30, height: 30), owner: UUID())
        Menus.shared.hover(1); XCTAssertNil(Menus.shared.row)
    }

    func testRightClick() async throws {
        library.go(.today); await pause(0.3)
        func right(_ x: CGFloat, _ y: CGFloat) -> Bool {
            RightClickArea.handle(NSEvent.mouseEvent(with: .rightMouseDown, location: .init(x: x, y: window.frame.height - y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
        }
        XCTAssertTrue(right(80, 355)); await pause(0.3)
        XCTAssertEqual(Menus.shared.entries.first?.title, "Jetzt lernen")
        await click(130, 442)
        XCTAssertNil(Menus.shared.owner); XCTAssertEqual(library.route, .manage(try deck("Mathematik")), "Dritter Eintrag: Karten verwalten")
        await pause(0.4)
        XCTAssertTrue(right(420, 116)); XCTAssertEqual(library.selection.count, 1); XCTAssertEqual(Menus.shared.entries.first?.title, "Bearbeiten")
        Menus.shared.close(); XCTAssertFalse(right(700, 26))
    }

    /// Dialoge schließen mit Esc, und die Tasten der Seite darunter ruhen.
    func testDeckTree() async throws {
        library.createDeck("Mathematik::Analysis::Reihen"); library.go(.today); await pause(0.4)
        let deep = try deck("Mathematik::Analysis::Reihen"); var picked: Int64?
        func choose() async { picked = nil; Menus.shared.chooseDeck(at: .init(x: 600, y: 200, width: 60, height: 30)) { picked = $0 }; await pause(0.5) }
        await choose()
        for (key, code) in [("r", UInt16(15)), ("e", 14), ("i", 34)] { await press(key, code: code) }
        await press("\r", code: 36); XCTAssertEqual(picked, deep, "Suchen und Return"); XCTAssertNil(Menus.shared.owner)
        await choose(); await click(622, 339); XCTAssertNil(picked, "Pfeil klappt nur auf")
        await click(700, 371); XCTAssertEqual(picked, try deck("Mathematik::Analysis"))
        await choose()
        XCTAssertTrue(Menus.shared.handle(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!))
        XCTAssertNil(Menus.shared.owner); XCTAssertNil(picked)
    }

    /// Aus dem Lernen in die Optionen und zurück: dieselbe Karte, dieselbe Seite.
    func testBackToTheSameCard() async throws {
        let id = try deck("Hauptstädte"); library.study(id); let session = try XCTUnwrap(library.session)
        session.reveal(); session.answer(.easy); session.reveal(); await pause(0.4)
        let card = session.queued?.card.id, html = session.html
        for target in [Route.options(id), .manage(id), .settings, .compose] {
            library.go(target); await pause(0.4); XCTAssertNil(library.session)
            if case .options = target { try library.set(.newPerDay, to: "11", deck: id) }
            await press("\u{1b}", code: 53)
            XCTAssertTrue(library.session === session, "\(target)"); XCTAssertEqual(session.queued?.card.id, card); XCTAssertTrue(session.showsAnswer); XCTAssertEqual(session.html, html); XCTAssertEqual(session.answered, 1)
        }
        session.answer(.good); XCTAssertEqual(session.answered, 2); XCTAssertNil(library.errorMessage)
        library.go(.options(id)); library.go(.today); XCTAssertNil(library.session)
    }

    /// Im Agenten: Menü, „Anderer Stapel“, aufklappen, wählen.
    func testOtherDeckForTheAgent() async throws {
        library.createDeck("Mathematik::Analysis"); library.go(.today); library.showAgent = true; await pause(0.6)
        await click(944, 776); XCTAssertEqual(Menus.shared.entries.first?.title, "Alle Stapel"); await pause(0.2)
        let frame = try XCTUnwrap(Menus.shared.frames.first), row = try XCTUnwrap(Menus.shared.entries.firstIndex { $0.title == "Anderer Stapel" })
        let above = Menus.shared.entries.prefix(row).reduce(CGFloat(0)) { $0 + ($1.kind == .divider ? 13 : 32) }
        await click(frame.minX + 60, frame.minY + 5 + above + 16); await pause(0.4)
        XCTAssertNotNil(Menus.shared.decks)
        // Das unsichtbare Hilfsfenster des Suchfelds darf die Auswahl nicht schließen.
        NotificationCenter.default.post(name: NSWindow.didResizeNotification, object: NSWindow()); await pause(0.2); XCTAssertNotNil(Menus.shared.decks)
        let tree = try XCTUnwrap(Menus.shared.frames.first); XCTAssertEqual(tree.width, 320, accuracy: 1); XCTAssertLessThan(tree.maxY, 792); XCTAssertGreaterThan(tree.minY, 0)
        await click(tree.minX + 16, tree.minY + 43 + 5 + 32 + 16); XCTAssertNotNil(Menus.shared.decks, "Aufklappen lässt die Auswahl offen")
        let open = try XCTUnwrap(Menus.shared.frames.first); XCTAssertEqual(open, tree, "Nichts verrutscht")
        await click(open.minX + 80, open.minY + 43 + 5 + 64 + 16)
        XCTAssertNil(Menus.shared.owner); XCTAssertEqual(library.agent.chosen, .deck(try deck("Mathematik::Analysis")))
    }

    /// Umbenennen in der Zeile: Der Name ist markiert, Return und ein Klick daneben sichern, Esc verwirft.
    func testRenameInTheSidebar() async throws {
        library.go(.today); library.createDeck("Mathematik::Analysis"); let chapter = try deck("Mathematik::Analysis"), math = try deck("Mathematik"); library.go(.today); await pause(0.5)
        func entry(_ id: Int64) throws -> MenuEntry { try XCTUnwrap(library.menu(for: try XCTUnwrap(library.deck(id))).first { $0.title == "Umbenennen" }) }
        library.sidebarOpen = false; try entry(chapter).action(); await pause(0.7)
        XCTAssertTrue(library.sidebarOpen); XCTAssertNil(library.sheet); XCTAssertTrue(library.keysBusy)
        for letter in "Integrale" { await press(String(letter), code: 0) }
        await press("\r", code: 36); await pause(0.4)
        XCTAssertEqual(library.deck(chapter)?.path, "Mathematik::Integrale"); XCTAssertNil(library.renaming); XCTAssertEqual(library.route, .today)
        try entry(math).action(); await pause(0.5); for letter in "Mathe" { await press(String(letter), code: 0) }
        await press("\u{1b}", code: 53); await pause(0.3); XCTAssertEqual(library.deck(math)?.name, "Mathematik", "Esc verwirft"); XCTAssertNil(library.renaming)
        try entry(math).action(); await pause(0.5); for letter in "Mathe" { await press(String(letter), code: 0) }
        func real(_ x: CGFloat, _ y: CGFloat) { NSApp.sendEvent(NSEvent.mouseEvent(with: .leftMouseDown, location: .init(x: x, y: window.frame.height - y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!) }
        real(120, 366); await pause(0.3); XCTAssertEqual(library.renaming, math, "Ein Klick in den Namen setzt nur den Cursor")
        real(700, 620); await pause(0.4); XCTAssertEqual(library.deck(chapter)?.path, "Mathe::Integrale", "Ein Klick daneben sichert")
    }

    /// Mikrofon im Eingabefeld: klicken, sprechen, Esc, senden ist danach möglich.
    func testDictationInTheField() async throws {
        let speaker = Speaker(); Dictation.makeSource = { speaker }
        // Mit Text stünde hier der Senden-Knopf.
        library.agent.draft = ""; library.agent.files = []
        library.go(.today); library.showAgent = true; await library.agent.check(); await pause(0.6)
        try XCTSkipIf(library.agent.available.isEmpty, "Kein Anbieter eingerichtet")
        await click(1203, 731); let emit = try XCTUnwrap(speaker.emit, "Mikrofon startet")
        emit(.text("Drei Karten", ended: false)); await pause(0.2); XCTAssertEqual(library.agent.draft, "Drei Karten")
        await press("\u{1b}", code: 53); XCTAssertTrue(speaker.stopped, "Esc beendet nur das Diktat"); XCTAssertTrue(library.typing)
        emit(.text("Drei Karten.", ended: true)); emit(.finished(nil)); await pause(0.2); XCTAssertEqual(library.agent.draft, "Drei Karten.")
        library.agent.draft = ""
    }

    /// Die native Kartenliste: Klick, Pfeile, Entf, Return, Doppelklick, Rechtsklick und Archivieren.
    func testCardTable() async throws {
        library.go(.cards); await pause(0.8)
        let ids = try library.search("", sort: "noteCrt", reverse: true)
        XCTAssertEqual(library.selection, [ids[0]]); XCTAssertFalse(library.picked, "Vorausgewählt, nicht vom Nutzer gewählt")
        await click(420, 52 + 10 + 36 * 2 + 18); XCTAssertEqual(library.selection, [ids[2]]); XCTAssertTrue(library.picked)
        await press(String(UnicodeScalar(NSDownArrowFunctionKey)!), code: 125); XCTAssertEqual(library.selection, [ids[3]])
        await click(420, 52 + 10 + 36 + 18); XCTAssertEqual(library.selection, [ids[1]])
        library.flag([ids[1]], 1); await pause(0.3); XCTAssertEqual(library.selection, [ids[1]], "Auswahl bleibt nach Änderungen")
        await press("\u{7f}", code: 51); XCTAssertNotNil(library.confirmation, "Entf fragt nach"); await pause(0.3)
        await press("\r", code: 36); await pause(0.4)
        XCTAssertNil(library.card(ids[1])); XCTAssertEqual(library.selection.count, 1); XCTAssertNil(library.errorMessage)
        let math = try deck("Mathematik"); library.archive(try XCTUnwrap(library.deck(math))); await pause(0.5)
        XCTAssertEqual(try library.search(library.activeScope, sort: "noteCrt", reverse: true).count, ids.count - 1 - (library.archive.first?.total ?? 0))
        library.open(library.archive[0]); await pause(0.4); await click(1091, 114); XCTAssertTrue(library.archive.isEmpty, "Wiederherstellen"); XCTAssertEqual(library.route, .deck(math))
    }

    /// Der Ring öffnet den Verbrauch, Esc und ein Klick daneben schließen ihn, „Alle anzeigen“ führt zu den Anbietern.
    func testUsagePanel() async throws {
        let script = library.root.appending(path: "claude")
        try """
        #!/bin/sh
        case "$*" in
        *auth*) echo '{"loggedIn":true,"subscriptionType":"max"}';;
        *usage*) printf '%s\\n' '{"result":"Current session: 14% used\\nCurrent week (all models): 46% used"}';;
        *) echo 2.1.0;;
        esac
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        Provider.claude.customPath = script.path
        let store = library.agent; store.provider = .claude
        library.go(.today); library.showAgent = true; await store.check(); await pause(0.6)
        XCTAssertEqual(store.usage["claude"]?.windows.map(\.used), [0.14, 0.46])
        let ring = try XCTUnwrap(store.popupAnchors[.usage]); XCTAssertGreaterThan(ring.width, 20)
        await click(ring.midX, ring.midY); XCTAssertEqual(store.popup, .usage); XCTAssertTrue(library.keysBusy)
        await press("\u{1b}", code: 53); XCTAssertNil(store.popup)
        await click(ring.midX, ring.midY); XCTAssertEqual(store.popup, .usage); await pause(0.2)
        await click(500, 600); XCTAssertNil(store.popup)
        // Auch das Modellmenü, und ein zweiter Klick auf den Ring schließt.
        let model = try XCTUnwrap(store.popupAnchors[.model])
        await click(model.midX, model.midY); XCTAssertEqual(store.popup, .model); await press("\u{1b}", code: 53); XCTAssertNil(store.popup)
        await click(model.midX, model.midY); await click(500, 300); XCTAssertNil(store.popup)
        await click(ring.midX, ring.midY); await click(ring.midX, ring.midY); XCTAssertNil(store.popup)
        await click(ring.midX, ring.midY); await pause(0.3)
        XCTAssertEqual(store.popupFrame.width, 330, accuracy: 1); XCTAssertEqual(store.popupFrame.maxY, ring.minY - 6, accuracy: 1)
        await click(store.popupFrame.minX + 30, store.popupFrame.midY); XCTAssertEqual(store.popup, .usage, "Ein Klick ins Fenster lässt es offen")
        await click(store.popupFrame.maxX - 50, store.popupFrame.minY + 21)
        XCTAssertNil(store.popup); XCTAssertEqual(library.route, .settings); XCTAssertEqual(library.settingsPage, .agent)
    }

    /// Der Knopf unten links öffnet die Anmeldung. Esc schließt sie, eine Anmeldung auch.
    func testLogin() async throws {
        var asked: [String] = []
        Account.shared = Account(file: library.root.appending(path: "konto.json")) { request in
            let body = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: String] ?? [:]
            asked.append("\(request.url!.lastPathComponent) \(body["email"] ?? "") \(body["password"] ?? "")")
            let ok = body["password"] == "geheim12"
            let text = ok ? #"{"access_token":"a","refresh_token":"r","expires_in":3600,"user":{"id":"1","email":"a@b.de"}}"# : #"{"error_code":"invalid_credentials"}"#
            return (Data(text.utf8), HTTPURLResponse(url: request.url!, statusCode: ok ? 200 : 400, httpVersion: nil, headerFields: nil)!)
        }
        window.contentView = NSHostingView(rootView: RootView().environment(library!).frame(minWidth: 980, minHeight: 640)); await pause(0.6)
        await click(210, 771); guard case .login = library.sheet else { return XCTFail("Anmeldung öffnet sich nicht") }
        await press("\u{1b}", code: 53); XCTAssertNil(library.sheet)
        await click(210, 771); await pause(0.4)
        for letter in "a@b.de" { await press(String(letter), code: 0) }
        await press("\r", code: 36); await pause(0.3)
        for letter in "falsch" { await press(String(letter), code: 0) }
        await press("\r", code: 36); await pause(0.4)
        XCTAssertEqual(asked.last, "token a@b.de falsch"); XCTAssertNotNil(library.sheet); XCTAssertEqual(Account.shared.problem, "E-Mail oder Passwort stimmt nicht")
        for _ in 0..<6 { await press("\u{7f}", code: 51) }
        for letter in "geheim12" { await press(String(letter), code: 0) }
        await press("\r", code: 36); await pause(0.4)
        XCTAssertEqual(asked.last, "token a@b.de geheim12"); XCTAssertNil(library.sheet); XCTAssertEqual(Account.shared.session?.user.email, "a@b.de"); XCTAssertNil(library.session)
    }

    /// Konto löschen: erst die Rückfrage, dann der Server. Karten und Lernstand bleiben in jedem Fall.
    func testDeleteAccount() async throws {
        var asked: [String] = [], offline = false, status = 200
        Account.shared = Account(file: library.root.appending(path: "konto.json")) { request in
            asked.append(request.url!.lastPathComponent)
            if offline { throw URLError(.notConnectedToInternet) }
            let text = request.url!.lastPathComponent == "token" ? #"{"access_token":"a","refresh_token":"r","expires_in":3600,"user":{"id":"1","email":"name@beispiel.de"}}"# : "{}"
            return (Data(text.utf8), HTTPURLResponse(url: request.url!, statusCode: request.url!.lastPathComponent == "token" ? 200 : status, httpVersion: nil, headerFields: nil)!)
        }
        library.study(try deck("Hauptstädte")); await pause(0.6)
        await press(" ", code: 49); await pause(0.3); await press("3", code: 20); await press("\u{1b}", code: 53)
        let cards = try library.search("", sort: "noteCrt", reverse: false), ready = library.flatDecks.map(\.ready)
        XCTAssertFalse(cards.isEmpty)

        library.settingsPage = .account; library.go(.settings)
        window.contentView = NSHostingView(rootView: RootView().environment(library!).frame(minWidth: 980, minHeight: 640)); await pause(0.6)
        await click(deleteButton.x, deleteButton.y); XCTAssertNil(library.confirmation, "Ohne Konto gibt es nichts zu löschen")
        await Account.shared.signIn("name@beispiel.de", "geheim12"); await pause(0.4)

        await click(deleteButton.x, deleteButton.y); XCTAssertNotNil(library.confirmation); await pause(0.3)
        await press("\u{1b}", code: 53); XCTAssertNil(library.confirmation); XCTAssertFalse(asked.contains("delete-account"), "Abbrechen löscht nichts")

        offline = true
        await click(deleteButton.x, deleteButton.y); await press("\r", code: 36); await pause(0.4)
        XCTAssertEqual(library.errorMessage, "Keine Verbindung zum Server"); XCTAssertNotNil(Account.shared.session)
        library.errorMessage = nil; offline = false; status = 502; await pause(0.3)
        await click(deleteButton.x, deleteButton.y); await press("\r", code: 36); await pause(0.4)
        XCTAssertEqual(library.errorMessage, "Das Konto wurde nicht gelöscht. Bitte versuch es später noch einmal."); XCTAssertNotNil(Account.shared.session)
        library.errorMessage = nil; status = 200; await pause(0.3)
        await click(deleteButton.x, deleteButton.y); await press("\r", code: 36); await pause(0.4)
        XCTAssertNil(Account.shared.session); XCTAssertNil(library.errorMessage); XCTAssertEqual(library.toast, "Konto gelöscht")

        library.reload()
        XCTAssertEqual(try library.search("", sort: "noteCrt", reverse: false), cards); XCTAssertEqual(library.flatDecks.map(\.ready), ready)
    }
    private var deleteButton: NSPoint { .init(x: 1005, y: 157) }

    func testDialogs() async throws {
        let math = try deck("Mathematik")
        library.go(.deck(math)); await pause(0.4)
        library.sheet = .customStudy(math); await pause(0.4)
        await press("\u{1b}", code: 53); XCTAssertNil(library.sheet); XCTAssertEqual(library.route, .deck(math))
        var asked = false
        library.confirmation = .init(title: "Sicher?", button: "Ja") { asked = true }; await pause(0.4)
        await press("\r", code: 36); XCTAssertTrue(asked); XCTAssertNil(library.confirmation); XCTAssertNil(library.session, "Return startet nicht nebenbei das Lernen")
        library.question = .init(title: "Name?") { self.library.toast = $0 }; await pause(0.5)
        await press("a", code: 0); await press("b", code: 11); await press("\r", code: 36)
        XCTAssertEqual(library.toast, "ab")
    }

    /// Bilder erscheinen auf Karten und im Editor, auch mit schwierigen Dateinamen.
    func testPicturesLoad() async throws {
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")!
        for name in ["IMG_C7AA45023C7B-1.jpeg", "Übung 50% a#b.png", "mit leer zeichen.png"] {
            try png.write(to: library.mediaFolder.appending(path: name))
            let check = "Promise.all([...document.images].map(i => i.decode().then(() => i.naturalWidth, () => 0)))"
            var note = try XCTUnwrap(library.editableNote(try XCTUnwrap(library.card(try library.search("deck:Mathematik", sort: "noteCrt", reverse: false)[0])).noteID))
            note.fields[1] = "<img src=\"\(name.replacingOccurrences(of: "\"", with: "&quot;"))\">"
            let card = try CardRenderer.render(note: note, ordinal: 0, type: try XCTUnwrap(library.noteType(note.notetypeID)), library: library)
            let controller = CardWebController(media: library.mediaFolder)
            window.contentView?.addSubview(controller.web); controller.web.frame = .init(x: 400, y: 100, width: 300, height: 300)
            controller.show(CardRenderer.page(card, answer: true, typed: nil, library: library))
            for _ in 0..<40 { await pause(0.15); if try await controller.web.evaluateJavaScript("document.readyState === 'complete' && document.images.length > 0") as? Bool == true { break } }
            let sizes = try await controller.web.callAsyncJavaScript("return await " + check, contentWorld: .page) as? [Int]
            XCTAssertEqual(sizes, [1], "Karte: \(name)"); controller.web.removeFromSuperview()
        }
        let editor = FieldEditorController(library: library)
        window.contentView?.addSubview(editor.web); editor.web.frame = .init(x: 400, y: 100, width: 300, height: 300)
        editor.load(names: ["A"], values: ["<img src=\"IMG_C7AA45023C7B-1.jpeg\">"], key: "bild"); await pause(0.7)
        let sizes = try await editor.web.callAsyncJavaScript("return await Promise.all([...document.images].map(i => i.decode().then(() => i.naturalWidth, () => 0)))", contentWorld: .page) as? [Int]
        XCTAssertEqual(sizes, [1], "Editor")
    }

    func testAutoReveal() async throws {
        let math = try deck("Mathematik")
        try library.set(Setting(rawValue: "question_seconds")!, to: "1", deck: math)
        library.study(math); let session = try XCTUnwrap(library.session)
        XCTAssertFalse(session.showsAnswer); await pause(2); XCTAssertTrue(session.showsAnswer, "Deckt nach einer Sekunde auf")
    }

    /// Die Vorschau richtet sich nach dem gewählten Stapel.
    func testTypeFollowsTheDeck() async throws {
        let math = try deck("Mathematik"), capitals = try deck("Hauptstädte")
        library.compose(in: capitals); await pause(0.5)
        XCTAssertEqual(library.draft.type, library.usualType(in: capitals))
        let other = try XCTUnwrap(library.noteTypes.first { $0.id != library.usualType(in: math) })
        let note = try XCTUnwrap(library.noteType(other.id))
        var id = Anki_Notetypes_NotetypeId(); id.ntid = other.id
        library.createDeck("Eigen"); let own = try deck("Eigen")
        for i in 0..<2 {
            var request = Anki_Notes_AddNoteRequest(); request.note = try library.client.newNote(id)
            request.note.fields = note.fields.map { _ in "{{c1::x\(i)}}" }; request.deckID = own
            _ = try library.client.addNote(request)
        }
        library.reload(); library.compose(in: capitals); await pause(0.4)
        library.draft.deck = own; await pause(0.4)
        XCTAssertEqual(library.draft.type, other.id)
    }

    func testResizingColumns() async throws {
        library.showAgent = true; await pause(0.4)
        await drag(from: 879.5, to: 779.5)
        XCTAssertEqual(UserDefaults.standard.double(forKey: "agentWidth"), 460, accuracy: 12)
        await drag(from: 280.5, to: 306.5)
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
