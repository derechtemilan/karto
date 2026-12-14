import AnkiCore
import SwiftUI

struct ReviewView: View {
    @Environment(Library.self) private var library
    let session: ReviewSession
    @State private var editing: Int64?
    @State private var confirmDelete = false

    var body: some View {
        VStack(spacing: 0) {
            if session.queued != nil { card } else { finished }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) { progress }
        .background(Theme.canvas)
        .navigationTitle(library.deck(session.deckID)?.name ?? "")
        .toolbar { bar }
        .sheet(item: $editing) { id in
            EditNoteSheet(noteID: id) { session.load() }
        }
        .confirmationDialog("Notiz mit allen Karten löschen?", isPresented: $confirmDelete) {
            Button("Löschen", role: .destructive) { session.delete() }
        }
    }

    /// Feine Linie am oberen Rand.
    private var progress: some View {
        GeometryReader { box in
            Rectangle().fill(Theme.accent).frame(width: box.size.width * session.progress)
        }
        .frame(height: 2)
        .animation(.snappy, value: session.progress)
        .accessibilityElement().accessibilityLabel("Fortschritt")
        .accessibilityValue(Text(session.progress, format: .percent.precision(.fractionLength(0))))
    }

    private var counts: some View {
        Counts(new: session.new, learn: session.learn, due: session.due, width: 30).padding(.trailing, 8)
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button { session.end() } label: { Label("Beenden", systemImage: "chevron.left") }.keyboardShortcut(.cancelAction).help("Beenden")
        }
        if #available(macOS 26, *) {
            ToolbarItem(placement: .primaryAction) { counts }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .primaryAction) { counts }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { session.undo() } label: { Label("Widerrufen", systemImage: "arrow.uturn.backward") }.disabled(library.undoLabel.isEmpty).help("Widerrufen")
            menu
        }
    }

    private var menu: some View {
        Menu {
            Button("Bearbeiten", systemImage: "pencil") { editing = session.queued?.card.noteID }.keyboardShortcut("e")
            Button("Erneut abspielen", systemImage: "speaker.wave.2") { session.replay() }.keyboardShortcut("r")
            Menu("Markierung") {
                ForEach(0..<8) { i in Button(Theme.flagNames[i]) { session.flag(i) } }
            }
            Divider()
            Button("Bis morgen zurückstellen", systemImage: "moon") { session.bury() }
            Button("Aussetzen", systemImage: "pause") { session.suspend() }
            Button("Löschen", systemImage: "trash", role: .destructive) { confirmDelete = true }
        } label: { Label("Mehr", systemImage: "ellipsis") }
            .menuIndicator(.hidden).disabled(session.queued == nil)
    }

    private var card: some View {
        VStack(spacing: 20) {
            CardWebView(controller: session.controller, html: session.html)
                .frame(maxWidth: 820, maxHeight: .infinity)
                .background(Theme.surface)
                .clipShape(.rect(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.line))
                .overlay(alignment: .topTrailing) {
                    if let flag = session.queued?.card.flags, flag > 0 {
                        Image(systemName: "flag.fill").foregroundStyle(Theme.flags[Int(flag & 7)]).padding(16)
                    }
                }
                .shadow(color: .black.opacity(0.05), radius: 16, y: 6)
            controls.frame(height: 56)
        }
        .padding(.horizontal, 32).padding(.top, 20).padding(.bottom, 24)
        .background { shortcuts }
    }

    @ViewBuilder private var controls: some View {
        if session.showsAnswer {
            HStack(spacing: 2) {
                rating(.again, "Nochmal", 0); rating(.hard, "Schwer", 1); rating(.good, "Gut", 2); rating(.easy, "Einfach", 3)
            }
            .padding(4)
            .frame(width: 520, height: 56)
            .background(Theme.surface, in: .capsule)
            .overlay(Capsule().strokeBorder(Theme.line))
        } else {
            Button("Antwort zeigen") { session.reveal() }.buttonStyle(PrimaryButtonStyle(large: true))
        }
    }

    private func rating(_ value: Anki_Scheduler_CardAnswer.Rating, _ title: String, _ index: Int) -> some View {
        Button { session.answer(value) } label: {
            VStack(spacing: 1) {
                Text(title).font(.system(size: 14, weight: .medium))
                Text(session.intervals[safe: index] ?? "").font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(RatingButtonStyle())
        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [])
        .help("Taste \(index + 1)")
    }

    /// Leertaste und Return funktionieren unabhängig davon, welche Schaltfläche sichtbar ist.
    private var shortcuts: some View {
        ZStack {
            if session.rendered.expected == nil || session.showsAnswer {
                Button("") { advance() }.keyboardShortcut(.space, modifiers: [])
            }
            Button("") { advance() }.keyboardShortcut(.return, modifiers: [])
        }
        .opacity(0).accessibilityHidden(true)
    }
    private func advance() { session.showsAnswer ? session.answer(.good) : session.reveal() }

    private var finished: some View {
        VStack(spacing: 22) {
            Icon(.done, size: 52).foregroundStyle(Theme.accent)
            Text("Fertig für heute").font(.largeTitle.weight(.semibold))
            if session.answered > 0 {
                Text("\(session.answered) Karten in \(session.minutes) Min.").font(.title3).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                if session.congrats?.haveUserBuried == true || session.congrats?.haveSchedBuried == true {
                    Button("Zurückgestellte zeigen") {
                        library.perform { var r = Anki_Scheduler_UnburyDeckRequest(); r.deckID = session.deckID; _ = try $0.unburyDeck(r) }
                        session.load()
                    }.buttonStyle(QuietButtonStyle())
                }
                Button("Mehr lernen") { let id = session.deckID; session.end(); library.sheet = .customStudy(id) }.buttonStyle(QuietButtonStyle())
                Button("Schließen") { session.end() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension Int64: @retroactive Identifiable { public var id: Int64 { self } }
