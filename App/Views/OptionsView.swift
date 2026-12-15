import AnkiCore
import SwiftUI

/// Alle Optionen eines Stapels auf einer Seite. Die Bereiche stehen links in der Seitenleiste.
struct OptionsView: View {
    @Environment(Library.self) private var library
    let deckID: Int64
    @State private var draft = PresetDraft()
    @State private var saved = PresetDraft()
    @State private var defaults = PresetDraft()
    @State private var presets: [(config: Anki_DeckConfig_DeckConfig, uses: Int)] = []
    @State private var optimizing = false
    @State private var status = ""

    private var sections: [Setting.Section] { Setting.Section.allCases.filter { section in section != .general && !settings(section).isEmpty } }
    private func settings(_ section: Setting.Section) -> [Setting] { Setting.all.filter { $0.section == section && ($0.scope == .preset || $0 == .fsrs) && !($0.classic && draft.fsrs) && !($0 == .retention && !draft.fsrs) } }

    var body: some View {
        @Bindable var library = library
        VStack(spacing: 0) {
            PageBar(title: L("Optionen")) { IconButton(.back, L("Zurück"), keys: "Esc") { leave() }; Breadcrumb(path: library.deck(deckID)?.path ?? "", whole: true) } actions: {
                if draft != saved { Button("Verwerfen") { draft = saved }.buttonStyle(QuietButtonStyle()) }
                Button("Sichern") { save() }.buttonStyle(PrimaryButtonStyle()).disabled(draft == saved).tip("Sichern", "⌘S").padding(.trailing, 4)
            }
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 30) {
                        profile
                        ForEach(sections) { section in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(section.name).font(.system(size: 14, weight: .medium)).padding(.leading, 2)
                                RowPanel {
                                    ForEach(settings(section)) { setting in
                                        SettingRow(setting: setting, value: value(setting), standard: setting.read(defaults))
                                    }
                                    if section == .memory, draft.fsrs { optimize }
                                }
                            }
                            .id(section)
                        }
                    }
                    .frame(maxWidth: 660).padding(.horizontal, Theme.gutter).padding(.vertical, 30).frame(maxWidth: .infinity)
                }
                .onChange(of: library.optionsJump) { if let section = library.optionsJump { withAnimation(.snappy) { scroll.scrollTo(section, anchor: .top) }; library.optionsJump = nil } }
            }
        }
        .onAppear(perform: load)
        .background {
            if !library.keysBusy { Button("") { leave() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
            Button("") { save() }.keyboardShortcut("s").opacity(0).accessibilityHidden(true)
        }
    }

    private func value(_ setting: Setting) -> Binding<String> {
        Binding(get: { setting.read(draft) }, set: { text in if let clean = setting.normalize(text) { setting.write(&draft, clean) } })
    }

    private var profile: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Word.preset).font(.system(size: 14, weight: .medium)).padding(.leading, 2)
            RowPanel {
                FormRow(title: draft.preset.name) {
                    let uses = presets.first { $0.config.id == draft.preset.id }?.uses ?? 0
                    if uses > 1 { Text("Gilt für \(uses) Stapel").font(.system(size: 13)).foregroundStyle(.secondary) }
                    IconMenu(.more, L("Profile"), size: 16) {
                        for item in presets { MenuEntry.item(item.config.name, checked: item.config.id == draft.preset.id) { draft.preset = item.config } }
                        MenuEntry.divider
                        MenuEntry.item(L("Als neues Profil"), glyph: .copy) {
                            library.question = .init(title: L("Neues Profil"), placeholder: L("Name"), text: library.deck(deckID)?.name ?? "") { draft.preset.id = 0; draft.preset.name = $0 }
                        }
                        MenuEntry.item(L("Umbenennen"), glyph: .edit) { library.question = .init(title: L("Profil umbenennen"), placeholder: L("Name"), text: draft.preset.name) { draft.preset.name = $0 } }
                        MenuEntry.item(L("Löschen"), destructive: true, enabled: draft.preset.id > 1, glyph: .delete) {
                            library.confirmation = .init(title: L("Profil \(draft.preset.name) löschen?"), detail: L("Stapel mit diesem Profil bekommen das Standardprofil."), button: L("Löschen")) {
                                draft.removed.append(draft.preset.id); draft.preset = presets.first { $0.config.id == 1 }?.config ?? presets[0].config; save()
                            }
                        }
                    }
                }
                if library.deck(deckID)?.children != nil {
                    FormRow(title: L("Auch den Unterstapeln zuweisen")) { Toggle("Unterstapel", isOn: $draft.children).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Theme.accent) }
                }
            }
        }
    }

    private var optimize: some View {
        FormRow(title: L("An dein Gedächtnis anpassen")) {
            if !status.isEmpty { Text(status).font(.system(size: 13)).foregroundStyle(.secondary) }
            if optimizing { ProgressView().controlSize(.small) }
            Button("Berechnen") { Task { await compute() } }.buttonStyle(QuietButtonStyle()).disabled(optimizing)
        }
    }

    private func load() {
        do {
            let data = try library.presets(for: deckID)
            presets = data.allConfig.map { ($0.config, Int($0.useCount)) }.sorted { $0.0.name.localizedStandardCompare($1.0.name) == .orderedAscending }
            draft = try library.presetDraft(for: deckID); saved = draft
            defaults = PresetDraft(preset: data.defaults)
        } catch { library.errorMessage = error.localizedDescription; library.back() }
    }
    private func save() {
        guard draft != saved else { return }
        do { try library.save(draft, for: deckID); library.toast = L("Gesichert"); load() } catch { library.errorMessage = error.localizedDescription }
    }
    private func leave() {
        guard draft != saved else { return library.back() }
        library.confirmation = .init(title: L("Änderungen sichern?"), button: L("Sichern"), destructive: false) { save(); library.back() }
    }
    private func compute() async {
        optimizing = true; defer { optimizing = false }
        var request = Anki_Scheduler_ComputeFsrsParamsRequest()
        request.search = draft.config.paramSearch.isEmpty ? "preset:\(quoted(draft.preset.name)) -is:suspended" : draft.config.paramSearch
        request.currentParams = draft.config.fsrsParams6
        request.numOfRelearningSteps = UInt32(draft.config.relearnSteps.count)
        do {
            let response = try await library.client.runAsync { [request] in try $0.computeFsrsParams(request) }
            if response.params.isEmpty { status = L("Zu wenig Wiederholungen") } else { draft.config.fsrsParams6 = response.params; status = L("Aus \(response.fsrsItems) Wiederholungen") }
        } catch { status = L("Zu wenig Wiederholungen") }
    }
}

