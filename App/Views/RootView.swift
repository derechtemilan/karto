import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(Library.self) private var library
    @State private var dropping = false

    var body: some View {
        @Bindable var library = library
        ZStack {
            if let session = library.session {
                ReviewView(session: session).transition(.opacity)
            } else {
                NavigationSplitView {
                    Sidebar().navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 340)
                } detail: {
                    // Bewusst kein .inspector: zusammen mit der Kartenansicht gerät AppKit in eine Layout-Schleife und stürzt ab.
                    HStack(spacing: 0) {
                        detail.frame(maxWidth: .infinity, maxHeight: .infinity)
                        if library.showAgent { Divider(); AgentPanel().frame(width: 350) }
                    }
                    .background(Theme.canvas)
                }
            }
            if library.showPalette { CommandPalette() }
        }
        .animation(.easeOut(duration: 0.18), value: library.session == nil)
        .overlay(alignment: .bottom) { notice }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.accent, lineWidth: 3).padding(6).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: { ["apkg", "colpkg", "csv", "txt", "tsv"].contains($0.pathExtension.lowercased()) }) else { return false }
            library.openFile(url); return true
        } isTargeted: { dropping = $0 }
        .sheet(item: $library.sheet) { sheet in SheetContent(sheet: sheet) }
        .alert("Das hat nicht geklappt", isPresented: .init(get: { library.errorMessage != nil }, set: { if !$0 { library.errorMessage = nil } })) {
            Button("OK") {}
        } message: { Text(library.errorMessage ?? "") }
    }

    @ViewBuilder private var detail: some View {
        switch library.route {
        case .cards: CardsView(scope: "", title: "Karten").id("cards")
        case .stats: StatsView()
        case .deck(let id): DeckView(deckID: id).id(id)
        case .tag(let tag): CardsView(scope: "tag:" + quoted(tag), title: tag).id(tag)
        case .today, nil: TodayView()
        }
    }

    @ViewBuilder private var notice: some View {
        if let busy = library.busy {
            HStack(spacing: 10) { ProgressView().controlSize(.small); Text(busy) }.modifier(NoticeStyle())
        } else if let toast = library.toast {
            Text(toast).modifier(NoticeStyle()).transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: toast) { try? await Task.sleep(for: .seconds(2.2)); if !Task.isCancelled { withAnimation { library.toast = nil } } }
        }
    }
}

private struct NoticeStyle: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.callout.weight(.medium)).padding(.horizontal, 16).frame(height: 36)
            .background(.regularMaterial, in: .capsule).overlay(Capsule().strokeBorder(Theme.line))
            .padding(.bottom, 20)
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
