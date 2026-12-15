import AnkiCore
import SwiftUI

struct ReviewView: View {
    @Environment(Library.self) private var library
    let session: ReviewSession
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
            if session.queued != nil { card } else if session.resting { rest } else { finished }
        }
        .onChange(of: library.revision) { session.refresh() }
        .background { shortcuts }
        // Auch die Kopfzeile nimmt die Farbe der Karte an, so wirkt nichts abgeschnitten.
        .background(session.background.map { Color(nsColor: $0) } ?? Theme.canvas)
        .environment(\.barColor, .clear)
        .environment(\.colorScheme, cardScheme)
    }

    private var bar: some View {
        PageBar(title: deck?.name ?? "") {
            IconButton(.back, L("Lernen beenden"), keys: "Esc") { session.end() }
        } actions: {
            if session.queued != nil {
                if flag > 0 { Icon(.flag, size: 15, filled: true).foregroundStyle(Theme.flags[flag]).padding(.trailing, 6).tip(L("Markierung \(Theme.flagNames[flag])")) }
                if session.config.showTimer {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let seconds = session.elapsed(at: context.date)
                        Text("\(seconds / 60):\(String(format: "%02d", seconds % 60))").font(.system(size: 12.5).monospacedDigit()).foregroundStyle(session.reminder ? Theme.warning : .secondary)
                    }
                    .padding(.trailing, 10).tip(L("Zeit für diese Karte"))
                }
                if session.limit > 0 {
                    Button { session.setPaused(!session.paused) } label: {
                        HStack(spacing: 5) {
                            Icon(session.paused ? .play : .pause, size: 13)
                            Text(session.timeUp ? L("Zeit um") : library.studyTime.clock).font(.system(size: 12.5).monospacedDigit())
                        }
                        .foregroundStyle(session.timeUp ? Theme.warning : session.paused ? Theme.ink : .secondary).padding(.horizontal, 8).frame(height: 28)
                    }
                    .buttonStyle(WashButtonStyle(selected: session.paused, radius: 8)).padding(.trailing, 6).disabled(session.timeUp)
                    .accessibilityLabel(session.paused ? "Lernzeit fortsetzen" : "Lernzeit anhalten").tip(session.timeUp ? L("Nach dieser Karte ist Schluss") : session.paused ? L("Weiter") : L("Pause"), session.timeUp ? "" : "P")
                }
                StudyMeter(session: session).padding(.trailing, 8)
            }
            IconButton(.undo, L("Letzte Antwort widerrufen"), keys: "⌘Z", size: 16) { session.undo() }.disabled(library.undoLabel.isEmpty)
            IconMenu(.more, L("Mehr")) { menu() }
        }
    }
    private var deck: Deck? { library.deck(session.deckID) }

    @MenuBuilder private func menu() -> [MenuEntry] {
        if let note = session.queued?.card.noteID {
            MenuEntry.item(L("Bearbeiten"), keys: "E", glyph: .edit) { library.sheet = .editNote(note) }
            MenuEntry.item(L("Mit Agent überarbeiten"), keys: "A", glyph: .chat) { library.showAgent = true; library.composing += 1 }
            MenuEntry.item(L("Ton erneut abspielen"), keys: "R", glyph: .volume) { session.replay() }
            MenuEntry.menu(L("Markierung"), glyph: .flag) { library.flagMenu(current: flag) { session.flag($0) } }
            MenuEntry.menu(L("Lernzeit"), glyph: .time) { library.timeMenu { session.setLimit($0) } }
            MenuEntry.divider
            MenuEntry.item(L("Bis morgen zurückstellen"), keys: "M", glyph: .moon) { session.bury() }
            MenuEntry.item(L("Aussetzen"), keys: "S", glyph: .pause) { session.suspend() }
            MenuEntry.divider
        }
        MenuEntry.item(L("Karten verwalten"), keys: "K", glyph: .manage) { library.go(.manage(session.deckID)) }
        MenuEntry.item(L("Stapeloptionen"), keys: "O", glyph: .settings) { library.go(.options(session.deckID)) }
        if session.queued != nil {
            MenuEntry.divider
            MenuEntry.item(L("Karte löschen"), keys: "⌫", destructive: true, glyph: .delete) {
                library.confirmation = .init(title: L("Karte löschen?"), detail: L("Alle Karten dieser Notiz werden gelöscht. Mit ⌘Z lässt sich das widerrufen."), button: L("Löschen")) { session.delete() }
            }
        }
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
                rating(.again, L("Nochmal"), 0); rating(.hard, L("Schwer"), 1); rating(.good, L("Gut"), 2); rating(.easy, L("Einfach"), 3)
            }
            .padding(4)
            .frame(maxWidth: 520).frame(height: 56)
            .background(Theme.surface, in: .capsule)
            .overlay(Capsule().strokeBorder(Theme.line))
        } else {
            Button("Antwort zeigen") { session.reveal() }.buttonStyle(PrimaryButtonStyle(large: true)).tip("Antwort zeigen", L("Leertaste"))
        }
    }

    private func rating(_ value: Anki_Scheduler_CardAnswer.Rating, _ title: String, _ index: Int) -> some View {
        RatingButton(title: title, interval: session.intervals[safe: index] ?? "", key: "\(index + 1)") { session.answer(value) }
    }

    /// Alle Tasten der Lernansicht. Sie ruhen, solange im Agenten getippt wird.
    @ViewBuilder private var shortcuts: some View {
        ZStack {
            if !library.keysBusy {
                // Esc hebt zuerst eine Auswahl in der Seitenleiste auf.
                if library.marked.isEmpty { Button("") { session.end() }.keyboardShortcut(.cancelAction) }
                if session.queued != nil {
                    if session.rendered.expected == nil || session.showsAnswer { Button("") { advance() }.keyboardShortcut(.space, modifiers: []) }
                    Button("") { advance() }.keyboardShortcut(.return, modifiers: [])
                }
                if session.limit > 0, !session.timeUp, session.rendered.expected == nil || session.showsAnswer { Button("") { session.setPaused(!session.paused) }.keyboardShortcut("p", modifiers: []) }
                if session.showsAnswer {
                    ForEach(Array([Anki_Scheduler_CardAnswer.Rating.again, .hard, .good, .easy].enumerated()), id: \.offset) { i, rating in
                        Button("") { session.answer(rating) }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [])
                    }
                }
            }
            Button("") { library.sheet = session.queued.map { .editNote($0.card.noteID) } }.keyboardShortcut("e")
            Button("") { session.replay() }.keyboardShortcut("r")
        }
        .opacity(0).accessibilityHidden(true)
    }
    private func advance() { session.showsAnswer ? session.answer(.good) : session.reveal() }

    /// Die gewählte Zeit ist um, es warten aber noch Karten.
    private var rest: some View {
        VStack(spacing: 22) {
            Icon(.time, size: 34).foregroundStyle(Theme.accent)
            VStack(spacing: 6) {
                Text("\(session.limit.asMinutes) geschafft").font(.system(size: 22, weight: .semibold))
                Text("\(session.answered) \(session.answered == 1 ? L("Antwort") : L("Antworten")), \(session.left) übrig").font(.system(size: 14)).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button("Zur Übersicht") { session.end() }.buttonStyle(QuietButtonStyle())
                Button("Weiterlernen") { session.setLimit(session.limit) }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(library.keysBusy ? nil : .defaultAction)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var finished: some View {
        VStack(spacing: 22) {
            Icon(.done, size: 34).foregroundStyle(Theme.accent)
            VStack(spacing: 6) {
                Text("Fertig für heute").font(.system(size: 22, weight: .semibold))
                if session.answered > 0 {
                    Text("\(session.answered) \(session.answered == 1 ? L("Antwort") : L("Antworten")) in \(session.minutes) \(session.minutes == 1 ? L("Minute") : L("Minuten"))").font(.system(size: 14)).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 8) {
                if session.congrats?.haveUserBuried == true || session.congrats?.haveSchedBuried == true {
                    Button("Zurückgestellte zeigen") {
                        library.perform { var r = Anki_Scheduler_UnburyDeckRequest(); r.deckID = session.deckID; _ = try $0.unburyDeck(r) }
                        session.load()
                    }.buttonStyle(QuietButtonStyle())
                }
                Button("Zur Übersicht") { session.end() }.buttonStyle(QuietButtonStyle())
                Button("Mehr lernen") { library.sheet = .customStudy(session.deckID) }.buttonStyle(PrimaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Ruhige Anzeige, wie viel noch kommt. Die Zahlen im Einzelnen stehen im Hinweis.
private struct StudyMeter: View {
    let session: ReviewSession
    var body: some View {
        let parts = [(session.new, Theme.new), (session.learn, Theme.learn), (session.due, Theme.due)], total = max(1, session.answered + session.left)
        HStack(spacing: 10) {
            GeometryReader { box in
                HStack(spacing: 1.5) {
                    ForEach(parts.indices, id: \.self) { i in
                        if parts[i].0 > 0 { Capsule().fill(parts[i].1).frame(width: max(3, box.size.width * Double(parts[i].0) / Double(total))) }
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(width: 110, height: 5).background(.primary.opacity(0.09), in: .capsule)
            Text("\(session.left) übrig").font(.system(size: 12.5).monospacedDigit()).foregroundStyle(.secondary)
        }
        .frame(height: 30).contentShape(.rect)
        .animation(.snappy, value: session.left)
        .tip(L("\(session.new) neu, \(session.learn) lernen, \(session.due) fällig"))
        .accessibilityElement(children: .combine).accessibilityLabel("\(session.left) Karten übrig: \(session.new) neu, \(session.learn) lernen, \(session.due) fällig")
    }
}

/// Eine Bewertung. Die Taste dazu steht im Hinweis darüber.
private struct RatingButton: View {
    let title: String, interval: String, key: String
    let action: () -> Void
    var body: some View {
        Button { Tips.shared.clear(); action() } label: {
            VStack(spacing: 1) {
                Text(title).font(.system(size: 14, weight: .medium))
                Text(interval).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(WashButtonStyle(radius: 24))
        .accessibilityLabel("\(title), \(interval)")
        // Der Hinweis hält Abstand zur Kapsel, nicht nur zum Knopf.
        .padding(.vertical, 4).tip(title, key).padding(.vertical, -4)
    }
}

extension Int64: @retroactive Identifiable { public var id: Int64 { self } }
