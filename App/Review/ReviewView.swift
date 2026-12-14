import AnkiCore
import SwiftUI

struct ReviewView: View {
    @Environment(Library.self) private var library
    let session: ReviewSession
    @State private var editing: Int64?
    @State private var confirmDelete = false
    @Environment(\.colorScheme) private var scheme

    private var flag: Int { Int((session.queued?.card.flags ?? 0) & 7) }
    /// Helle Karten brauchen dunkle Bedienelemente und umgekehrt, egal welches Aussehen die App hat.
    private var cardScheme: ColorScheme {
        guard let color = session.background else { return scheme }
        return 0.299 * color.redComponent + 0.587 * color.greenComponent + 0.114 * color.blueComponent > 0.55 ? .light : .dark
    }

    var body: some View {
        VStack(spacing: 0) {
            bar
            if session.queued != nil { card } else { finished }
        }
        .sheet(item: $editing) { id in
            EditNoteSheet(noteID: id) { session.load() }.environment(\.inSheet, true)
        }
        .confirmationDialog("Notiz mit allen Karten löschen?", isPresented: $confirmDelete) {
            Button("Löschen", role: .destructive) { session.delete() }
        }
        .background { shortcuts }
        // Auch die Kopfzeile nimmt die Farbe der Karte an, so wirkt nichts abgeschnitten.
        .background(session.background.map { Color(nsColor: $0) } ?? Theme.canvas)
        .environment(\.barColor, .clear)
        .environment(\.colorScheme, cardScheme)
    }

    private var bar: some View {
        PageBar(title: library.deck(session.deckID)?.name ?? "") {
            IconButton(.back, "Lernen beenden", keys: "Esc") { session.end() }
        } actions: {
            if session.queued != nil {
                if flag > 0 { Icon(.flag, size: 16, filled: true).foregroundStyle(Theme.flags[flag]).padding(.trailing, 4).tip("Markierung \(Theme.flagNames[flag])") }
                Counts(new: session.new, learn: session.learn, due: session.due, width: 34).padding(.trailing, 10)
            }
            IconButton(.cards, "Karten verwalten") { library.go(.deck(session.deckID)) }
            IconButton(.undo, "Letzte Antwort widerrufen", keys: "⌘Z") { session.undo() }.disabled(library.undoLabel.isEmpty)
            IconMenu(.more, "Mehr") { menu() }.disabled(session.queued == nil)
        }
        .overlay(alignment: .bottom) { progress }
    }

    /// Feine Linie unter der Kopfzeile.
    private var progress: some View {
        GeometryReader { box in
            Rectangle().fill(Theme.accent).frame(width: box.size.width * session.progress)
        }
        .frame(height: 2)
        .animation(.snappy, value: session.progress)
        .accessibilityElement().accessibilityLabel("Fortschritt")
        .accessibilityValue(Text(session.progress, format: .percent.precision(.fractionLength(0))))
    }

    @MenuBuilder private func menu() -> [MenuEntry] {
        MenuEntry.item("Bearbeiten", keys: "E", glyph: .edit) { editing = session.queued?.card.noteID }
        MenuEntry.item("Mit Agent überarbeiten", keys: "A", glyph: .agent) { library.showAgent = true; library.composing += 1 }
        MenuEntry.item("Ton erneut abspielen", keys: "R", glyph: .volume) { session.replay() }
        MenuEntry.menu("Markierung", glyph: .flag) { library.flagMenu(current: flag) { session.flag($0) } }
        MenuEntry.divider
        MenuEntry.item("Bis morgen zurückstellen", keys: "M", glyph: .moon) { session.bury() }
        MenuEntry.item("Aussetzen", keys: "S", glyph: .pause) { session.suspend() }
        MenuEntry.divider
        MenuEntry.item("Löschen", keys: "⌫", destructive: true, glyph: .delete) { confirmDelete = true }
    }

