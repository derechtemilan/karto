import AnkiCore
import SwiftUI

/// Hält die letzte Runde fest, bis der Bildschirm ausgeblendet ist. Auch eine neue Runde läuft im selben Bildschirm.
struct StudyHost: View {
    @Environment(Library.self) private var library
    @State private var last: ReviewSession?
    var body: some View {
        ZStack {
            if let session = library.session ?? last { StudyScreen(session: session).id(ObjectIdentifier(session)) }
        }
        .onChange(of: library.session.map(ObjectIdentifier.init), initial: true) { if let session = library.session { last = session } }
    }
}

/// Die Karte füllt den Bildschirm, bedient wird über schwebendes Glas.
struct StudyScreen: View {
    @Environment(Library.self) private var library
    let session: ReviewSession
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    @Namespace private var glass
    @State private var asksDelete = false
    @State private var wantsMore = false
    @State private var showsCounts = false
    @State private var asksTime = false
    /// Höhe des sicheren Bereichs oben.
    @State private var brow: CGFloat = 0

    private static let bar: CGFloat = 44, controls: CGFloat = 58

    private var cardScheme: ColorScheme { session.queued == nil ? scheme : session.background?.scheme ?? scheme }
    private var ground: Color {
        guard session.queued != nil, let color = session.background else { return Theme.canvas }
        return Color(uiColor: color)
    }
    private var flag: Int { Int((session.queued?.card.flags ?? 0) & 7) }

    var body: some View {
        ZStack {
            ground.ignoresSafeArea()
            if session.resting { rest } else if session.queued == nil { finished } else {
                CardWebView(controller: session.controller, html: session.html).ignoresSafeArea()
            }
        }
        .overlay(alignment: .top) { if session.queued != nil { fade(.top, Self.bar + 28) } }
        .overlay(alignment: .bottom) { if session.queued != nil { fade(.bottom, Self.controls + 28) } }
        .overlay(alignment: .top) { bar.padding(.horizontal, 16).padding(.top, 4).environment(\.colorScheme, cardScheme) }
        .overlay(alignment: .bottom) {
            if session.queued != nil { controls.padding(.horizontal, 16).padding(.bottom, 4).environment(\.colorScheme, cardScheme) }
        }
        .onGeometryChange(for: [CGFloat].self) { [$0.safeAreaInsets.top, $0.safeAreaInsets.bottom] } action: {
            // Die Tastatur berücksichtigt WebKit selbst. Doppelt gerechnet rutscht die Frage aus dem Bild.
            let screen = session.controller.web.window?.safeAreaInsets.bottom ?? $0[1]
            if brow != $0[0] { brow = $0[0] }
            session.controller.inset(top: $0[0] + Self.bar + 12, bottom: min($0[1], screen) + Self.controls + 16)
        }
        .statusBarHidden()
        .onAppear { session.controller.onTap = { [weak session] in session?.reveal() } }
        .onChange(of: library.revision) { session.refresh() }
        .onChange(of: asksDelete || wantsMore || showsCounts || asksTime) { library.keysBusy = $1 }
        .sensoryFeedback(.impact(weight: .light), trigger: session.showsAnswer) { $1 }
        .sensoryFeedback(.impact(weight: .medium), trigger: session.answered)
        .sensoryFeedback(.success, trigger: session.queued == nil) { $1 }
        .sheet(isPresented: $wantsMore) { MoreSheet(deckID: session.deckID).scrollIndicators(.hidden) }
        .asksStudyTime($asksTime) { session.setLimit($0) }
        .confirmationDialog("Karte löschen?", isPresented: $asksDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { session.delete() }
        } message: { Text("Alle Karten dieser Notiz werden gelöscht.") }
        .alert("Das hat nicht geklappt", isPresented: Binding { library.errorMessage != nil } set: { if !$0 { library.errorMessage = nil } }) {
            Button("OK") {}
        } message: { Text(library.errorMessage ?? "") }
    }

