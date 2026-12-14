import SwiftUI
import UniformTypeIdentifiers

/// Drei Spalten: Stapel, Inhalt, Agent. Bewusst ohne NavigationSplitView und .inspector,
/// weil deren Mindestbreiten AppKit in eine Layout-Schleife mit Absturz treiben konnten.
struct RootView: View {
    @Environment(Library.self) private var library
    @AppStorage("sidebarWidth") private var sideWidth = 256.0
    @AppStorage("agentWidth") private var agentWidth = 360.0
    @State private var dropping = false

    var body: some View {
        @Bindable var library = library
        GeometryReader { box in
            let side = library.sidebarOpen ? sideWidth : 0
            let room = box.size.width - side - 380
            HStack(spacing: 0) {
                if library.sidebarOpen {
                    Sidebar().frame(width: sideWidth)
                    ResizeLine(width: $sideWidth, range: 210...360, leading: true)
                }
                content.frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.canvas).clipped()
                if library.showAgent {
                    ResizeLine(width: $agentWidth, range: 300...max(300, min(620, room)), leading: false)
                    AgentPanel().frame(width: max(300, min(agentWidth, room)))
                }
            }
        }
        .overlay { if library.showPalette { CommandPalette() } }
        .overlay(alignment: .bottom) { notice }
        .overlay {
            if dropping { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.5), lineWidth: 2).padding(6).allowsHitTesting(false) }
        }
        .overlay { TipLayer() }
        .overlay { MenuLayer() }
        .ignoresSafeArea(.container, edges: .top)
        .background { WindowSetup() }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: { ["apkg", "colpkg", "csv", "txt", "tsv"].contains($0.pathExtension.lowercased()) }) else { return false }
            library.openFile(url); return true
        } isTargeted: { dropping = $0 }
        .sheet(item: $library.sheet) { sheet in SheetContent(sheet: sheet).environment(\.inSheet, true) }
        .alert("Das hat nicht geklappt", isPresented: .init(get: { library.errorMessage != nil }, set: { if !$0 { library.errorMessage = nil } })) {
            Button("OK") {}
        } message: { Text(library.errorMessage ?? "") }
    }

    @ViewBuilder private var content: some View {
        if let session = library.session {
            ReviewView(session: session)
        } else {
            switch library.route {
            case .today: TodayView()
            case .cards: CardsView(scope: "", title: "Alle Karten").id("cards")
            case .stats: StatsView()
            case .settings: SettingsView()
            case .deck(let id): DeckView(deckID: id).id(id)
            case .tag(let tag): CardsView(scope: "tag:" + quoted(tag), title: tag).id(tag)
            }
        }
    }

    @ViewBuilder private var notice: some View {
        if let busy = library.busy {
            HStack(spacing: 10) { ProgressView().controlSize(.small); Text(busy) }.modifier(NoticeStyle())
        } else if let toast = library.toast {
            Text(toast).modifier(NoticeStyle())
                .task(id: toast) { try? await Task.sleep(for: .seconds(2.2)); if !Task.isCancelled { library.toast = nil } }
        }
    }
}

private struct NoticeStyle: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.system(size: 13, weight: .medium)).padding(.horizontal, 16).frame(height: 36)
            .background(Theme.surface, in: .capsule).overlay(Capsule().strokeBorder(Theme.line))
            .shadow(color: .black.opacity(0.14), radius: 12, y: 4).padding(.bottom, 20)
    }
}

private struct SheetContent: View {
    let sheet: Sheet
    var body: some View {
        switch sheet {
        case .addNote(let deck): AddNoteSheet(initialDeck: deck)
        case .importFile(let url): ImportSheet(url: url)
        case .export(let deck): ExportSheet(initialDeck: deck)
        case .deckOptions(let id): DeckOptionsSheet(deckID: id)
        case .customStudy(let id): CustomStudySheet(deckID: id)
        case .noteTypes: NoteTypesSheet()
        case .occlusion(let deck): OcclusionSheet(initialDeck: deck)
        case .newDeck(let parent): DeckNameSheet(parent: parent)
        case .renameDeck(let id, let name): DeckNameSheet(renaming: id, name: name)
        }
    }
}

struct DeckNameSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    var parent: Int64?
    var renaming: Int64?
    @State var name = ""
    var body: some View {
        SheetFrame(title: renaming == nil ? "Neuer Stapel" : "Umbenennen", width: 380) {
            TextField("Name", text: $name).textFieldStyle(.roundedBorder).controlSize(.large).padding(.horizontal, 24).onSubmit(save)
        } footer: {
            Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(QuietButtonStyle())
            Button("Sichern", action: save).keyboardShortcut(.defaultAction).buttonStyle(PrimaryButtonStyle())
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }
    private func save() {
        let clean = name.trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty else { return }
        dismiss()
        if let renaming, let deck = library.deck(renaming) {
            let prefix = deck.path.components(separatedBy: "::").dropLast()
            library.renameDeck(renaming, to: (prefix + [clean]).joined(separator: "::"))
        } else {
            library.createDeck(parent.flatMap { library.deck($0)?.path }.map { $0 + "::" + clean } ?? clean)
        }
    }
}
