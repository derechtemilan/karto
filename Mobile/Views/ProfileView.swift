import SwiftUI

extension Library {
    struct Profile: Identifiable { let id: Int64; let name: String; let deck: Int64; let uses: Int }

    /// Benutzte Lernprofile mit je einem Stapel, über den sich das Profil ändern lässt. Das häufigste zuerst.
    var profiles: [Profile] {
        var used: [Int64: (deck: Int64, uses: Int)] = [:]
        for deck in flatDecks where !deck.filtered {
            guard let preset = try? core.details(of: deck.id).preset else { continue }
            used[preset, default: (deck.id, 0)].uses += 1
        }
        let names = Dictionary(uniqueKeysWithValues: ((try? presets(for: 1))?.all ?? []).map { ($0.config.id, $0.config.name) })
        return used.compactMap { id, use in names[id].map { Profile(id: id, name: $0, deck: use.deck, uses: use.uses) } }.sorted { ($1.uses, $0.name) < ($0.uses, $1.name) }
    }
}

/// Konto und alles Einstellbare. Änderungen gelten kurz nach der letzten Eingabe.
struct ProfileView: View {
    @Environment(Library.self) private var library
    @Environment(Flow.self) private var flow
    @AppStorage("appearance") private var appearance = "system"
    @State private var profiles: [Library.Profile] = []
    @State private var profile: Int64 = 0
    @State private var draft = PresetDraft()
    @State private var saved = PresetDraft()
    @State private var dayStart = 4
    @State private var savedDayStart = 4
    /// Gilt nur, solange sich seit dem Export nichts geändert hat.
    @State private var export: (url: URL, revision: Int)?
    private let account = Account.shared
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink { AccountPage() } label: {
                        HStack(spacing: 12) {
                            Icon(.user, size: 24).frame(width: 44, height: 44).background(.primary.opacity(0.07), in: .circle)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(account.session == nil ? "Anmelden" : "Konto").font(.headline)
                                if let email = account.session?.user.email { Text(email).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                            }
                        }
                    }
                    NavigationLink { SyncPage() } label: {
                        LabeledContent { Text(Sync.shared.enabled ? Sync.shared.provider.name : L("Aus")) } label: { Label(L("Sync"), glyph: .move) }
                    }
                }
                Section {
                    Picker("Darstellung", selection: $appearance) { Text("System").tag("system"); Text("Hell").tag("light"); Text("Dunkel").tag("dark") }
                }
                Section("Pro Tag") {
                    if profiles.count > 1 {
                        Picker(Word.preset, selection: $profile) { ForEach(profiles) { Text($0.name).tag($0.id) } }
                    }
                    NumberRow(title: L("Neue Karten"), value: number(\.newPerDay)).focused($typing)
                    NumberRow(title: L("Wiederholungen"), value: number(\.reviewsPerDay), step: 10).focused($typing)
                }
                Section("Lernen") {
                    if draft.fsrs {
                        VStack(alignment: .leading, spacing: 4) {
                            LabeledContent("Zielquote", value: Double(draft.config.desiredRetention).formatted(.percent.precision(.fractionLength(0))))
                            Slider(value: $draft.config.desiredRetention, in: 0.7...0.97, step: 0.01) { Text("Zielquote") }.tint(Theme.due)
                        }
                    }
                    Toggle("Ton automatisch abspielen", isOn: Binding { !draft.config.disableAutoplay } set: { draft.config.disableAutoplay = !$0 }).tint(Theme.due)
                    Picker("Neuer Tag beginnt um", selection: $dayStart) { ForEach(0..<24, id: \.self) { Text("\($0) Uhr").tag($0) } }
                }
                Section("Sammlung") {
                    Button { flow.picking = true } label: { Label(L("Importieren"), glyph: .importFile) }
                    if let export, export.revision == library.revision { ShareLink(item: export.url) { Label(L("Datei teilen"), glyph: .exportFile) } }
                    else { Button { Task { await makeExport() } } label: { Label(library.busy ?? L("Exportieren"), glyph: .exportFile) }.disabled(library.busy != nil) }
                    NavigationLink { BackupPage() } label: { Label(L("Sicherungen"), glyph: .history) }
                }
                Section {
                    Link(destination: Website.support) { Text("Hilfe") }
                    Link(destination: Website.privacy) { Text("Datenschutz") }
                    NavigationLink("Lizenzen") { LicensePage() }
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                } footer: {
                    Image("AppLogo").resizable().scaledToFit().frame(width: 48, height: 48).opacity(0.55)
                        .frame(maxWidth: .infinity).padding(.top, 28).padding(.bottom, 12).accessibilityHidden(true)
                }
            }
            .safeAreaBar(edge: .top) { Header(L("Einstellungen")) }
            .navigationTitle("Einstellungen").toolbarVisibility(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Fertig") { typing = false } }
            }
        }
        .onAppear { refresh() }
        // Import und Sync können die Einstellungen ersetzen. Offene Eingaben bleiben stehen.
        .onChange(of: library.quietRevision) { if library.session == nil, draft == saved, dayStart == savedDayStart { refresh() } }
        .onChange(of: profile) { save(); load() }
        .onDisappear { save() }
        .task(id: [draft.config.hashValue, dayStart]) {
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { save() }
        }
    }

    private func refresh() {
        profiles = library.profiles
        if !profiles.contains(where: { $0.id == profile }) { profile = profiles.first?.id ?? 0 }
        dayStart = Int(library.value(of: .dayStart)) ?? 4; savedDayStart = dayStart
        load()
    }
    private var deck: Int64 { deck(of: profile) }
    private func deck(of id: Int64) -> Int64 { profiles.first { $0.id == id }?.deck ?? 1 }
    private func number(_ path: WritableKeyPath<DeckConfig, UInt32>) -> Binding<Int> {
        Binding { Int(draft.config[keyPath: path]) } set: { draft.config[keyPath: path] = UInt32(max(0, $0)) }
    }
    private func load() {
        do { draft = try library.presetDraft(for: deck); saved = draft } catch { library.errorMessage = error.localizedDescription }
    }
    private func save() {
        do {
            if draft != saved { try library.save(draft, for: deck(of: saved.preset.id)); saved = draft }
            if dayStart != savedDayStart { try library.set(.dayStart, to: String(dayStart)); savedDayStart = dayStart }
        } catch { library.errorMessage = error.localizedDescription }
    }

    /// Ganze Sammlung mit Lernstand und Medien, zum Zurückspielen auf den Mac.
    private func makeExport() async {
        save()
        let url = FileManager.default.temporaryDirectory.appending(path: "Karto \(Date.now.formatted(.iso8601.year().month().day())).colpkg")
        try? FileManager.default.removeItem(at: url)
        let done: Bool? = await library.changeSlow(L("Wird exportiert"), reloading: false) { try $0.exportCollection(to: url, media: true); return true }
        // Der Kern schließt die Sammlung beim Export.
        library.reopen()
        if done == true { export = (url, library.revision) }
    }
}

