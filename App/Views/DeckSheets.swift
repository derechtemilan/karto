import AnkiCore
import SwiftUI

struct DeckOptionsSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let deckID: Int64
    @State private var data: Anki_DeckConfig_DeckConfigsForUpdate?
    @State private var preset = Anki_DeckConfig_DeckConfig()
    @State private var learn = ""
    @State private var relearn = ""
    @State private var children = false
    @State private var optimizing = false
    @State private var fsrs = true
    @State private var status: String?

    private var presets: [Anki_DeckConfig_DeckConfig] { data?.allConfig.map(\.config) ?? [] }
    private var shared: Int { Int(data?.allConfig.first { $0.config.id == preset.id }?.useCount ?? 0) }

    var body: some View {
        SheetFrame(title: library.deck(deckID)?.name ?? "Optionen", width: 560) {
            Form {
                Section {
                    LabeledContent("Profil") {
                        HStack {
                            Picker("Profil", selection: Binding(get: { preset.id }, set: select)) {
                                ForEach(presets, id: \.id) { Text($0.name).tag($0.id) }
                                if preset.id == 0 { Text(preset.name).tag(Int64(0)) }
                            }.labelsHidden()
                            Button("Kopieren") { preset.id = 0; preset.name += " Kopie" }.disabled(preset.id == 0)
                        }
                    }
                    TextField("Name", text: $preset.name)
                    if shared > 1 { LabeledContent("Verwendet in", value: "\(shared) Stapeln") }
                }
                Section("Pro Tag") {
                    number("Neue Karten", $preset.config.newPerDay, 0...9999)
                    number("Wiederholungen", $preset.config.reviewsPerDay, 0...9999)
                }
                Section("Lernen") {
                    TextField("Lernschritte", text: $learn, prompt: Text("1m 10m"))
                    TextField("Nach Fehler", text: $relearn, prompt: Text("10m"))
                    Picker("Reihenfolge neuer Karten", selection: $preset.config.newCardInsertOrder) {
                        Text("Der Reihe nach").tag(Anki_DeckConfig_DeckConfig.Config.NewCardInsertOrder.due)
                        Text("Zufällig").tag(Anki_DeckConfig_DeckConfig.Config.NewCardInsertOrder.random)
                    }
                    Toggle("Geschwisterkarten zurückstellen", isOn: Binding(get: { preset.config.buryNew && preset.config.buryReviews },
                                                                         set: { preset.config.buryNew = $0; preset.config.buryReviews = $0; preset.config.buryInterdayLearning = $0 }))
                }
                Section("Gedächtnis") {
                    Toggle("FSRS", isOn: $fsrs)
                    if fsrs {
                        LabeledContent("Zielquote") {
                            HStack {
                                Slider(value: $preset.config.desiredRetention, in: 0.7...0.97, step: 0.01)
                                Text(Double(preset.config.desiredRetention), format: .percent.precision(.fractionLength(0))).monospacedDigit().frame(width: 44, alignment: .trailing)
                            }
                        }
                        LabeledContent("Parameter") {
                            HStack {
                                if let status { Text(status).foregroundStyle(.secondary) }
                                if optimizing { ProgressView().controlSize(.small) }
                                Button("Optimieren") { Task { await optimize() } }.disabled(optimizing)
                            }
                        }
                    }
                    number("Höchstes Intervall", $preset.config.maximumReviewInterval, 1...36500)
                }
                Section("Problemkarten") {
                    number("Ab Fehlern", $preset.config.leechThreshold, 1...99)
                    Picker("Aktion", selection: $preset.config.leechAction) {
                        Text("Aussetzen").tag(Anki_DeckConfig_DeckConfig.Config.LeechAction.suspend)
                        Text("Nur markieren").tag(Anki_DeckConfig_DeckConfig.Config.LeechAction.tagOnly)
                    }
                }
                if library.deck(deckID)?.children != nil { Toggle("Auch für Unterstapel", isOn: $children) }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).frame(height: 480)
        } footer: {
            Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(QuietButtonStyle())
            Button("Sichern") { save() }.keyboardShortcut(.defaultAction).buttonStyle(PrimaryButtonStyle())
                .disabled(Steps.parse(learn) == nil || Steps.parse(relearn) == nil)
        }
        .onAppear(perform: load)
    }

    private func number(_ title: String, _ value: Binding<UInt32>, _ range: ClosedRange<Int>) -> some View {
        let int = Binding<Int>(get: { Int(value.wrappedValue) }, set: { value.wrappedValue = UInt32(min(max($0, range.lowerBound), range.upperBound)) })
        return LabeledContent(title) {
            HStack(spacing: 6) {
                TextField(title, value: int, format: .number.grouping(.never)).labelsHidden().multilineTextAlignment(.trailing).frame(width: 70)
                Stepper(title, value: int, in: range).labelsHidden()
            }
        }
    }

    private func load() {
        do {
            var id = DeckID(); id.did = deckID
            let fresh = try library.client.getDeckConfigsForUpdate(id)
            data = fresh; fsrs = fresh.fsrs
            select(fresh.currentDeck.configID)
        } catch { library.errorMessage = error.localizedDescription; dismiss() }
    }
    private func select(_ id: Int64) {
        guard let chosen = presets.first(where: { $0.id == id }) else { return }
        preset = chosen; learn = Steps.format(chosen.config.learnSteps); relearn = Steps.format(chosen.config.relearnSteps); status = nil
    }
    private func optimize() async {
        optimizing = true; defer { optimizing = false }
        var request = Anki_Scheduler_ComputeFsrsParamsRequest()
        request.search = "preset:\(quoted(preset.name)) -is:suspended"
        request.currentParams = preset.config.fsrsParams6
        request.numOfRelearningSteps = UInt32(Steps.parse(relearn)?.count ?? 1)
        do {
            let response = try await library.client.runAsync { [request] in try $0.computeFsrsParams(request) }
            if response.params.isEmpty { status = "Zu wenig Wiederholungen" }
            else { preset.config.fsrsParams6 = response.params; status = "Aus \(response.fsrsItems) Wiederholungen" }
        } catch { status = "Zu wenig Wiederholungen" }
    }
    private func save() {
        guard let data, let learn = Steps.parse(learn), let relearn = Steps.parse(relearn) else { return }
        preset.config.learnSteps = learn; preset.config.relearnSteps = relearn
        var request = Anki_DeckConfig_UpdateDeckConfigsRequest()
        request.targetDeckID = deckID
        request.configs = [preset]   // Das letzte Profil wird dem Stapel zugewiesen.
        request.mode = children ? .applyToChildren : .normal
        request.cardStateCustomizer = data.cardStateCustomizer
        request.limits = data.currentDeck.limits
        request.newCardsIgnoreReviewLimit = data.newCardsIgnoreReviewLimit
        request.applyAllParentLimits = data.applyAllParentLimits
        request.fsrs = fsrs
        request.fsrsHealthCheck = data.fsrsHealthCheck
        if library.perform("Gesichert", { try $0.updateDeckConfigs(request) }) != nil { dismiss() }
    }
}