    /// Langer Text läuft unter den Leisten weich aus, statt zwischen den Knöpfen zu stehen.
    /// Die Fläche bis zum Bildschirmrand ragt nur über. Den sicheren Bereich hier zu messen, führt mit der Tastatur zu einer Endlosschleife im Layout.
    private func fade(_ edge: VerticalEdge, _ height: CGFloat) -> some View {
        LinearGradient(stops: [.init(color: ground, location: 0), .init(color: ground.opacity(0.94), location: 0.6), .init(color: ground.opacity(0), location: 1)],
                       startPoint: edge == .top ? .top : .bottom, endPoint: edge == .top ? .bottom : .top)
            .frame(height: height)
            // Oben nur bis zum Bildschirmrand. Mehr zöge beim Schließen als Block hinter der Ansicht her und bliebe unten stehen, bis sie ganz weg ist.
            .background(alignment: edge == .top ? .top : .bottom) { ground.frame(height: edge == .top ? brow : 400).offset(y: edge == .top ? -brow : 400) }
            .allowsHitTesting(false)
    }

    // MARK: Leiste

    private var bar: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                round(.close, L("Lernen beenden")) { session.end() }
                Spacer(minLength: 0)
                round(.undo, L("Letzte Antwort widerrufen"), underMenu: true) { session.undo() }.disabled(!session.canUndo)
                if session.queued != nil {
                    Menu { menu } label: { Icon(.more, size: 22).frame(width: Self.bar, height: Self.bar).contentShape(.circle) }
                        .foregroundStyle(.primary).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Mehr")
                }
            }
            .overlay { if session.queued != nil { meter } }
        }
    }
    /// Interaktives Glas fängt auch Tipper ab, die dem aufgeklappten Menü darüber gelten. Dann ginge „Markierung“ nicht auf.
    /// Was unter dem Menü liegt, bekommt darum ruhiges Glas und wird beim Drücken nur blasser.
    private func round(_ glyph: Glyph, _ name: String, underMenu: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { Icon(glyph, size: 22).frame(width: Self.bar, height: Self.bar).contentShape(.circle) }
            .buttonStyle(FadingButtonStyle(dims: underMenu)).glassEffect(.regular.interactive(!underMenu), in: .circle).accessibilityLabel(name)
    }

    private var meter: some View {
        Button { showsCounts = true } label: { gauge }
        // Ruhiges Glas, weil das Menü darüber aufklappt, siehe `round`.
        .buttonStyle(.plain).glassEffect(.regular, in: .capsule)
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.3).onEnded { _ in showsCounts = true })
        .sensoryFeedback(.selection, trigger: showsCounts) { $1 }
        // Der Rand hält den Pfeil des Fensters auf Abstand, so weit wie die Knöpfe voneinander. Das Fenster hat das Aussehen der App, nicht das der Karte.
        .padding(.vertical, 8)
        .popover(isPresented: $showsCounts) { counts.environment(\.colorScheme, scheme).presentationCompactAdaptation(.popover) }
        .padding(.vertical, -8)
        .accessibilityLabel(L("\(session.left) Karten übrig: \(session.new) neu, \(session.learn) lernen, \(session.due) fällig") + (session.limit > 0 ? L(", noch \(library.studyTime.clock)") : ""))
    }

    private var gauge: some View {
        HStack(spacing: 9) {
            if flag > 0 { Icon(.flag, size: 15, filled: true).foregroundStyle(Theme.flags[flag]) }
            if session.paused { Icon(.pause, size: 15, filled: true) }
            // Markierung, Uhr und Pause nehmen ihren Platz vom Balken. Sonst wüchse die Pille bis an die Knöpfe daneben.
            PartBar(parts: [(session.new, Theme.new), (session.learn, Theme.learn), (session.due, Theme.due)], rest: session.answered).frame(width: max(20, 80 - (flag > 0 ? 24 : 0) - (session.limit > 0 ? 16 : 0) - (session.paused ? 24 : 0)), height: 6)
            if session.limit > 0 { Text(library.studyTime.clock).foregroundStyle(session.timeUp ? Theme.warning : .primary) }
            else if session.config.showTimer {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = session.elapsed(at: context.date)
                    Text("\(seconds / 60):\(String(format: "%02d", seconds % 60))").foregroundStyle(session.reminder ? Theme.warning : .secondary)
                }
            } else { Text(session.left, format: .number).contentTransition(.numericText()) }
        }
        .font(.subheadline.monospacedDigit().weight(.medium))
        .padding(.horizontal, 16).frame(height: Self.bar).contentShape(.capsule)
        .animation(still ? nil : .snappy, value: session.left)
    }

    /// Was der Balken oben zeigt, in genauen Zahlen.
    private var counts: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(session.left.asCards) übrig").font(.headline)
            Figures(new: session.new, learn: session.learn, due: session.due)
            if session.answered > 0 { Text("\(session.answered) schon beantwortet").font(.subheadline).foregroundStyle(.secondary) }
            if session.limit > 0 {
                Divider()
                HStack {
                    Text(session.timeUp ? "Nach dieser Karte ist Schluss" : "Noch \(library.studyTime.clock)").font(.subheadline.monospacedDigit())
                    Spacer()
                    if !session.timeUp {
                        Button(session.paused ? "Weiter" : "Pause") { session.setPaused(!session.paused); showsCounts = false }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                    }
                }
            }
        }
        .frame(width: 250, alignment: .leading).padding(20)
    }

    @ViewBuilder private var menu: some View {
        if !session.rendered.questionAudio.isEmpty || !session.rendered.answerAudio.isEmpty {
            Button { session.replay() } label: { Label(L("Ton erneut abspielen"), glyph: .volume) }
        }
        Menu { FlagPicker(flag: flag) { session.flag($0) } } label: { FlagPicker.label(L("Markierung"), flag) }
        Menu { StudyTimeChoices(asks: $asksTime) { session.setLimit($0) } } label: { Label(L("Lernzeit"), glyph: .time) }
        Divider()
        Button { session.bury() } label: { Label(L("Bis morgen zurückstellen"), glyph: .moon) }
        Button { session.suspend() } label: { Label(L("Aussetzen"), glyph: .pause) }
        Divider()
        Button(role: .destructive) { asksDelete = true } label: { Label(L("Karte löschen"), glyph: .delete) }.tint(.red)
    }

    // MARK: Antworten

    private var controls: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if session.showsAnswer {
                    rating(.again, L("Nochmal"), 0); rating(.hard, L("Schwer"), 1); rating(.good, L("Gut"), 2); rating(.easy, L("Einfach"), 3)
                } else {
                    // Weiß auf dunklen Karten, dunkel auf hellen, wie „Jetzt lernen“.
                    Button { session.reveal() } label: {
                        Text("Antwort zeigen").font(.headline).foregroundStyle(Color(uiColor: .systemBackground))
                            .frame(maxWidth: .infinity).frame(height: Self.controls).contentShape(.capsule)
                    }
                    .buttonStyle(.plain).glassEffect(.regular.tint(.primary).interactive(), in: .capsule).glassEffectID(2, in: glass)
                }
            }
        }
        .frame(maxWidth: 560)
        .animation(still ? nil : .smooth(duration: 0.28), value: session.showsAnswer)
    }
    private func rating(_ value: Anki_Scheduler_CardAnswer.Rating, _ title: String, _ index: Int) -> some View {
        let interval = session.intervals[safe: index] ?? ""
        return Button { session.answer(value) } label: {
            VStack(spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(interval).font(.caption).opacity(0.72)
            }
            .lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 6)
            .frame(maxWidth: .infinity).frame(height: Self.controls).contentShape(.capsule)
        }
        .buttonStyle(FadingButtonStyle()).glassEffect(.regular.interactive(), in: .capsule).glassEffectID(index, in: glass)
        .accessibilityLabel("\(title), \(interval)")
    }

    // MARK: Fertig

    /// Die gewählte Zeit ist um, es warten aber noch Karten.
    private var rest: some View {
        VStack(spacing: 28) {
            VStack(spacing: 10) {
                Icon(.time, size: 44).foregroundStyle(Theme.due)
                Text("\(session.limit.asMinutes) geschafft").font(.title2.weight(.semibold))
                Text("\(session.answered.asAnswers), \(session.left) übrig").foregroundStyle(.secondary)
            }
            VStack(spacing: 12) {
                MainButton(L("Weiterlernen")) { session.setLimit(session.limit) }
                Button("Zur Übersicht") { session.end() }.buttonStyle(.glass).controlSize(.large)
            }
            .frame(maxWidth: 300)
        }
        .padding(24)
    }

    private var finished: some View {
        VStack(spacing: 28) {
            VStack(spacing: 10) {
                Icon(.done, size: 44).foregroundStyle(Theme.due)
                Text("Fertig für heute").font(.title2.weight(.semibold))
                if session.answered > 0 { Text("\(session.answered.asAnswers) in \(session.minutes.asMinutes)").foregroundStyle(.secondary) }
            }
            VStack(spacing: 12) {
                MainButton(L("Zur Übersicht")) { session.end() }
                Button("Mehr lernen") { wantsMore = true }.buttonStyle(.glass).controlSize(.large)
                if session.congrats?.haveUserBuried == true || session.congrats?.haveSchedBuried == true {
                    Button("Zurückgestellte zeigen") {
                        library.perform { var r = Anki_Scheduler_UnburyDeckRequest(); r.deckID = session.deckID; _ = try $0.unburyDeck(r) }
                        session.load()
                    }
                    .buttonStyle(.glass).controlSize(.large)
                }
            }
            .frame(maxWidth: 300)
        }
        .padding(24)
    }
}