/// Frühere Stände. Zurückspielen sichert vorher den jetzigen.
struct BackupPage: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var files: [(url: URL, date: Date)] = []
    @State private var chosen: URL?
    var body: some View {
        List(files, id: \.url) { file in
            Button { chosen = file.url } label: { Text(file.date.formatted(date: .long, time: .shortened)).foregroundStyle(.primary) }
        }
        .overlay {
            if library.busy != nil { ProgressView() } else if files.isEmpty { ContentUnavailableView("Noch keine Sicherung", image: Glyph.history.name(filled: false)) }
        }
        .disabled(library.busy != nil)
        .navigationTitle("Sicherungen")
        .toolbar {
            Button("Jetzt sichern") { do { try library.backup() } catch { library.errorMessage = error.localizedDescription }; load() }
        }
        .alert("Diesen Stand zurückholen?", isPresented: Binding { chosen != nil } set: { if !$0 { chosen = nil } }, presenting: chosen) { url in
            Button("Zurückholen", role: .destructive) { Task { await library.importCollection(url); load() } }
            Button("Abbrechen", role: .cancel) {}
        } message: { _ in Text("Er ersetzt deine ganze Sammlung. Der jetzige Stand wird vorher gesichert.") }
        .onAppear { load() }
    }
    private func load() {
        let all = (try? FileManager.default.contentsOfDirectory(at: library.backupFolder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        files = all.filter { $0.pathExtension == "colpkg" }
            .map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }.sorted { $0.date > $1.date }
    }
}

/// Eigene Tageslimits eines Stapels.
struct LimitSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let deck: Deck
    @State private var draft = PresetDraft()
    @State private var own = false
    @State private var new = 20
    @State private var reviews = 200
    var body: some View {
        NavigationStack {
            Form {
                Toggle("Eigene Limits", isOn: $own).tint(Theme.due)
                Section("Pro Tag") {
                    NumberRow(title: L("Neue Karten"), value: $new)
                    NumberRow(title: L("Wiederholungen"), value: $reviews, step: 10)
                }
                .disabled(!own).foregroundStyle(own ? .primary : .secondary)
            }
            .navigationTitle("Tageslimits").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .cancel) { dismiss() } label: { Label(L("Abbrechen"), glyph: .close) } }
                ToolbarItem(placement: .confirmationAction) { Button(role: .confirm) { save() } label: { Label(L("Sichern"), glyph: .check) } }
            }
            .onChange(of: own) { if !own { new = Int(draft.config.newPerDay); reviews = Int(draft.config.reviewsPerDay) } }
        }
        .presentationDetents([.medium])
        .onAppear {
            guard let found = try? library.presetDraft(for: deck.id) else { return }
            draft = found; own = found.limits.new != nil || found.limits.review != nil
            new = Int(found.limits.new ?? found.config.newPerDay)
            reviews = Int(found.limits.review ?? found.config.reviewsPerDay)
        }
    }
    private func save() {
        if own { draft.limits.new = UInt32(new); draft.limits.review = UInt32(reviews) } else { draft.limits.new = nil; draft.limits.review = nil }
        do { try library.save(draft, for: deck.id) } catch { library.errorMessage = error.localizedDescription }
        dismiss()
    }
}
