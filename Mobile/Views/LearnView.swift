import AnkiCore
import SwiftUI

/// Ziele der Startseite.
enum Place: Hashable { case deck(Int64), card(Int64), archive }

/// Startseite: was heute ansteht und alle Stapel.
struct LearnView: View {
    @Environment(Library.self) private var library
    @Environment(Flow.self) private var flow
    @AppStorage("openDecks") private var opened = ""
    @State private var path: [Place] = []
    @State private var graphs: Anki_Stats_GraphsResponse?
    @State private var searching = false
    /// Die Treffer bleiben, bis sie ganz ausgeblendet sind.
    @State private var results = false
    @State private var query = ""
    @FocusState private var typing: Bool
    /// Aufziehen zum Neuladen: wie weit, ob schon weit genug und ob der Finger noch zieht.
    @State private var pull: CGFloat = 0
    @State private var armed = false
    @State private var dragging = false
    @State private var due = false
    private static let reach: CGFloat = 70
    @State private var width: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var still
    private var seconds: Double { graphs.map { StudyStats($0, days: 30).pace } ?? 8 }

    private var open: Set<Int64> { Set(opened.split(separator: ",").compactMap { Int64($0) }) }
    private var hasCards: Bool { !library.archive.isEmpty || library.decks.contains { $0.total > 0 } }
    /// Wiederholungen zuerst, weil sie sonst liegen bleiben. Danach der Stapel mit den meisten neuen Karten.
    private var ready: [Deck] { library.decks.filter { $0.ready > 0 }.sorted { ($0.learn + $0.due, $0.new) > ($1.learn + $1.due, $1.new) } }
    private var front: [Deck] { Array(ready.prefix(Wallet.limit)) }
    private var others: [Deck] { let shown = Set(front.map(\.id)); return decks.filter { !shown.contains($0.id) } }
    private var minutes: Int {
        StudyStats.minutes(new: library.decks.reduce(0) { $0 + $1.new }, learn: library.decks.reduce(0) { $0 + $1.learn }, due: library.decks.reduce(0) { $0 + $1.due }, seconds: seconds)
    }
    /// Ankis leerer Standardstapel muss nicht in der Liste stehen.
    private var decks: [Deck] { library.decks.filter { $0.id != 1 || $0.total > 0 || $0.children != nil } }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                if !hasCards { empty }
                else {
                    // Bleibt beim Suchen stehen, so ist die Liste danach noch an derselben Stelle.
                    // Solange die Filter noch da sind, zöge iOS den Scrolleffekt der Liste bis unter sie. Er läge als Kasten mit harter Kante über den Karten.
                    list.scrollEdgeEffectHidden(results, for: .top).modifier(Fade(shown: !searching, cover: Self.ground))
                    if results {
                        SearchResults(query: query, lift: minutes > 0 ? HeaderTitle.subline : 0) { path.append(.card($0)) }
                            .modifier(Fade(shown: searching)).transition(.asymmetric(insertion: .modifier(active: Fade(shown: false), identity: Fade(shown: true)), removal: .identity))
                    }
                }
            }
            .background(Self.ground)
            .safeAreaBar(edge: .top) { bar }
            .navigationTitle("Lernen").navigationBarTitleDisplayMode(.inline).toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: Place.self) { place in
                switch place {
                case .deck(let id): DeckPage(deckID: id, seconds: seconds, path: $path)
                case .card(let id): CardPage(id: id)
                case .archive: ArchivePage(path: $path)
                }
            }
        }
        .task(id: library.quietRevision) {
            guard library.session == nil, hasCards, let fresh = await library.graphs() else { return }
            graphs = fresh
        }
    }

    // MARK: Leiste

    /// Die Suchleiste wächst aus dem runden Suchknopf und läuft wieder in ihn zurück. Beides ist dieselbe Ansicht,
    /// nur ihre Breite ändert sich. Zwei Ansichten im Wechsel würden springen.
    private var bar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HeaderTitle(text: !hasCards ? "Karto" : library.totalReady == 0 ? L("Geschafft") : library.totalReady.asCards)
                .padding(.trailing, hasCards ? 2 * (Self.knob + Self.gap) : Self.knob + Self.gap)
                .modifier(Pinned()).modifier(Fade(shown: !searching))
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .overlay(alignment: .trailing) {
                    GlassEffectContainer(spacing: Self.gap) {
                        HStack(spacing: Self.gap) {
                            if hasCards { field }
                            side
                        }
                    }
                }
            // Bleibt beim Suchen unsichtbar stehen. Ändert sich die Höhe der Leiste, rutscht die Liste beim Zurückkehren kurz darunter.
            if minutes > 0 { HeaderSubtitle(text: L("Etwa \(minutes.asMinutes)")).modifier(Pinned()).modifier(Fade(shown: !searching)) }
        }
        .modifier(HeaderSpace())
    }
    private static let ground = Color(uiColor: .systemGroupedBackground)
    private static let knob: CGFloat = HeaderTitle.row, gap: CGFloat = 10

    private var field: some View {
        let full = max(Self.knob, width - Self.knob - Self.gap)
        return ZStack(alignment: .leading) {
            // Immer in voller Breite gesetzt, so steht der Text still, während die Leiste ihn freigibt.
            HStack(spacing: 10) {
                TextField("Text oder Schlagwort", text: $query)
                    .focused($typing).submitLabel(.search).autocorrectionDisabled().textInputAutocapitalization(.never)
                if !query.isEmpty { Button { query = "" } label: { Icon(.close, size: 16).foregroundStyle(.secondary).frame(width: 28, height: 44) }.buttonStyle(.plain).accessibilityLabel("Eingabe löschen") }
            }
            .padding(.leading, 46).padding(.trailing, 10).frame(width: full, height: Self.knob)
            .modifier(Fade(shown: searching))
            Icon(.search, size: 22).padding(.leading, 12).opacity(searching ? 0.6 : 1).allowsHitTesting(false)
        }
        .frame(width: searching ? full : Self.knob, height: Self.knob, alignment: .leading)
        .clipShape(.capsule)
        .glassEffect(.regular.interactive(), in: .capsule)
        .overlay {
            if !searching { Button(action: openSearch) { Color.clear.contentShape(.circle) }.buttonStyle(.plain).accessibilityLabel("Suchen") }
        }
    }
    /// Importieren, beim Suchen der Knopf zum Schließen.
    private var side: some View {
        Button { if searching { closeSearch() } else { flow.picking = true } } label: {
            ZStack {
                Icon(.importFile, size: 22).modifier(Fade(shown: !searching, shrinks: true))
                Icon(.close, size: 22).modifier(Fade(shown: searching, shrinks: true))
            }
            .frame(width: Self.knob, height: Self.knob).contentShape(.circle)
        }
        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(searching ? "Suche schließen" : "Importieren")
    }

    private var motion: Animation? { still ? nil : .smooth(duration: 0.34) }
    private func openSearch() {
        withAnimation(motion) { searching = true; results = true } completion: {
            // Die Tastatur hält die App kurz an, beim ersten Mal auch länger. Sie kommt erst, wenn die Leiste steht.
            if searching { typing = true }
        }
    }
    private func closeSearch() {
        typing = false
        withAnimation(motion) { searching = false } completion: {
            // Wer sofort wieder sucht, behält die Treffer.
            if !searching { results = false; query = "" }
        }
    }

    /// Weit genug gezogen, losgelassen und zurückgefedert.
    private var settled: Bool { due && !dragging && pull < 0.5 }

    private var list: some View {
        List {
            // Der Stapel steht im Kopf des Abschnitts. Zeilen schneidet die Liste auf ihre Form zu, beim Aufziehen verschwände sonst die oberste Karte.
            Section {
                if !library.exams.isEmpty {
                    VStack(spacing: 10) {
                        ForEach(library.exams.prefix(3)) { exam in
                            ExamRow(exam: exam, seconds: seconds, named: true) { path.append(.deck(exam.deck)) }
                                .padding(.horizontal, Wallet.inset).padding(.vertical, 16)
                                .background(Color(uiColor: .secondarySystemGroupedBackground), in: Wallet.shape)
                        }
                    }
                    .listRowInsets(.init(top: 0, leading: 0, bottom: 12, trailing: 0)).listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                if let graphs, !graphs.reviews.count.isEmpty { ActivityGrid(graphs: graphs).listRowInsets(.init(top: 8, leading: 0, bottom: 8, trailing: 0)).listRowBackground(Color.clear) }
            } header: {
                Wallet(decks: front, pull: pull) { path.append(.deck($0)) }.textCase(nil).foregroundStyle(.primary).listRowInsets(.init(top: 0, leading: 0, bottom: 12, trailing: 0))
            }
            if !others.isEmpty { Section(front.isEmpty ? Word.decks : L("Weitere Stapel")) { DeckRows(decks: others, open: open, toggle: toggle) { path.append(.deck($0)) } } }
            if !library.archive.isEmpty {
                Section {
                    Button { path.append(.archive) } label: {
                        HStack(spacing: 6) { Icon(.archive, size: 17); Text("Archiv").font(.subheadline.weight(.medium)) }.foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain).listRowInsets(.init()).listRowBackground(Color.clear)
                }
            }
        }
        .listSectionSpacing(20).contentMargins(.top, 0, for: .scrollContent)
        // Statt des Kreisels fächern sich die Karten auf. Loslassen nach genug Weg lädt neu und gleicht ab.
        .onScrollGeometryChange(for: CGFloat.self) { max(0, -($0.contentOffset.y + $0.contentInsets.top)) } action: { _, new in
            pull = new
            if dragging { armed = new > Self.reach }
        }
        // `onScrollPhaseChange` meldet bei Listen keine Berührung, darum schaut eine eigene Geste mit.
        .gesture(Touch { down in
            dragging = down
            if !down, armed { armed = false; due = true }
        })
        // Erst neu laden, wenn die Karten zurückgefedert sind und kurz liegen. Mitten im Federn würde die Liste springen.
        .task(id: settled) {
            guard settled, (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
            due = false; library.reload()
            // Eigene Aufgabe, weil diese hier mit `due` endet.
            Task { await Sync.shared.now(quiet: true) }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: armed) { _, now in now }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label(L("Noch keine Karten"), glyph: .cards)
        } description: {
            Text("Exportiere in Karto oder Anki einen Stapel oder die ganze Sammlung und öffne die Datei hier.")
        } actions: {
            MainButton(L("Datei auswählen")) { flow.picking = true }.frame(maxWidth: 260)
            Button("Beispiel laden") { Samples.install(in: library) }.buttonStyle(.glass).controlSize(.large)
        }
    }

    private func toggle(_ id: Int64) {
        var set = open
        if set.remove(id) == nil { set.insert(id) }
        withAnimation { opened = set.map(String.init).joined(separator: ",") }
    }
}