    /// Die Karte füllt die ganze Fläche. Ihr eigener Hintergrund läuft unter der Bewertung weiter.
    private var card: some View {
        VStack(spacing: 0) {
            CardWebView(controller: session.controller, html: session.html).frame(maxWidth: .infinity, maxHeight: .infinity)
            controls.frame(height: 56).padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 22)
        }
    }

    @ViewBuilder private var controls: some View {
        if session.showsAnswer {
            HStack(spacing: 2) {
                rating(.again, "Nochmal", 0); rating(.hard, "Schwer", 1); rating(.good, "Gut", 2); rating(.easy, "Einfach", 3)
            }
            .padding(4)
            .frame(maxWidth: 520).frame(height: 56)
            .background(Theme.surface, in: .capsule)
            .overlay(Capsule().strokeBorder(Theme.line))
        } else {
            Button("Antwort zeigen") { session.reveal() }.buttonStyle(PrimaryButtonStyle(large: true)).tip("Antwort zeigen", "Leertaste")
        }
    }

    private func rating(_ value: Anki_Scheduler_CardAnswer.Rating, _ title: String, _ index: Int) -> some View {
        RatingButton(title: title, interval: session.intervals[safe: index] ?? "", key: "\(index + 1)") { session.answer(value) }
    }

    /// Alle Tasten der Lernansicht. Sie ruhen, solange im Agenten getippt wird.
    @ViewBuilder private var shortcuts: some View {
        ZStack {
            if !library.typing, !library.showPalette {
                Button("") { session.end() }.keyboardShortcut(.cancelAction)
                if session.queued != nil {
                    if session.rendered.expected == nil || session.showsAnswer { Button("") { advance() }.keyboardShortcut(.space, modifiers: []) }
                    Button("") { advance() }.keyboardShortcut(.return, modifiers: [])
                }
                if session.showsAnswer {
                    ForEach(Array([Anki_Scheduler_CardAnswer.Rating.again, .hard, .good, .easy].enumerated()), id: \.offset) { i, rating in
                        Button("") { session.answer(rating) }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [])
                    }
                }
            }
            Button("") { editing = session.queued?.card.noteID }.keyboardShortcut("e")
            Button("") { session.replay() }.keyboardShortcut("r")
        }
        .opacity(0).accessibilityHidden(true)
    }
    private func advance() { session.showsAnswer ? session.answer(.good) : session.reveal() }

    private var finished: some View {
        VStack(spacing: 22) {
            Icon(.done, size: 34).foregroundStyle(Theme.accent)
            VStack(spacing: 6) {
                Text("Fertig für heute").font(.system(size: 22, weight: .semibold))
                if session.answered > 0 {
                    Text("\(session.answered) \(session.answered == 1 ? "Antwort" : "Antworten") in \(session.minutes) \(session.minutes == 1 ? "Minute" : "Minuten")").font(.system(size: 14)).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 8) {
                if session.congrats?.haveUserBuried == true || session.congrats?.haveSchedBuried == true {
                    Button("Zurückgestellte zeigen") {
                        library.perform { var r = Anki_Scheduler_UnburyDeckRequest(); r.deckID = session.deckID; _ = try $0.unburyDeck(r) }
                        session.load()
                    }.buttonStyle(QuietButtonStyle())
                }
                Button("Karten verwalten") { library.go(.deck(session.deckID)) }.buttonStyle(QuietButtonStyle())
                Button("Mehr lernen") { library.sheet = .customStudy(session.deckID) }.buttonStyle(PrimaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Eine Bewertung. Beim Hover steht die Taste an der Stelle des Intervalls, damit nichts verrutscht.
private struct RatingButton: View {
    let title: String, interval: String, key: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text(title).font(.system(size: 14, weight: .medium))
                ZStack {
                    Text(interval).font(.system(size: 11)).foregroundStyle(.secondary).opacity(hover ? 0 : 1)
                    Text("Taste \(key)").font(.system(size: 11)).foregroundStyle(.secondary).opacity(hover ? 1 : 0).accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(WashButtonStyle(radius: 24))
        .onHover { hover = $0 }
        .accessibilityLabel("\(title), \(interval)")
    }
}

extension Int64: @retroactive Identifiable { public var id: Int64 { self } }
