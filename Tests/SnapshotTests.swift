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
        for key in ["openDecks", "detailOpen", "sidebarOpen", "agentWidth", "sidebarWidth", "detailShare", "agent.gemini.path", "agentProvider", "agent.claude.model", "agentEffort"] { UserDefaults.standard.removeObject(forKey: key) }
        let library = try Library(root: root)
        // Eigener Server nur für die Bilder.
        Account.shared = Account(file: root.appending(path: "konto.json")) {
            let ok = String(decoding: $0.httpBody ?? Data(), as: UTF8.self).contains("richtig")
            return (Data((ok ? #"{"access_token":"a","refresh_token":"r","expires_in":3600,"user":{"id":"1","email":"name@beispiel.de"}}"# : #"{"error_code":"invalid_credentials"}"#).utf8), HTTPURLResponse(url: $0.url!, statusCode: ok ? 200 : 400, httpVersion: nil, headerFields: nil)!)
        }
        NSApplication.shared.setActivationPolicy(.accessory)
        let host = NSHostingView(rootView: RootView().environment(library).frame(minWidth: 980, minHeight: 640))
        let window = NSWindow(contentRect: .init(x: 60, y: 60, width: 1240, height: 800), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host; window.orderBack(nil)
        defer { window.close() }

        // Für öffentliche Bilder bleiben nur die Beispielstapel.
        if env["KARTO_SAMPLES"] != nil { for deck in library.decks where !["Hauptstädte", "Mathematik"].contains(deck.name) { library.deleteDeck(deck.id) }; library.toast = nil }
        if let path = env["KARTO_GEMINI"] { Provider.gemini.customPath = path }
        defer { Provider.gemini.customPath = "" }
        let decks = library.decks
        let big = try XCTUnwrap(decks.max { $0.total < $1.total }), math = decks.first { $0.name == "Mathematik" } ?? big
        let update = Updater.Release(version: "1.1", notes: "- Prüfungstermin je Stapel\n- Lernzeit mit Pause\n- Ablage für Folien und Skripte", file: root)
        defer { Updater.shared.show(.idle) }
        let scenes: [(String, CGFloat, () async -> Void)] = [
            ("heute", 1240, { library.go(.today) }),
            ("heute-agent", 1240, { library.go(.today); library.showAgent = true }),
            ("stapel", 1240, { library.go(.deck(big.id)) }),
            ("stapel-agent", 1240, { library.go(.deck(big.id)); library.showAgent = true }),
            ("auswahl", 1240, {
                _ = await self.uni(in: library); for name in ["Statistik", "Recht", "Makroökonomie"] where !library.flatDecks.contains(where: { $0.path == name }) { library.createDeck(name) }
                library.go(.today); library.marked = Set(library.decks.filter { ["Statistik", "Recht", "Mikroökonomie"].contains($0.name) }.map(\.id)); try? await Task.sleep(for: .milliseconds(400))
                Menus.shared.show(library.menuForMarked(), at: .init(x: 220, y: 420, width: 26, height: 24), owner: UUID()); Menus.shared.row = 0
            }),
            ("pruefung", 1240, { _ = await self.uni(in: library) }),
            ("pruefung-dialog", 1240, { let id = await self.uni(in: library); library.sheet = .exam(id) }),
            ("pruefung-heute", 1240, { _ = await self.uni(in: library); library.go(.today) }),
            ("pruefung-schluss", 1240, { let id = await self.uni(in: library, days: 2); library.go(.deck(id)) }),
            ("lernzeit", 1240, { let id = await self.uni(in: library); library.study(id); library.session?.setLimit(25); library.session?.tick(312) }),
            ("lernzeit-pause", 1240, { let id = await self.uni(in: library); library.study(id); library.session?.setLimit(25); library.session?.tick(312); library.session?.setPaused(true) }),
            ("lernzeit-rest", 1240, { let id = await self.uni(in: library); library.study(id); library.session?.setLimit(25); library.session?.tick(312); library.session?.end() }),
            ("lernzeit-um", 1240, { let id = await self.uni(in: library); library.study(id); library.session?.setLimit(25); library.session?.tick(1600); library.session?.revealNow(); library.session?.answer(.good) }),
            ("ablage-agent", 1240, {
                _ = await self.uni(in: library); library.showAgent = true; await library.agent.check()
                library.agent.chat.title = "Elastizität"
                library.agent.chat.entries = [.init(role: .user, text: "Was heißt unelastisch?"), .init(role: .agent, text: "Die Menge reagiert **kaum** auf den Preis, zum Beispiel bei Salz [Q1:2]. Der Wert liegt zwischen 0 und −1 [Q1:1, Q1:2].", tokens: 900, model: "Sonnet 5.5", provider: "claude")]
            }),
            ("ablage-lang", 1240, {
                let id = await self.uni(in: library)
                for i in 1...12 where !library.shelf.files.contains(where: { $0.title == "Übung \(i)" }) {
                    let url = library.root.appending(path: "Übung \(i).md"); try? "Aufgabe \(i)".write(to: url, atomically: true, encoding: .utf8); _ = try? await library.shelf.add(url, to: id)
                }
                try? await Task.sleep(for: .seconds(0.8))
                func visit(_ view: NSView) { if let scroll = view as? NSScrollView, scroll.frame.width > 500 { scroll.contentView.scroll(to: .init(x: 0, y: 620)); scroll.reflectScrolledClipView(scroll.contentView) }; view.subviews.forEach(visit) }
                visit(window.contentView!)
            }),
            ("ablage-arten", 1240, {
                let id = await self.uni(in: library)
                for name in ["Hausarbeit.docx", "Tafelbild.png", "Formelsammlung.tex", "Glossar.html", "Notizen.txt"] where !library.shelf.files.contains(where: { $0.name == name }) {
                    let url = library.root.appending(path: name), text = NSAttributedString(string: "Angebot und Nachfrage")
                    switch url.pathExtension {
                    case "docx": try? text.data(from: .init(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]).write(to: url)
                    case "png": try? ImageRenderer(content: Text("Angebot").font(.largeTitle).padding(40).background(.white).foregroundStyle(.black)).nsImage?.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }?.write(to: url)
                    default: try? text.string.write(to: url, atomically: true, encoding: .utf8)
                    }
                    _ = try? await library.shelf.add(url, to: id)
                }
                let gallery = ImageRenderer(content: VStack(spacing: 20) { ForEach([22.0, 80], id: \.self) { size in HStack(spacing: 14) { ForEach(["pdf", "pptx", "docx", "png", "txt", "md", "tex", "html"], id: \.self) { FileIcon(ext: $0, size: size) } } } }.padding(30).background(Color(white: 0.14)))
                gallery.scale = 2
                try? gallery.nsImage?.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }?.write(to: URL(filePath: folder).appending(path: "symbole.png"))
                library.go(.deck(library.flatDecks.first { $0.path == "Mikroökonomie::Monopol" }?.id ?? id))
            }),
            ("ablage-kapitel", 1240, {
                let id = await self.uni(in: library), chapter = library.flatDecks.first { $0.path == "Mikroökonomie::Haushalte" }?.id ?? id
                let url = library.root.appending(path: "Übung Budget.txt"); try? "Budgetrestriktion".write(to: url, atomically: true, encoding: .utf8)
                if !library.shelf.files.contains(where: { $0.deck == chapter }) { _ = try? await library.shelf.add(url, to: chapter) }
                if let file = library.shelf.files.last { try? await Task.sleep(for: .milliseconds(400)); Menus.shared.show([.item("Karten daraus erstellen", keys: "K", glyph: .makeCards) {}, .item("Ansehen", keys: "A", glyph: .eye) {}, .item(file.title, glyph: .chat) {}], at: .init(x: 900, y: 640, width: 0, height: 0), owner: UUID()) }
            }),
            ("ablage-seite", 1240, { _ = await self.uni(in: library); library.sheet = .shelf(file: 1, page: 2) }),
            ("karten", 1240, { library.go(.cards); library.flag(Array(library.selection.prefix(1)), 1) }),
            ("archiv", 1240, {
                UserDefaults.standard.set(true, forKey: "archiveOpen")
                if library.archive.isEmpty { library.archive(library.decks.first { $0.id != big.id } ?? big) }
                if let deck = library.archive.first { library.open(deck) }
            }),
            ("archivmenu", 1240, { library.go(.today); try? await Task.sleep(for: .milliseconds(400)); Menus.shared.show(library.menu(for: big), at: .init(x: 180, y: 300, width: 0, height: 0), owner: UUID()) }),
            ("verwalten", 1240, { library.go(.manage(big.id)) }),
            ("optionen", 1240, { library.go(.options(big.id)) }),
            ("optionen-hoch", 1240, { library.go(.options(big.id)); window.setContentSize(.init(width: 1240, height: 3300)) }),
            ("stapelwahl", 1240, { library.go(.today); library.showAgent = true; try? await Task.sleep(for: .seconds(0.3)); Menus.shared.chooseDeck(selected: library.flatDecks.first { $0.level == 4 }?.id ?? big.id, all: "Alle Stapel", at: .init(x: 930, y: 720, width: 120, height: 30)) { _ in } }),
            ("analysewahl", 1240, { library.go(.stats); try? await Task.sleep(for: .seconds(0.8)); Menus.shared.chooseDeck(selected: big.id, all: "Alle Stapel", at: .init(x: 850, y: 11, width: 110, height: 30)) { _ in } }),
            ("mehr-lernen", 1240, { library.go(.deck(big.id)); library.sheet = .customStudy(big.id) }),
            ("loeschen", 1240, { library.go(.deck(big.id)); library.confirmation = .init(title: "\(big.name) löschen?", detail: "33 Karten werden mit gelöscht. Mit ⌘Z lässt sich das widerrufen.", button: "Löschen") {} }),
            ("anki", 1240, { library.go(.anki) }),
            ("modelle", 1240, { library.go(.today); library.showAgent = true; await library.agent.check(); library.agent.popup = .model }),
            ("verbrauch", 1240, { library.go(.today); library.showAgent = true; await library.agent.check(); library.agent.popup = .usage }),
            ("profil", 1240, { library.go(.today); try? await Task.sleep(for: .milliseconds(400)); Menus.shared.show([.item("Profil", glyph: .user) {}, .item("Einstellungen", keys: ",", opensPage: true, glyph: .settings) {}, .menu("Darstellung", glyph: .palette) { MenuEntry.item("Hell") {} }, .divider, .item("Anki übernehmen", glyph: .importFile) {}, .item("Jetzt sichern", glyph: .storage) {}], at: .init(x: 8, y: 750, width: 240, height: 42), owner: UUID()) }),
            ("unterstapel", 1240, { library.go(.deck(big.children?.first?.id ?? big.id)) }),
            ("karten-schmal", 980, { library.go(.cards); library.showAgent = true }),
            ("bewerten", 1240, {
                if library.flatDecks.allSatisfy({ $0.total == 0 }) { Samples.install(in: library) }
                try? await Task.sleep(for: .seconds(0.4))
                if let deck = library.flatDecks.first(where: { $0.ready > 0 }) { library.study(deck.id) }
                try? await Task.sleep(for: .seconds(1)); library.session?.reveal(); try? await Task.sleep(for: .seconds(0.6))
                let move = NSEvent.mouseEvent(with: .mouseMoved, location: .init(x: 690, y: 50), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)
                move.map(window.sendEvent)
                func visit(_ view: NSView) { for area in view.trackingAreas where area.options.contains(.mouseMoved) { move.map { (area.owner as? NSResponder)?.mouseMoved(with: $0) } }; view.subviews.forEach(visit) }
                visit(window.contentView!)
            }),
            ("umbenennen", 1240, { library.go(.today); library.renaming = math.id }),
            ("feld-text", 1240, { library.go(.today); library.showAgent = true; await library.agent.check(); library.agent.draft = "Erstelle drei Karten" }),
            ("feld-lang", 1240, { library.go(.today); library.showAgent = true; await library.agent.check(); library.agent.draft = "Erstelle drei Karten zu Ableitungen und erkläre mir danach, worauf es bei der Kettenregel ankommt" }),
            ("feld-bild", 1240, {
                library.go(.today); library.showAgent = true; await library.agent.check()
                let picture = root.appending(path: "Tafelbild.png"), image = NSImage(size: .init(width: 300, height: 200), flipped: false) { NSGradient(starting: .systemTeal, ending: .systemIndigo)!.draw(in: $0, angle: 60); return true }
                try? NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: picture)
                library.agent.files = [try? Attachment(picture)].compactMap { $0 }
            }),
            ("feld-diktat", 1240, {
                let speaker = Speaker(); Dictation.makeSource = { speaker }
                library.go(.today); library.showAgent = true; await library.agent.check(); try? await Task.sleep(for: .seconds(0.6))
                let point = NSPoint(x: 1203, y: 800 - 731)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1).map(window.sendEvent) }
                try? await Task.sleep(for: .seconds(0.3))
                for level: Float in [0.1, 0.3, 0.7, 0.9, 0.5, 0.2, 0.4, 0.8, 1, 0.6, 0.3, 0.5, 0.2, 0.1] { speaker.emit?(.level(level)) }
                speaker.emit?(.text("Erstelle drei Karten", ended: false))
            }),
            ("frage", 1240, { library.study(big.id) }),
            ("antwort", 1240, { library.study(big.id); try? await Task.sleep(for: .seconds(1)); library.session?.reveal() }),
            ("antwort-agent", 1100, { library.study(big.id); library.showAgent = true; try? await Task.sleep(for: .seconds(1)); library.session?.reveal() }),
            ("mathe", 1240, { library.study(math.id); try? await Task.sleep(for: .seconds(1)); library.session?.reveal() }),
            ("analyse", 1240, { library.go(.stats) }),
            ("analyse-hoch", 1240, { library.go(.stats); window.setContentSize(.init(width: 1240, height: 1300)) }),
            ("einstellungen", 1240, { library.settingsPage = .learning; library.go(.settings) }),
            ("konto-aus", 1240, { library.settingsPage = .account; library.go(.settings) }),
            ("sync", 1240, { library.settingsPage = .sync; library.go(.settings) }),
            ("konto-login", 1240, { library.go(.today); library.sheet = .login }),
            ("konto-fehler", 1240, { library.go(.today); library.sheet = .login; try? await Task.sleep(for: .seconds(0.3)); await Account.shared.signIn("name@beispiel.de", "falsch") }),
            ("konto-an", 1240, { library.go(.today); await Account.shared.signIn("name@beispiel.de", "richtig") }),
            ("konto-einstellungen", 1240, { await Account.shared.signIn("name@beispiel.de", "richtig"); library.settingsPage = .account; library.go(.settings) }),
            ("einstellungen-agent", 1240, { library.settingsPage = .agent; library.go(.settings); library.showAgent = true; await library.agent.check() }),
            ("chat-vorschlag", 1240, {
                library.go(.manage(math.id)); library.showAgent = true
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
                Menus.shared.show(library.menu(for: big), at: .init(x: 216, y: 333, width: 26, height: 24), owner: UUID()); Menus.shared.row = 4
            }),
            ("menue-markierung", 1240, {
                library.study(big.id); try? await Task.sleep(for: .seconds(0.5))
                Menus.shared.show([.item("Bearbeiten", keys: "E", glyph: .edit) {}, .item("Mit Agent überarbeiten", keys: "A", glyph: .chat) {}, .menu("Markierung", glyph: .flag) { library.flagMenu(current: 2) { _ in } }, .divider, .item("Aussetzen", keys: "S", glyph: .pause) {}, .item("Löschen", keys: "⌫", destructive: true, glyph: .delete) {}], at: .init(x: 1160, y: 11, width: 30, height: 30), owner: UUID())
                Menus.shared.row = 2; Menus.shared.open = 2; Menus.shared.subrow = 2
            }),
            ("update-dialog", 1240, { library.go(.today); Updater.shared.show(.found(update)); library.sheet = .update }),
            ("update-laden", 1240, { library.go(.today); Updater.shared.show(.loading(update, 0.4)); library.sheet = .update }),
            ("update-bereit", 1240, { library.go(.today); Updater.shared.show(.ready(update, root)) }),
            ("palette", 1240, { library.go(.today); library.showPalette = true }),
            ("neue-karte", 1240, { library.draft = NoteDraft(); library.compose(in: math.id) }),
            ("neue-karte-inhalt", 1240, { library.draft = NoteDraft(); library.draft.deck = big.id; library.draft.type = library.usualType(in: big.id) ?? 0; library.draft.fields = ["What is <b>market research</b>?", "Systematic gathering of information", "Kurz: sammeln und deuten"]; library.go(.compose); library.showAgent = false }),
        ]
        for dark in [true, false] {
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            for (name, width, prepare) in scenes where only.map({ $0.contains { name.hasPrefix($0) } }) ?? true {
                await Account.shared.signOut()
                Menus.shared.close(); library.session = nil; library.agent.newChat(); library.showAgent = false; library.agent.draft = ""; library.agent.files = []; library.showPalette = false; library.sheet = nil; library.confirmation = nil; library.agent.popup = nil
                window.setContentSize(.init(width: width, height: 800))
                Updater.shared.show(.idle)
                await prepare()
                for _ in 0..<3 { keepDrawing(window); try await Task.sleep(for: .seconds(0.25)) }
                try await Task.sleep(for: .seconds(1.4))
                try shoot(window).write(to: URL(filePath: folder).appending(path: "\(name)-\(dark ? "dunkel" : "hell").png"))
            }
        }
        XCTAssertNil(library.errorMessage)
    }

    /// Fotografiert Lückentext und Bilder im Editor. Läuft nur mit TEST_RUNNER_KARTO_SHOTS=<Ordner>, die Karten sind Beispiele.
    func testEditorShots() async throws {
        guard let folder = ProcessInfo.processInfo.environment["KARTO_SHOTS"] else { throw XCTSkip("Nur auf Wunsch") }
        let library = try Library(root: FileManager.default.temporaryDirectory.appending(path: "karto-editor-\(UUID().uuidString)"))
        Samples.install(in: library)
        let picture = NSImage(size: .init(width: 900, height: 560), flipped: false) { box in
            NSGradient(colors: [.systemTeal, .systemIndigo])?.draw(in: box, angle: 40); NSColor.white.setFill(); NSBezierPath(ovalIn: box.insetBy(dx: 300, dy: 130)).fill(); return true
        }
        try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(picture.tiffRepresentation))?.representation(using: .png, properties: [:])).write(to: library.mediaFolder.appending(path: "zelle.png"))
        NSApplication.shared.setActivationPolicy(.accessory)
        let host = NSHostingView(rootView: RootView().environment(library).frame(minWidth: 980, minHeight: 640))
        let window = NSWindow(contentRect: .init(x: 60, y: 60, width: 1240, height: 800), styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host; window.orderBack(nil)
        defer { window.close() }
        let types = library.groupedNoteTypes.standard
        let cloze = try XCTUnwrap(types.first { library.noteType($0.id).map { $0.cloze && !$0.occlusion } == true }).id, basic = try XCTUnwrap(types.first).id
        let text = "Die {{c1::Mitochondrien}} sind die {{c2::Kraftwerke::Bauwerk}} der Zelle. Sie stellen {{c1::ATP}} bereit und haben eine {{c3::doppelte Membran}}."
        func editor() -> EditorWebView? {
            func find(_ view: NSView) -> EditorWebView? { (view as? EditorWebView) ?? view.subviews.lazy.compactMap(find).first }
            return window.contentView.flatMap(find)
        }
        let scenes: [(String, Int64, [String], String)] = [
            ("luecke-leer", cloze, ["", ""], "0"),
            ("luecke", cloze, [text, "Zellbiologie, Kapitel 2"], "document.activeElement.blur();0"),
            ("luecke-auswahl", cloze, [text, ""], "{const t=[...els[0].childNodes].filter(n=>n.nodeType===3&&n.nodeValue.includes('Zelle'))[0],r=document.createRange(),i=t.nodeValue.indexOf('Zelle');r.setStart(t,i);r.setEnd(t,i+5);getSelection().removeAllRanges();getSelection().addRange(r);updateSelbar()};0"),
            ("luecke-offen", cloze, [text, ""], "document.querySelectorAll('.clz')[1].click();0"),
            ("luecke-offen-geteilt", cloze, [text, ""], "document.querySelectorAll('.clz')[0].click();0"),
            ("luecke-neu", cloze, ["Hallo {{c1::Was}} geht? Hier ein Test.", ""], "{const t=els[0].lastChild,i=t.nodeValue.indexOf('Test');els[0].focus();getSelection().setBaseAndExtent(t,i,t,i+4);run('cloze','');document.querySelectorAll('.clz')[1].click()};0"),
            ("bild", basic, ["Was zeigt das Bild?", "Eine Zelle<br><img src=\"zelle.png\">"], "0"),
            ("bild-im-text", cloze, ["<img src=\"zelle.png\" width=\"200\">" + text, ""], "document.querySelector('.f img').click();0"),
            ("bild-gewaehlt", basic, ["Was zeigt das Bild?", "Eine Zelle<br><img src=\"zelle.png\" width=\"320\">"], "document.querySelector('.f img').click();0"),
        ]
        let only = ProcessInfo.processInfo.environment["KARTO_ONLY"]
        for dark in [false, true] {
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            for (name, type, fields, script) in scenes where only.map(name.hasPrefix) ?? true {
                library.go(.today); try await Task.sleep(for: .seconds(0.3))
                library.draft = NoteDraft(deck: library.flatDecks[0].id, type: type, fields: fields)
                library.compose(in: library.flatDecks[0].id)
                for _ in 0..<4 { keepDrawing(window); try await Task.sleep(for: .seconds(0.3)) }
                _ = try await editor()?.evaluateJavaScript(script)
                for _ in 0..<3 { keepDrawing(window); try await Task.sleep(for: .seconds(0.3)) }
                try shoot(window).write(to: URL(filePath: folder).appending(path: "\(name)-\(dark ? "dunkel" : "hell").png"))
            }
            let controller = FieldEditorController(library: library, large: true)
            let panel = NSHostingView(rootView: VStack(alignment: .trailing, spacing: 14) { FormatBar(controller: controller, cloze: true).padding(.horizontal, 16); FieldEditor(controller: controller) }.padding(.top, 20).background(Theme.canvas).environment(library))
            window.contentView = panel
            controller.load(names: ["Text", "Extra"], values: [text, ""], key: "formel", cloze: true)
            controller.hoverFormulas("symbol", true)
            for _ in 0..<8 { keepDrawing(window); try await Task.sleep(for: .seconds(0.3)) }
            try shoot(window).write(to: URL(filePath: folder).appending(path: "formeln-\(dark ? "dunkel" : "hell").png"))
            controller.hoverFormulas("symbol", false); window.contentView = host
        }
    }

    /// Ein Stapel mit Kapiteln, Prüfung und Unterlagen.
    private func uni(in library: Library, days: Int = 12) async -> Int64 {
        if !library.flatDecks.contains(where: { $0.path == "Mikroökonomie" }) {
            let type = library.noteTypes.first { ["Einfach", "Basic"].contains($0.name) }?.name ?? ""
            let cards = [("Haushalte", 34), ("Unternehmen", 41), ("Marktgleichgewicht", 28), ("Monopol", 22)].flatMap { name, n in
                (1...n).map { Changeset.Create(deck: "Mikroökonomie::\(name)", notetype: type, fields: ["Was misst die Preiselastizität der Nachfrage? (\($0))", "Die prozentuale Änderung der Menge bei einer Preisänderung um ein Prozent"], tags: []) }
            }
            try? library.apply(Changeset(create: cards), allowed: [])
            let id = library.flatDecks.first { $0.path == "Mikroökonomie" }?.id ?? 0, url = library.root.appending(path: "Vorlesung 3 Elastizität.pdf")
            var box = CGRect(x: 0, y: 0, width: 960, height: 540)
            if let context = CGContext(url as CFURL, mediaBox: &box, nil) {
                for text in ["Preiselastizität der Nachfrage", "Unelastische Güter: Salz, Medikamente"] {
                    context.beginPDFPage(nil); context.setFillColor(.white); context.fill(box)
                    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
                    NSAttributedString(string: text, attributes: [.font: NSFont.boldSystemFont(ofSize: 44), .foregroundColor: NSColor.black]).draw(at: .init(x: 60, y: 380)); context.endPDFPage()
                }
                context.closePDF(); NSGraphicsContext.current = nil
            }
            _ = try? await library.shelf.add(url, to: id)
            let notes = library.root.appending(path: "Skript Kapitel 1 bis 4.md"); try? String(repeating: "Angebot und Nachfrage.\n", count: 900).write(to: notes, atomically: true, encoding: .utf8)
            _ = try? await library.shelf.add(notes, to: id)
        }
        let id = library.flatDecks.first { $0.path == "Mikroökonomie" }?.id ?? 0
        library.setExam(Exam(deck: id, date: Calendar.current.date(byAdding: .day, value: days, to: library.studyDay) ?? .now))
        library.go(.deck(id))
        return id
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
        window.contentView.map(visit)
    }

    /// Eigene Fenster darf jede App abbilden, auch die Webansichten darin.
    private func shoot(_ window: NSWindow) throws -> Data {
        let symbol = try XCTUnwrap(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"))
        let capture = unsafeBitCast(symbol, to: Capture.self)
        let image = try XCTUnwrap(capture(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0)).takeRetainedValue()
        return try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }
}