/// Meldet, ob gerade ein Finger zieht. Scrollen und Tippen laufen ungestört weiter.
private struct Touch: UIGestureRecognizerRepresentable {
    let changed: (Bool) -> Void
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator; pan.cancelsTouchesInView = false
        return pan
    }
    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began: changed(true)
        case .ended, .cancelled, .failed: changed(false)
        default: break
        }
    }
}

/// Überblendet Startseite und Suche im Takt der Suchleiste. Das Alte ist nach gut der Hälfte weg, das Neue kommt erst danach richtig,
/// so liegen beide kaum übereinander. Eigene Animationen mit Verzögerung blitzen auf, wenn gleichzeitig die Tastatur geht.
private struct Fade: ViewModifier, Animatable {
    var animatableData: Double
    private let shown: Bool, shrinks: Bool, cover: Color?
    /// `shrinks` ist für Symbole auf Glas. Dort bliebe beim reinen Ausblenden bis zum Schluss ein Rest stehen.
    /// `cover` deckt zu, statt durchsichtig zu machen. Sonst schiene im Wallet jede Karte durch die nächste.
    init(shown: Bool, shrinks: Bool = false, cover: Color? = nil) {
        self.shown = shown; self.shrinks = shrinks; self.cover = cover; animatableData = shown ? 1 : 0
    }
    func body(content: Content) -> some View {
        let visible = min(1, max(0, (animatableData - 0.4) / 0.6))
        content.scaleEffect(shrinks ? max(0.01, visible) : 1).opacity(cover == nil ? visible : 1)
            .overlay { if let cover { cover.opacity(1 - visible).ignoresSafeArea().allowsHitTesting(false) } }
            .allowsHitTesting(shown).accessibilityHidden(!shown)
    }
}

