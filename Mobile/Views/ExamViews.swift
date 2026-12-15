import AnkiCore
import SwiftUI

/// Eine anstehende Prüfung und was heute dafür zu tun ist.
struct ExamRow: View {
    @Environment(Library.self) private var library
    let exam: Exam
    let seconds: Double
    /// Auf der Startseite und in Kapiteln steht der Stapel dabei.
    var named = false
    let choose: () -> Void
    @State private var plan: ExamPlan?

    var body: some View {
        VStack(spacing: 12) {
            if let plan, let deck = library.deck(exam.deck) {
                Button(action: choose) {
                    HStack(spacing: 14) {
                        Icon(.calendar, size: 24).foregroundStyle(plan.final ? Theme.warning : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(plan.countdown).font(.body.weight(.medium))
                            if named { Text(deck.name).lineLimit(1) }
                            Text(detail(plan, deck)).foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                        Spacer(minLength: 4)
                        Icon(.right, size: 20).foregroundStyle(.tertiary).padding(.trailing, -6)
                    }
                    .multilineTextAlignment(.leading).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityElement(children: .combine)
                if plan.round > 0 { MainButton(L("Schlussrunde starten")) { library.startRound(exam) } }
            }
        }
        .onChange(of: "\(library.quietRevision) \(exam)", initial: true) { if library.session == nil { plan = library.plan(for: exam) } }
    }

    private func detail(_ plan: ExamPlan, _ deck: Deck) -> String {
        if plan.final {
            if plan.round == 0, plan.newLeft > 0 { return L("\(plan.newLeft.asCards) noch nie gelernt, \(plan.perDay) pro Tag") }
            let round = plan.round > 0 ? L("Heute noch \(plan.round.asCards) in der Schlussrunde") : L("Schlussrunde für heute geschafft")
            return plan.newLeft > 0 ? L("\(round), \(plan.newLeft) noch nie gelernt") : round
        }
        return plan.newLeft == 0 ? L("Alle Karten sind eingeführt") : L("\(plan.perDay) neue pro Tag, etwa \(plan.minutes(seconds: seconds, due: deck.due + deck.learn).asMinutes)")
    }
}

/// Legt Termin und Kapitel einer Prüfung fest und zeigt gleich, was das für jeden Tag heißt.
struct ExamSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let deck: Deck
    let seconds: Double
    @State private var date = Date.now
    @State private var finalDays = 3
    @State private var excluded = Set<Int64>()

    private var chapters: [Deck] { (deck.children ?? []).filter { !$0.filtered } }
    private var draft: Exam { Exam(deck: deck.id, date: date, finalDays: finalDays, excluded: chapters.map(\.id).filter(excluded.contains)) }
    private var known: Bool { library.exam(for: deck.id) != nil }

    var body: some View {
        let plan = library.plan(for: draft)
        NavigationStack {
            Form {
                Section {
                    DatePicker("Termin", selection: $date, in: library.studyDay..., displayedComponents: .date).datePickerStyle(.graphical).tint(Theme.due)
                } footer: { if let plan { summary(plan) } }
                Section {
                    Stepper(value: $finalDays, in: 1...14) {
                        LabeledContent("Schlussrunde", value: finalDays == 1 ? L("1 Tag") : L("\(finalDays) Tage"))
                    }
                } footer: { Text("In diesen Tagen kommt alles Gelernte noch einmal dran.") }
                if !chapters.isEmpty { Section("Kapitel") { ForEach(chapters) { chapter($0) } } }
                if known { Section { Button("Prüfung entfernen", role: .destructive) { dismiss(); library.removeExam(deck.id); library.share() }.tint(.red) } }
            }
            .navigationTitle("Prüfung").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .cancel) { dismiss() } label: { Label(L("Abbrechen"), glyph: .close) } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) { let exam = draft; dismiss(); library.setExam(exam); library.share() } label: { Label(L("Sichern"), glyph: .check) }
                        .disabled(plan == nil || (!chapters.isEmpty && chapters.allSatisfy { excluded.contains($0.id) }))
                }
            }
        }
        .onAppear {
            if let exam = library.exam(for: deck.id) { date = exam.date; finalDays = exam.finalDays; excluded = Set(exam.excluded) }
            else { date = Calendar.current.date(byAdding: .day, value: 14, to: library.studyDay) ?? .now }
        }
    }

    private func summary(_ plan: ExamPlan) -> some View {
        let minutes = plan.minutes(seconds: seconds, due: deck.due + deck.learn)
        return VStack(alignment: .leading, spacing: 3) {
            Text(plan.countdown).font(.headline).foregroundStyle(.primary)
            Text(plan.newLeft == 0 ? "Keine neuen Karten mehr offen" : "\(plan.perDay) neue \(Word.card(plan.perDay)) pro Tag, etwa \(minutes.asMinutes)")
            if minutes > 60 { Text(chapters.isEmpty ? "Das ist viel. Ein späterer Termin hilft." : "Das ist viel. Lass Kapitel weg oder wähle einen späteren Termin.").foregroundStyle(Theme.warning) }
        }
        .font(.subheadline).padding(.top, 6)
    }

    private func chapter(_ deck: Deck) -> some View {
        let on = !excluded.contains(deck.id)
        return Button { if on { excluded.insert(deck.id) } else { excluded.remove(deck.id) } } label: {
            HStack(spacing: 12) {
                Icon(on ? .done : .empty, size: 22, filled: on).foregroundStyle(on ? AnyShapeStyle(Theme.due) : AnyShapeStyle(.tertiary))
                Text(deck.name).lineLimit(2).multilineTextAlignment(.leading).foregroundStyle(on ? .primary : .secondary)
                Spacer(minLength: 4)
                Text(deck.total, format: .number).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: Lernzeit

/// Auswahl der Lernzeit für Menüs. „Andere Zeit“ fragt nach, siehe `asksStudyTime`.
struct StudyTimeChoices: View {
    @Environment(Library.self) private var library
    @Binding var asks: Bool
    let pick: (Int) -> Void
    private static let usual = [15, 25, 45]

    var body: some View {
        let time = library.studyTime, own = time.limit > 0 && !Self.usual.contains(time.limit)
        if time.limit > 0, time.spent >= 1 { Button { pick(time.limit) } label: { Label(L("Neu starten"), glyph: .retry) } }
        Picker("Lernzeit", selection: Binding { time.limit } set: { pick($0) }) {
            Text("Ohne Zeitlimit").tag(0)
            ForEach((Self.usual + (own ? [time.limit] : [])).sorted(), id: \.self) { Text($0.asMinutes).tag($0) }
        }
        .pickerStyle(.inline).labelsHidden()
        Button("Andere Zeit") { asks = true }
    }
}

extension View {
    func asksStudyTime(_ shown: Binding<Bool>, pick: @escaping (Int) -> Void) -> some View { modifier(StudyTimeQuestion(shown: shown, pick: pick)) }
}
private struct StudyTimeQuestion: ViewModifier {
    @Binding var shown: Bool
    let pick: (Int) -> Void
    @State private var text = ""
    private var minutes: Int? { Int(text.filter(\.isNumber)).map { min(600, max(1, $0)) } }
    func body(content: Content) -> some View {
        content.alert("Lernzeit in Minuten", isPresented: $shown) {
            TextField("30", text: $text).keyboardType(.numberPad)
            // Nicht sperren, solange nichts dasteht: iOS gäbe den Knopf nach dem Tippen nicht wieder frei.
            Button("Übernehmen") { if let minutes { pick(minutes) }; text = "" }
            Button("Abbrechen", role: .cancel) { text = "" }
        } message: { Text("1 bis 600") }
    }
}

extension Library {
    /// Gleicht nach einer Änderung gleich ab, damit der Mac dasselbe zeigt.
    func share() { Task { await Sync.shared.settle(); await Sync.shared.now(quiet: true) } }
}