/// Glas reagiert selbst auf Druck, gesperrte Knöpfe treten zurück.
private struct FadingButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var dims = false
    func makeBody(configuration: Configuration) -> some View {
        // Über die Farbe statt über die Deckkraft. Die ginge verloren, sobald ein Knopf daneben gedrückt wird.
        configuration.label.foregroundStyle(Color.primary.opacity(!enabled ? 0.35 : dims && configuration.isPressed ? 0.5 : 1))
    }
}

/// Auswahl der Markierung. Jede Farbe trägt ihre eigene Fahne.
struct FlagPicker: View {
    let flag: Int
    let set: (Int) -> Void
    var body: some View {
        Picker("Markierung", selection: Binding { flag } set: { set($0) }) {
            ForEach(0..<8, id: \.self) { Self.label(Theme.flagNames[$0], $0).tag($0) }
        }
        .pickerStyle(.inline).labelsHidden()
    }
    static func label(_ title: String, _ flag: Int) -> some View {
        Label { Text(title) } icon: { Image(uiImage: images[flag]) }
    }
    /// Menüs färben Symbole selbst ein, nur ein fertig gefärbtes Bild behält seine Farbe.
    private static let images: [UIImage] = Theme.flags.enumerated().map { index, color in
        let image = UIImage(named: Glyph.flag.name(filled: index > 0), in: .karto, with: nil) ?? UIImage()
        return index == 0 ? image.withRenderingMode(.alwaysTemplate) : image.withTintColor(UIColor(color), renderingMode: .alwaysOriginal)
    }
}