/// Steht fest an seinem Platz. Sonst gleiten Titel und Unterzeile beim ersten Schließen der Suche schräg von oben herein,
/// weil iOS neben der Deckkraft auch ihre Position animiert.
private struct Pinned: ViewModifier {
    func body(content: Content) -> some View { content.geometryGroup().transaction { $0.animation = nil } }
}

/// Stapel als aufklappbare Liste. Nur Sichtbares wird zur Zeile, so bleiben auch hunderte Stapel flüssig.
struct DeckRows: View {
    @Environment(Library.self) private var library
    let decks: [Deck]
    var open: Set<Int64> = []
    var toggle: ((Int64) -> Void)?
    /// Nennt den Stapel, aus dem ein einzeln archiviertes Kapitel stammt.
    var origins = false
    let choose: (Int64) -> Void

    private var rows: [(deck: Deck, depth: Int)] {
        func flat(_ decks: [Deck], _ depth: Int) -> [(Deck, Int)] {
            decks.flatMap { [($0, depth)] + (open.contains($0.id) ? flat($0.children ?? [], depth + 1) : []) }
        }
        return flat(decks, 0)
    }

    var body: some View {
        let indented = toggle != nil && decks.contains { $0.children != nil }
        ForEach(rows, id: \.deck.id) { deck, depth in
            HStack(spacing: 4) {
                if indented {
                    if deck.children != nil, let toggle {
                        Button { toggle(deck.id) } label: {
                            Icon(.right, size: 20).foregroundStyle(.secondary).rotationEffect(.degrees(open.contains(deck.id) ? 90 : 0)).frame(width: 30, height: 44).contentShape(.rect)
                        }
                        .accessibilityLabel(open.contains(deck.id) ? "Kapitel ausblenden" : "Kapitel zeigen")
                    } else { Color.clear.frame(width: 30, height: 1) }
                }
                Button { choose(deck.id) } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(deck.name).lineLimit(2)
                            if origins, let origin = library.origin(deck) { Text(origin).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        // Im Archiv steht nichts an, dort zählt nur, wie viel darin liegt.
                        if library.isArchived(deck) { Text(deck.total, format: .number).font(.callout.monospacedDigit()).foregroundStyle(.secondary) } else { CountLine(deck: deck) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 40).contentShape(.rect)
                }
            }
            .buttonStyle(.plain)
            .padding(.leading, CGFloat(depth) * 18)
            .listRowInsets(.init(top: 5, leading: indented ? 6 : 16, bottom: 5, trailing: 16))
            .swipeActions(edge: .leading) {
                if deck.ready > 0, !library.isArchived(deck) { Button { library.study(deck.id) } label: { Label(L("Lernen"), glyph: .play) }.tint(Theme.due) }
            }
            .swipeActions(edge: .trailing) { ArchiveButton(deck: deck).tint(.gray) }
            .contextMenu { ArchiveButton(deck: deck) }
        }
    }
}

