import SwiftUI

@main
struct KartoApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @AppStorage("appearance") private var appearance = "system"
    @State private var library: Library?
    @State private var failure: String?

    init() {
        do { _library = State(initialValue: try Library()) }
        catch { _failure = State(initialValue: error.localizedDescription) }
    }

    private func applyAppearance() {
        NSApp.appearance = ["light": NSAppearance.Name.aqua, "dark": .darkAqua][appearance].flatMap(NSAppearance.init(named:))
    }

    var body: some Scene {
        Window("Karto", id: "main") {
            Group {
                if let library {
                    RootView().environment(library).onAppear { delegate.library = library }
                } else {
                    EmptyState(glyph: .box, title: failure ?? "Sammlung konnte nicht geöffnet werden")
                }
            }
            .frame(minWidth: 980, minHeight: 640)
            .onChange(of: appearance, initial: true) { applyAppearance() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 800)
        .commands { if let library { KartoCommands(library: library) } }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var library: Library?
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        Task { @MainActor in library?.openFile(url) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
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
            Button("Notiztypen") { library.sheet = .noteTypes }
        }
    }

    private func editText(_ action: String) -> Bool {
        guard let responder = NSApp.keyWindow?.firstResponder else { return false }
        let isText = responder is NSText || String(describing: type(of: responder)).contains("WKWebView") && library.session == nil
        return isText && NSApp.sendAction(Selector((action)), to: nil, from: nil)
    }
}
