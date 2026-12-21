import SwiftUI

@main
struct KartoApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @AppStorage("appearance") private var appearance = "system"
    @State private var library: Library?
    @State private var failure: String?

    init() {
        Theme.fineText()
        do {
            #if KARTO_TESTFASSUNG && !KARTO_PIP
            if ProcessInfo.processInfo.environment["KARTO_HOME"] == nil { try Home.copyRealCollection() }
            #endif
            let loaded = try Library()
            #if KARTO_KERN && !KARTO_TESTFASSUNG
            Self.secure(loaded)
            #endif
            #if KARTO_PIP
            if !UserDefaults.standard.bool(forKey: "pipStarted") {
                loaded.createDeck("Marketing Analytics I")
                loaded.showAgent = true
                UserDefaults.standard.set(true, forKey: "pipStarted")
            }
            #endif
            _library = State(initialValue: loaded)
        }
        catch { _failure = State(initialValue: error.localizedDescription) }
    }

    /// Vor der ersten Änderung mit KartoCore entsteht einmal eine Sicherung der bestehenden Sammlung.
    private static func secure(_ library: Library) {
        let key = "coreSecured"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        do {
            if !library.flatDecks.isEmpty || !library.flatArchive.isEmpty { try library.backup() }
            UserDefaults.standard.set(true, forKey: key)
        } catch { library.errorMessage = L("Sicherung: \(error.localizedDescription)") }
    }

    /// Die Testfassung sucht keine Updates, sie würde sich sonst durch die echte App ersetzen.
    private func start(_ library: Library) {
        #if !KARTO_TESTFASSUNG
        Updater.shared.start(library)
        #endif
    }
    private func applyAppearance() {
        NSApp.appearance = ["light": NSAppearance.Name.aqua, "dark": .darkAqua][appearance].flatMap(NSAppearance.init(named:))
    }

    private var showPip: Bool {
        #if KARTO_PIP
        library != nil
        #else
        library?.pip.state.folders.isEmpty == false
        #endif
    }

    var body: some Scene {
        Window("Karto", id: "main") {
            Group {
                if let library {
                    RootView().environment(library)
                        .onAppear { delegate.library = library; Sync.shared.attach(library); start(library) }
                        // Am nächsten Tag gilt eine neue Menge für die Prüfung.
                        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in if !Sync.shared.running { library.refreshExams() }; Updater.shared.lookAgain() }
                        // Nach einer Lernrunde gleich abgleichen.
                        .onChange(of: library.session == nil) { _, ended in if ended { Task { await Sync.shared.now(quiet: true) } } }
                } else {
                    EmptyState(glyph: .box, title: failure ?? L("Sammlung konnte nicht geöffnet werden"))
                }
            }
            .frame(minWidth: 980, minHeight: 640)
            .onChange(of: appearance, initial: true) { applyAppearance() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 800)
        .commands { if let library { KartoCommands(library: library) } }
        MenuBarExtra(isInserted: .constant(showPip)) {
            if let library { PipMenu().environment(library) }
        } label: {
            Image(systemName: "bird.fill").accessibilityLabel("Pip")
        }.menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var library: Library?
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        Task { @MainActor in library?.openFile(url) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { library?.pip.state.folders.isEmpty != false }
    /// Holt, was inzwischen auf anderen Geräten gelernt wurde.
    func applicationDidBecomeActive(_ notification: Notification) { Task { @MainActor in await Sync.shared.refresh() } }
    /// Vor dem Beenden noch abgleichen, höchstens 20 Sekunden lang.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let sync = Sync.shared
            guard sync.enabled, sync.dirty, !sync.running, sync.unavailable == nil else { return .terminateNow }
            var answered = false
            let reply = { if !answered { answered = true; sender.reply(toApplicationShouldTerminate: true) } }
            Task { await sync.now(quiet: true, anytime: true); reply() }
            Task { try? await Task.sleep(for: .seconds(20)); reply() }
            return .terminateLater
        }
    }
    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            try? library?.backup(force: false)
            library?.close()
        }
    }
}

struct KartoCommands: Commands {
    @Bindable var library: Library
    var body: some Commands {
        #if !KARTO_TESTFASSUNG
        CommandGroup(after: .appInfo) { Button(Updater.shared.title) { Updater.shared.open() }.disabled(Updater.shared.phase == .checking) }
        #endif
        CommandGroup(replacing: .appSettings) {
            Button("Einstellungen") { library.go(.settings) }.keyboardShortcut(",")
        }
        CommandGroup(replacing: .sidebar) {
            Button(library.sidebarOpen ? "Seitenleiste ausblenden" : "Seitenleiste zeigen") { library.sidebarOpen.toggle() }.keyboardShortcut("s", modifiers: [.command, .control])
            Button(library.showAgent ? "Agent ausblenden" : "Agent zeigen") { library.showAgent.toggle() }.keyboardShortcut("j")
            Button("Neuer Chat") { library.agent.newChat(); library.showAgent = true; library.composing += 1 }.keyboardShortcut("j", modifiers: [.command, .shift])
            Divider()
        }
        CommandGroup(replacing: .newItem) {
            Button("Neue Karte") { library.compose(in: library.currentDeckID) }.keyboardShortcut("n")
            Button("Neuer Stapel") { library.sheet = .newDeck(parent: nil) }.keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Bild abdecken") { library.sheet = .occlusion(deck: library.currentDeckID) }
            Divider()
            Button("Anki übernehmen") { library.go(.anki) }
            Button("Datei importieren") { library.pickImport() }.keyboardShortcut("i", modifiers: [.command, .shift])
            Button("Exportieren") { library.sheet = .export(deck: library.currentDeckID) }.keyboardShortcut("e", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .undoRedo) {
            // Textfelder behalten ihr eigenes Undo.
            Button("Widerrufen") { if !editText("undo:") { library.undo() } }.keyboardShortcut("z")
            Button("Wiederholen") { if !editText("redo:") { library.redo() } }.keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandMenu("Gehe zu") {
            Button("Befehle") { library.showPalette.toggle() }.keyboardShortcut("k")
            Divider()
            Button("Heute") { library.go(.today) }.keyboardShortcut("1")
            Button("Alle Karten") { library.go(.cards) }.keyboardShortcut("2")
            Button("Analyse") { library.go(.stats) }.keyboardShortcut("3")
        }
        CommandMenu("Stapel") {
            Button("Lernen") { if let id = library.currentDeckID { library.study(id) } }
                .keyboardShortcut(.return).disabled(library.currentDeckID == nil)
            Button("Karten verwalten") { if let id = library.currentDeckID { library.go(.manage(id)) } }.keyboardShortcut("k", modifiers: [.command, .shift]).disabled(library.currentDeckID == nil)
            Button("Optionen") { if let id = library.currentDeckID { library.go(.options(id)) } }
                .keyboardShortcut("o", modifiers: [.command, .shift]).disabled(library.currentDeckID == nil)
            Button("Notiztypen") { library.sheet = .noteTypes() }
        }
    }

    private func editText(_ action: String) -> Bool {
        guard let responder = NSApp.keyWindow?.firstResponder else { return false }
        let isText = responder is NSText || String(describing: type(of: responder)).contains("WKWebView") && library.session == nil
        return isText && NSApp.sendAction(Selector((action)), to: nil, from: nil)
    }
}