/// Übersicht eines Stapels.
struct DeckPage: View {
    @Environment(Library.self) private var library
    let deckID: Int64
    let seconds: Double
    @Binding var path: [Place]
    @State private var graphs: Anki_Stats_GraphsResponse?
    @State private var sheet: Sheet?
    @State private var asksDelete = false
    @State private var asksTime = false
    private enum Sheet: Hashable, Identifiable { case more, limits, exam; var id: Self { self } }

    var body: some View {
        if let deck = library.deck(deckID) {
            List {
                Section { head(deck) }
                if !library.isArchived(deck), deck.total > 0 { Section { exam(deck); time } }
                if let children = deck.children {
                    Section("Kapitel") { DeckRows(decks: children) { path.append(.deck($0)) } }
                }
                if let graphs, !graphs.reviews.count.isEmpty { Section { ActivityGrid(graphs: graphs) } }
            }
            .navigationTitle(deck.name).navigationBarTitleDisplayMode(.inline)
            // Der Name steht schon groß im Kopf, oben bleibt er nur für „Zurück“.
            .toolbar(removing: .title)
            .toolbar {
                Menu {
                    if !library.isArchived(deck) {
                        Button { sheet = .more } label: { Label(L("Mehr lernen"), glyph: .flash) }.disabled(deck.total == 0)
                        if !deck.filtered { Button { sheet = .limits } label: { Label(L("Tageslimits"), glyph: .target) } }
                    }
                    ArchiveButton(deck: deck, done: leave)
                    Divider()
                    Button(role: .destructive) { asksDelete = true } label: { Label(L("Stapel löschen"), glyph: .delete) }.tint(.red)
                } label: { Label(L("Mehr"), glyph: .more) }
            }
            .sheet(item: $sheet) { sheet in
                Group { switch sheet { case .more: MoreSheet(deckID: deckID); case .limits: LimitSheet(deck: deck); case .exam: ExamSheet(deck: deck, seconds: seconds) } }.scrollIndicators(.hidden)
            }
            .asksStudyTime($asksTime) { library.setStudyTime($0) }
            .alert("„\(deck.name)“ löschen?", isPresented: $asksDelete) {
                Button("Löschen", role: .destructive) { leave(); library.deleteDeck(deckID) }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text(deck.filtered ? "Die Karten kehren in ihre Stapel zurück." : "\(deck.total.asCards) samt Lernstand \(deck.total == 1 ? L("wird") : L("werden")) gelöscht.")
            }
            .task(id: library.quietRevision) {
                guard library.session == nil else { return }
                graphs = await library.graphs("deck:" + quoted(deck.path))
            }
        } else { ContentUnavailableView("Stapel nicht mehr da", image: Glyph.deck.name(filled: false)) }
    }