/// Zusätzliche Runde außerhalb der Tageslimits.
struct MoreSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let deckID: Int64
    @State private var mode = StudyMode.new
    @State private var amount = 10
    @State private var problem: String?
    var body: some View {
        NavigationStack {
            Form {
                Picker("Runde", selection: $mode) { ForEach(StudyMode.allCases) { Text($0.name).tag($0) } }
                    .pickerStyle(.inline).labelsHidden().onChange(of: mode) { amount = mode.start; problem = nil }
                Section { NumberRow(title: mode.question, value: $amount, range: 1...9999, step: mode == .forgot || mode == .ahead ? 1 : 5) } footer: {
                    if let problem { Text(problem).foregroundStyle(Theme.danger) } else { Text(mode.unit) }
                }
            }
            .navigationTitle("Mehr lernen").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .cancel) { dismiss() } label: { Label(L("Abbrechen"), glyph: .close) } }
                ToolbarItem(placement: .confirmationAction) { Button("Lernen") { start() } }
            }
        }
        .presentationDetents([.fraction(0.72), .large])
    }
    private func start() {
        guard let target = library.prepare(mode, amount: amount, deck: deckID) else {
            problem = library.errorMessage; library.errorMessage = nil; return
        }
        dismiss()
        library.study(target)
    }
}
