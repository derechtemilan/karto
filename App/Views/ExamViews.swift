import AnkiCore
import SwiftUI

/// Legt Termin und Kapitel einer Prüfung fest und zeigt gleich, was das für jeden Tag heißt.
struct ExamSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var dismiss
    let deckID: Int64
    @State private var date = Date.now
    @State private var finalDays = 3
    @State private var excluded = Set<Int64>()
    @State private var seconds = 8.0

    private var deck: Deck? { library.deck(deckID) }
    private var chapters: [Deck] { (deck?.children ?? []).filter { !$0.filtered } }
    private var draft: Exam { Exam(deck: deckID, date: date, finalDays: finalDays, excluded: chapters.map(\.id).filter(excluded.contains)) }

    var body: some View {
        let plan = library.plan(for: draft), minutes = plan?.minutes(seconds: seconds, due: (deck?.due ?? 0) + (deck?.learn ?? 0)) ?? 0
        SheetFrame(title: library.exam(for: deckID) == nil ? "Prüfung festlegen" : "Prüfung ändern", width: chapters.isEmpty ? 340 : 600) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 26) {
                    MonthPicker(date: $date, first: library.studyDay).frame(width: 296)
                    if !chapters.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Kapitel").font(.system(size: 13, weight: .medium)).frame(height: 30)
                            ScrollView { VStack(spacing: 1) { ForEach(chapters) { row($0) } } }.scrollIndicators(.never).frame(maxHeight: 226)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                HStack {
                    Text("Schlussrunde").font(.system(size: 13.5)).foregroundStyle(.secondary)
                    Spacer()
                    NumberField(name: "Tage", value: $finalDays, range: 1...14)
                    Text(finalDays == 1 ? "Tag" : "Tage").font(.system(size: 13.5)).frame(width: 36, alignment: .leading)
                }
                .tip("In diesen Tagen kommt alles Gelernte noch einmal dran")
                if let plan {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(plan.countdown).font(.system(size: 14, weight: .medium))
                        Text(plan.newLeft == 0 ? "Keine neuen Karten mehr offen" : "\(plan.perDay) neue \(plan.perDay == 1 ? "Karte" : "Karten") pro Tag, etwa \(minutes.asMinutes)").font(.system(size: 13.5)).foregroundStyle(.secondary)
                        if minutes > 60 { Text(chapters.isEmpty ? "Das ist viel. Ein späterer Termin hilft." : "Das ist viel. Lass Kapitel weg oder wähle einen späteren Termin.").font(.system(size: 13)).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
                    }
                }
            }
            .padding(.horizontal, 22)
        } footer: {
            Button("Abbrechen") { dismiss() }.buttonStyle(QuietButtonStyle())
            Button("Sichern") { let exam = draft; dismiss(); library.setExam(exam) }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                .disabled(plan == nil || (!chapters.isEmpty && excluded.count == chapters.count))
        }
        .onAppear {
            if let exam = library.exam(for: deckID) { date = exam.date; finalDays = exam.finalDays; excluded = Set(exam.excluded) }
            else { date = Calendar.current.date(byAdding: .day, value: 14, to: library.studyDay) ?? .now }
        }
        .task { if let pace = await library.pace() { seconds = pace } }
    }

    private func row(_ deck: Deck) -> some View {
        let on = !excluded.contains(deck.id)
        return Button { if on { excluded.insert(deck.id) } else { excluded.remove(deck.id) } } label: {
            HStack(spacing: 9) {
                Icon(on ? .done : .empty, size: 18).foregroundStyle(on ? .primary : .tertiary)
                Text(deck.name).font(.system(size: 13.5)).lineLimit(1).foregroundStyle(on ? .primary : .secondary)
                Spacer(minLength: 6)
                Text(deck.total, format: .number).font(.system(size: 12.5).monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 9).frame(height: 34)
        }
        .buttonStyle(WashButtonStyle(radius: 9)).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Ein Monat zum Anklicken.
struct MonthPicker: View {
    @Binding var date: Date
    let first: Date
    @State private var shift = 0
    private var calendar: Calendar { var calendar = Calendar.current; calendar.locale = Locale(identifier: "de_DE"); calendar.firstWeekday = 2; return calendar }
    private var month: Date {
        let start = calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
        return calendar.date(byAdding: .month, value: shift, to: start) ?? start
    }

    var body: some View {
        let month = month, days = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        let lead = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                Text(month.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "de_DE")))).font(.system(size: 13.5, weight: .medium)).padding(.leading, 10)
                Spacer()
                IconButton(.back, "Voriger Monat", size: 15) { shift -= 1 }.disabled(month <= first)
                IconButton(.back, "Nächster Monat", size: 15) { shift += 1 }.scaleEffect(x: -1)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
                ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], id: \.self) { Text($0).font(.system(size: 11.5)).foregroundStyle(.secondary).frame(height: 22) }
                ForEach(0..<42, id: \.self) { cell in
                    if cell >= lead, cell < lead + days, let day = calendar.date(byAdding: .day, value: cell - lead, to: month) {
                        let selected = calendar.isDate(day, inSameDayAs: date)
                        Button { date = day; shift = 0 } label: {
                            Text("\(cell - lead + 1)").font(.system(size: 13, weight: selected ? .semibold : .regular).monospacedDigit())
                                .foregroundStyle(selected ? AnyShapeStyle(Theme.canvas) : AnyShapeStyle(.primary))
                                .frame(width: 32, height: 32).background(selected ? Theme.ink : .clear, in: .circle)
                        }
                        .buttonStyle(WashButtonStyle(radius: 16)).disabled(day < first).opacity(day < first ? 0.3 : 1)
                        .accessibilityLabel(day.formatted(date: .long, time: .omitted)).accessibilityAddTraits(selected ? .isSelected : [])
                    } else { Color.clear.frame(height: 32) }
                }
            }
        }
    }
}