    @ViewBuilder private func exam(_ deck: Deck) -> some View {
        if let exam = library.examCovering(deck) {
            let own = exam.deck == deck.id
            ExamRow(exam: exam, seconds: seconds, named: !own) { if own { sheet = .exam } else { path.append(.deck(exam.deck)) } }.padding(.vertical, 4)
        } else if !deck.filtered {
            Button { sheet = .exam } label: {
                HStack(spacing: 14) { Icon(.calendar, size: 24).foregroundStyle(.secondary); Text("Prüfung festlegen"); Spacer() }.contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }
    private var time: some View {
        let time = library.studyTime
        return Menu { StudyTimeChoices(asks: $asksTime) { library.setStudyTime($0) } } label: {
            HStack(spacing: 14) {
                Icon(.time, size: 24).foregroundStyle(.secondary)
                Text("Lernzeit")
                Spacer(minLength: 4)
                Text(time.limit == 0 ? L("Ohne Zeitlimit") : time.started ? L("Noch \(time.clock)") : time.limit.asMinutes).monospacedDigit().foregroundStyle(.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func leave() { path.removeAll { $0 == .deck(deckID) } }

    private func head(_ deck: Deck) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                Text(deck.name).font(.title2.weight(.semibold))
                Text(subtitle(deck)).foregroundStyle(.secondary)
            }
            if library.isArchived(deck) {
                MainButton(L("Wiederherstellen")) { leave(); library.toggleArchive(deck) }
            } else if deck.ready > 0 {
                Figures(new: deck.new, learn: deck.learn, due: deck.due)
                MainButton(L("Jetzt lernen")) { library.study(deck.id) }
            } else if deck.total > 0 {
                Button { sheet = .more } label: { Text("Mehr lernen").frame(maxWidth: .infinity) }.buttonStyle(.glass).controlSize(.large)
            }
        }
        .padding(.vertical, 8)
    }
    private func subtitle(_ deck: Deck) -> String {
        if library.isArchived(deck) { return L("Im Archiv, \(deck.total.asCards)") }
        if deck.total == 0 { return L("Noch keine Karten") }
        if deck.ready > 0 { return L("\(deck.ready.asCards), etwa \(StudyStats.minutes(new: deck.new, learn: deck.learn, due: deck.due, seconds: seconds).asMinutes)") }
        guard let next = graphs?.futureDue.futureDue.filter({ $0.key > 0 && $0.value > 0 }).min(by: { $0.key < $1.key }) else { return L("Für heute geschafft") }
        return L("Für heute geschafft, \(next.key == 1 ? L("morgen") : L("in \(next.key) Tagen")) \(next.value == 1 ? L("kommt") : L("kommen")) \(Int(next.value).asCards)")
    }
}