enum Steps {
    static func format(_ minutes: [Float]) -> String {
        minutes.map { m in
            if m >= 1440, m.truncatingRemainder(dividingBy: 1440) == 0 { return "\(Int(m / 1440))d" }
            if m >= 60, m.truncatingRemainder(dividingBy: 60) == 0 { return "\(Int(m / 60))h" }
            return m < 1 ? "\(Int((m * 60).rounded()))s" : "\(m.formatted(.number.grouping(.never).locale(Locale(identifier: "en"))))m"
        }.joined(separator: " ")
    }
    static func parse(_ text: String) -> [Float]? {
        var result: [Float] = []
        for part in text.split(separator: " ") {
            let unit = part.last!.isLetter ? part.last! : "m"
            guard let value = Float(part.last!.isLetter ? part.dropLast() : part), value > 0,
                  let factor: Float = ["s": 1 / 60, "m": 1, "h": 60, "d": 1440][unit] else { return nil }
            result.append(value * factor)
        }
        return result
    }
}

struct CustomStudySheet: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let deckID: Int64
    enum Mode: String, CaseIterable {
        case new = "Mehr neue Karten", review = "Mehr Wiederholungen", forgot = "Vergessene Karten", ahead = "Vorauslernen", all = "Alle Karten üben"
        var unit: String { switch self { case .new, .review, .all: "Karten"; case .forgot, .ahead: "Tage" } }
        var start: Int { switch self { case .new: 10; case .review: 50; case .all: 100; case .forgot, .ahead: 1 } }
    }
    @State private var mode: Mode = .new
    @State private var amount = 10
    var body: some View {
        SheetFrame(title: "Mehr lernen", width: 400) {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Auswahl", selection: $mode) { ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) } }
                    .pickerStyle(.radioGroup).labelsHidden().onChange(of: mode) { amount = mode.start }
                HStack {
                    TextField("Anzahl", value: $amount, format: .number).labelsHidden().textFieldStyle(.roundedBorder).frame(width: 80)
                    Stepper("Anzahl", value: $amount, in: 1...9999).labelsHidden()
                    Text(mode.unit).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24)
        } footer: {
            Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(QuietButtonStyle())
            Button("Lernen") { start() }.keyboardShortcut(.defaultAction).buttonStyle(PrimaryButtonStyle())
        }
    }
    private func start() {
        var request = Anki_Scheduler_CustomStudyRequest()
        request.deckID = deckID
        let n = max(1, amount)
        switch mode {
        case .new: request.newLimitDelta = Int32(n)
        case .review: request.reviewLimitDelta = Int32(n)
        case .forgot: request.forgotDays = UInt32(n)
        case .ahead: request.reviewAheadDays = UInt32(n)
        case .all: request.cram.kind = .all; request.cram.cardLimit = UInt32(n)
        }
        let before = Set(library.flatDecks.map(\.id))
        guard library.perform(nil, { try $0.customStudy(request) }) != nil else { return }
        dismiss()
        let filtered = library.flatDecks.first { !before.contains($0.id) } ?? library.flatDecks.first { $0.filtered && $0.ready > 0 }
        let usesFiltered = ![.new, .review].contains(mode)
        library.study(usesFiltered ? filtered?.id ?? deckID : deckID)
    }
}