/// Eine anstehende Prüfung mit dem, was heute dafür zu tun ist.
struct ExamCard: View {
    @Environment(Library.self) private var library
    let exam: Exam
    let seconds: Double
    /// Auf der Startseite und in Kapiteln steht der Stapel dabei und lässt sich öffnen.
    var named = false
    @State private var plan: ExamPlan?

    /// Führt zum Stapel. Wer schon dort ist, ändert den Termin.
    private func open(_ deck: Deck) { if named { library.open(deck) } else { library.sheet = .exam(exam.deck) } }

    var body: some View {
        Group {
            if let plan, let deck = library.deck(exam.deck) {
                Panel(radius: 14) {
                    Button { open(deck) } label: {
                        HStack(spacing: 13) {
                            Icon(.calendar, size: 20).foregroundStyle(plan.final ? Theme.warning : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(named ? "\(deck.name): \(plan.countdown)" : plan.countdown).font(.system(size: 14, weight: .medium)).lineLimit(1)
                                Text(detail(plan, deck)).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer(minLength: 8)
                            // Hält den Platz frei für die Knöpfe darüber.
                            controls(plan).hidden()
                        }
                        .padding(.leading, 16).padding(.trailing, 10).padding(.vertical, 12)
                    }
                    .buttonStyle(WashButtonStyle(radius: 0)).accessibilityLabel("\(deck.name), \(plan.countdown)")
                    .overlay(alignment: .trailing) { controls(plan).padding(.trailing, 10) }
                }
            // Ohne Inhalt liefe die Aufgabe darunter nie los.
            } else { Color.clear.frame(height: 1) }
        }
        .task(id: "\(library.revision) \(exam)") { plan = library.plan(for: exam) }
    }
    private func controls(_ plan: ExamPlan) -> some View {
        HStack(spacing: 8) {
            if plan.round > 0 { Button("Schlussrunde") { library.startRound(exam) }.buttonStyle(QuietButtonStyle()) }
            IconMenu(.more, "Prüfung") {
                MenuEntry.item("Ändern", keys: "E", glyph: .edit) { library.sheet = .exam(exam.deck) }
                MenuEntry.item("Entfernen", keys: "⌫", destructive: true, glyph: .delete) { library.removeExam(exam.deck) }
            }
        }
    }
    private func detail(_ plan: ExamPlan, _ deck: Deck) -> String {
        if plan.final {
            if plan.round == 0, plan.newLeft > 0 { return "\(plan.newLeft.asCards) noch nie gelernt, \(plan.perDay) pro Tag" }
            let round = plan.round > 0 ? "Heute noch \(plan.round.asCards) in der Schlussrunde" : "Schlussrunde für heute geschafft"
            return plan.newLeft > 0 ? "\(round), \(plan.newLeft) noch nie gelernt" : round
        }
        return plan.newLeft == 0 ? "Alle Karten sind eingeführt" : "\(plan.perDay) neue \(plan.perDay == 1 ? "Karte" : "Karten") pro Tag, etwa \(plan.minutes(seconds: seconds, due: deck.due + deck.learn).asMinutes)"
    }
}

/// Lernzeit der nächsten Runde.
struct StudyTimeButton: View {
    @Environment(Library.self) private var library
    var body: some View {
        let time = library.studyTime
        ChoiceButton(title: time.limit == 0 ? "Ohne Zeitlimit" : time.started ? "Noch \(time.clock)" : time.limit.asMinutes) { library.timeMenu { library.setStudyTime($0) } }
            .accessibilityLabel("Lernzeit").tip("Lernzeit")
    }
}

extension Library {
    @MenuBuilder func timeMenu(pick: @escaping @MainActor (Int) -> Void) -> [MenuEntry] {
        let current = studyTime.limit
        if studyTime.spent >= 1, current > 0 {
            MenuEntry.item("Neu starten", glyph: .retry) { pick(current) }
            MenuEntry.divider
        }
        MenuEntry.item("Ohne Zeitlimit", checked: current == 0) { pick(0) }
        for value in [15, 25, 45] { MenuEntry.item(value.asMinutes, checked: current == value) { pick(value) } }
        MenuEntry.divider
        MenuEntry.item("Andere Zeit", checked: ![0, 15, 25, 45].contains(current)) {
            self.question = .init(title: "Lernzeit in Minuten", placeholder: "30", text: current > 0 ? String(current) : "") { text in
                guard let value = Int(text.filter(\.isNumber)), 1...600 ~= value else { self.toast = "Bitte 1 bis 600 Minuten"; return }
                pick(value)
            }
        }
    }
    /// Sekunden je Antwort aus den letzten 30 Tagen.
    func pace() async -> Double? {
        var request = Anki_Stats_GraphsRequest(); request.days = 31
        return (try? await client.runAsync { [request] in try $0.graphs(request) }).map { StudyStats($0, days: 30).pace }
    }
}
