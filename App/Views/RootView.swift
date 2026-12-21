import SwiftUI
import UniformTypeIdentifiers

/// Drei Spalten: Stapel, Inhalt, Agent. Bewusst ohne NavigationSplitView und .inspector,
/// weil deren Mindestbreiten AppKit in eine Layout-Schleife mit Absturz treiben konnten.
struct RootView: View {
    @Environment(Library.self) private var library
    @AppStorage("sidebarWidth") private var sideWidth = 280.0
    @AppStorage("agentWidth") private var agentWidth = 360.0
    @State private var dropping = false

    var body: some View {
        GeometryReader { box in
            let side = library.sidebarOpen ? sideWidth : 0
            let room = box.size.width - side - 380
            HStack(spacing: 0) {
                if library.sidebarOpen {
                    Sidebar().frame(width: sideWidth)
                    ResizeLine(width: $sideWidth, range: 220...400, leading: true)
                }
                content.frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.canvas).clipped()
                if library.showAgent {
                    ResizeLine(width: $agentWidth, range: 300...max(300, min(620, room)), leading: false)
                    AgentPanel().frame(width: max(300, min(agentWidth, room)))
                }
            }
        }
        .overlay { if library.showPalette { CommandPalette() } }
        // Ein großes Bild liegt auch über Dialogen. Deren Tasten ruhen so lange.
        .overlay { ModalLayer().disabled(PictureStage.shared.picture != nil) }
        .overlay(alignment: .bottom) { notice }
        .overlay {
            if dropping { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.5), lineWidth: 2).padding(6).allowsHitTesting(false) }
        }
        .overlay { AgentPopupLayer() }
        .overlay { PictureLayer() }
        // In einem ruhigen Moment die Webansicht für die nächste Karte bereitlegen.
        .task(id: library.session == nil) {
            guard library.session == nil, (try? await Task.sleep(for: .seconds(0.8))) != nil else { return }
            CardWebController.prepare(media: library.mediaFolder)
        }
        .overlay { TipLayer() }
        .overlay { MenuLayer() }
        .ignoresSafeArea(.container, edges: .top)
        .background { WindowSetup() }
        .dropDestination(for: URL.self) { urls, _ in
            // Folien und andere Unterlagen landen in der Ablage des offenen Stapels. Textdateien bleiben hier ein Import.
            let papers = urls.filter { ShelfReader.reads($0) && $0.pathExtension.lowercased() != "txt" }
            if !papers.isEmpty, library.session == nil, case .deck(let id) = library.route, let deck = library.deck(id), !deck.filtered { library.addToShelf(papers, deck: id); return true }
            guard let url = urls.first(where: { ["apkg", "colpkg", "csv", "txt", "tsv"].contains($0.pathExtension.lowercased()) }) else { return false }
            library.openFile(url); return true
        } isTargeted: { dropping = $0 }
    }

    @ViewBuilder private var content: some View {
        if let session = library.session {
            ReviewView(session: session)
        } else {
            switch library.route {
            case .today: TodayView()
            case .cards: CardsView(scope: library.activeScope, title: L("Alle Karten")).id("cards")
            case .stats: StatsView()
            case .settings: SettingsView()
            case .deck(let id): DeckView(deckID: id).id(id)
            case .manage(let id): ManageView(deckID: id).id(id)
            case .options(let id): OptionsView(deckID: id).id(id)
            case .compose: ComposeView()
            case .anki: AnkiView()
            case .tag(let tag): CardsView(scope: "tag:" + quoted(tag), title: tag).id(tag)
            }
        }
    }

    @ViewBuilder private var notice: some View {
        if let busy = library.busy {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(busy)
                if let job = library.job { JobProgress(job: job) }
            }.modifier(NoticeStyle())
        } else if let toast = library.toast {
            Text(toast).modifier(NoticeStyle())
                .task(id: toast) { try? await Task.sleep(for: .seconds(2.2)); if !Task.isCancelled { library.toast = nil } }
        }
    }
}

/// Anteil einer langen Arbeit und der Knopf zum Abbrechen.
private struct JobProgress: View {
    let job: CoreJob
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
            if let share = job.progress, share > 0 { Text(share, format: .percent.precision(.fractionLength(0))).foregroundStyle(.secondary).monospacedDigit() }
        }
        Button("Abbrechen") { job.cancel() }.buttonStyle(.link)
    }
}

private struct NoticeStyle: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.system(size: 13, weight: .medium)).padding(.horizontal, 16).frame(height: 36)
            .background(Theme.surface, in: .capsule).overlay(Capsule().strokeBorder(Theme.line))
            .shadow(color: .black.opacity(0.14), radius: 12, y: 4).padding(.bottom, 20)
    }
}

struct SheetContent: View {
    let sheet: Sheet
    var body: some View {
        switch sheet {
        case .importFile(let url): ImportSheet(url: url)
        case .export(let deck): ExportSheet(initialDeck: deck)
        case .customStudy(let id): CustomStudySheet(deckID: id)
        case .exam(let id): ExamSheet(deckID: id)
        case .shelf(let file, let page): ShelfPageSheet(nr: file, start: page)
        case .folder(let id): PipFolderSheet(deck: id)
        case .pip(let id): PipSettings(deck: id)
        case .pipCard(let batch, let index): PipCardSheet(batchID: batch, index: index)
        case .noteTypes(let id): NoteTypesSheet(initial: id)
        case .occlusion(let deck): OcclusionSheet(initialDeck: deck)
        case .newDeck(let parent): DeckNameSheet(parent: parent)
        case .deckText(let id): DeckTextSheet(deckID: id)
        case .editNote(let id): EditNoteSheet(noteID: id)
        case .profile: ProfileSheet()
        case .update: UpdateSheet()
        case .login: LoginSheet()
        }
    }
}

struct DeckNameSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var dismiss
    var parent: Int64?
    @State private var name = ""
    @FocusState private var focused: Bool
    var body: some View {
        SheetFrame(title: L("Neuer Stapel"), width: 380) {
            TextField("Name", text: $name).focused($focused).field().padding(.horizontal, 22).onSubmit(save).onAppear { focused = true }
        } footer: {
            Button("Abbrechen") { dismiss() }.buttonStyle(QuietButtonStyle())
            Button("Sichern", action: save).keyboardShortcut(.defaultAction).buttonStyle(PrimaryButtonStyle())
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }
    private func save() {
        let clean = name.trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty else { return }
        dismiss()
        library.createDeck(parent.flatMap { library.deck($0)?.path }.map { $0 + "::" + clean } ?? clean)
    }
}