// MARK: Zeilen

/// Zeilen in einer Fläche, dazwischen feine Linien.
struct RowPanel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        Panel(radius: 14) { VStack(spacing: 0) { Group(subviews: content) { rows in
            ForEach(rows) { row in
                if row.id != rows.first?.id { Hairline().padding(.leading, 16) }
                row
            }
        } } }
    }
}

struct FormRow<Content: View>: View {
    let title: String
    var help = ""
    @ViewBuilder var content: Content
    @State private var hover = false
    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 13.5)).lineLimit(2).tipIf(help)
            Spacer(minLength: 12)
            content
        }
        .padding(.horizontal, 16).frame(minHeight: 48)
    }
}

extension View {
    @ViewBuilder func tipIf(_ text: String) -> some View { if text.isEmpty { self } else { tip(text) } }
}

/// Zeigt eine Einstellung passend zu ihrer Art. Weicht sie vom Standard ab, lässt sie sich zurücksetzen.
struct SettingRow: View {
    let setting: Setting
    @Binding var value: String
    var standard: String?
    @State private var text = ""
    @State private var hover = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if case .week = setting.kind { week } else {
                FormRow(title: setting.name, help: setting.help) {
                    if let standard, standard != value { IconButton(.retry, L("Standard: \(setting.display(standard))"), size: 14) { value = standard }.opacity(hover ? 1 : 0) }
                    control
                }
            }
        }
        .contentShape(.rect).onHover { hover = $0 }
        .onChange(of: value, initial: true) { if !focused { text = shown } }
        .onChange(of: focused) { if !focused { commit() } }
    }
    private var shown: String { if case .percent = setting.kind { return Double(value).map { String(Int(($0 * 100).rounded())) } ?? value }; if case .decimal = setting.kind { return value.replacingOccurrences(of: ".", with: Setting.comma) }; return value }
    private func commit() { value = text; text = shown }

    @ViewBuilder private var control: some View {
        switch setting.kind {
        case .toggle:
            Toggle(setting.name, isOn: .init(get: { value == "true" }, set: { value = String($0) })).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Theme.accent)
        case .number(_, let unit): input(unit, width: 84)
        case .decimal: input("", width: 84)
        case .steps: input("", width: 120)
        case .percent(let range):
            Slider(value: .init(get: { Double(value) ?? 0.9 }, set: { value = Setting.decimal($0, 2) }), in: range, step: 0.01).frame(width: 170).tint(Theme.accent)
            Text(setting.display(value)).font(.system(size: 13)).monospacedDigit().frame(width: 40, alignment: .trailing)
        case .choice(let options):
            ChoiceButton(title: setting.display(value)) { for option in options { MenuEntry.item(option.name, checked: option.value == value) { value = option.value } } }
        case .week: EmptyView()
        }
    }
    private func input(_ unit: String, width: CGFloat) -> some View {
        HStack(spacing: 8) {
            TextField(setting.optional ? "Keine" : "", text: $text).textFieldStyle(.plain).font(.system(size: 13.5)).multilineTextAlignment(.trailing).focused($focused).onSubmit(commit)
                .padding(.horizontal, 10).frame(width: width, height: 30).background(.primary.opacity(0.05), in: .rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(focused ? 0.28 : 0)) }
            if !unit.isEmpty { Text(unit).font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 46, alignment: .leading) }
        }
    }
    /// Sieben Tage nebeneinander, je drei Stufen.
    private var week: some View {
        let days = value.split(separator: " ").map { Double($0) ?? 1 }
        return HStack(spacing: 6) {
            ForEach(Array(zip([L("Mo"), L("Di"), L("Mi"), L("Do"), L("Fr"), L("Sa"), L("So")], days).enumerated()), id: \.offset) { i, day in
                Button {
                    var next = days; next[i] = day.1 > 0.9 ? 0.5 : day.1 > 0.1 ? 0 : 1
                    value = next.map { Setting.decimal($0, 1) }.joined(separator: " ")
                } label: {
                    VStack(spacing: 8) {
                        Text(day.0).font(.system(size: 12.5)).foregroundStyle(.secondary)
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 5).fill(.primary.opacity(0.07))
                            RoundedRectangle(cornerRadius: 5).fill(Theme.accent).frame(height: day.1 > 0.9 ? 44 : day.1 > 0.1 ? 22 : 5)
                        }
                        .frame(width: 26, height: 44)
                        Text(day.1 > 0.9 ? "Normal" : day.1 > 0.1 ? "Weniger" : "Minimal").font(.system(size: 11.5))
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                .buttonStyle(WashButtonStyle(radius: 10)).accessibilityLabel("\(day.0): \(day.1 > 0.9 ? L("Normal") : day.1 > 0.1 ? L("Weniger") : L("Minimal"))")
            }
        }
        .padding(10)
    }
}
