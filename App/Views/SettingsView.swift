import AppKit
import SwiftUI

/// Einstellungen im Hauptfenster. Die Bereiche stehen links in der Seitenleiste.
struct SettingsView: View {
    @Environment(Library.self) private var library

    var body: some View {
        @Bindable var library = library
        VStack(spacing: 0) {
            PageBar(title: library.settingsPage.rawValue) {
                Text("Einstellungen").font(.system(size: 13.5)).foregroundStyle(.secondary).padding(.leading, 8)
                Text("/").foregroundStyle(.tertiary).padding(.leading, 4)
            } actions: {
                if !library.sidebarOpen {
                    MenuButton { for page in SettingsPage.allCases { MenuEntry.item(page.rawValue, checked: page == library.settingsPage, glyph: page.glyph) { library.settingsPage = page } } } label: {
                        HStack(spacing: 4) { Text("Bereich").font(.system(size: 13)); Icon(.down, size: 15).foregroundStyle(.secondary) }.padding(.horizontal, 9).frame(height: 30)
                    }
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    switch library.settingsPage {
                    case .appearance: AppearancePage()
                    case .learning: LearningPage()
                    case .agent: AgentPage()
                    case .account: AccountPage()
                    case .data: DataPage()
                    }
                }
                .frame(maxWidth: library.settingsPage == .agent ? 860 : 620)
                .padding(Theme.gutter).frame(maxWidth: .infinity)
            }
        }
        .background {
            if !library.typing, !library.showPalette {
                Button("") { library.leaveSettings() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
            }
        }
    }
}

// MARK: Bausteine

private struct Group<Content: View>: View {
    var title = ""
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !title.isEmpty { Text(title).font(.system(size: 13, weight: .medium)).padding(.leading, 2) }
            Panel { VStack(spacing: 0) { SwiftUI.Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Hairline().padding(.leading, 16) }
                    row
                }
            } } }
        }
    }
}

private struct Row<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(.system(size: 13)).lineLimit(1)
            Spacer(minLength: 12)
            content
        }
        .padding(.horizontal, 16).frame(minHeight: 46)
    }
}

/// Schreibt über denselben Weg wie der Agent und zeigt Fehler an.
private struct SettingValue {
    let setting: Setting
    var deck: Int64 = 1
    @MainActor func binding(_ library: Library) -> Binding<String> {
        Binding(get: { _ = library.revision; return library.value(of: setting, deck: deck) },
                set: { value in do { try library.set(setting, to: value, deck: deck) } catch { library.errorMessage = error.localizedDescription } })
    }
}

private struct NumberRow: View {
    @Environment(Library.self) private var library
    let setting: Setting
    var deck: Int64 = 1
    var unit = ""
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        Row(title: setting.name) {
            TextField(setting.name, text: $text).labelsHidden().textFieldStyle(.plain).font(.system(size: 13)).multilineTextAlignment(.trailing)
                .frame(width: 96).padding(.horizontal, 9).frame(height: 28).background(.primary.opacity(0.05), in: .rect(cornerRadius: 7))
                .focused($focused).onSubmit(save)
            if !unit.isEmpty { Text(unit).font(.system(size: 13)).foregroundStyle(.secondary).frame(minWidth: 34, alignment: .leading) }
        }
        .onChange(of: "\(deck) \(library.revision)", initial: true) { text = library.value(of: setting, deck: deck) }
        .onChange(of: focused) { if !focused { save() } }
    }
    private func save() {
        let value = text.trimmingCharacters(in: .whitespaces), current = library.value(of: setting, deck: deck)
        guard value != current else { return }
        do { try library.set(setting, to: value, deck: deck) } catch { library.errorMessage = error.localizedDescription; text = current }
    }
}

private struct SwitchRow: View {
    @Environment(Library.self) private var library
    let setting: Setting
    @AppStorage("autoplay") private var autoplay = true   // Damit die Zeile auf Änderungen von außen reagiert.
    var body: some View {
        let value = SettingValue(setting: setting).binding(library)
        Row(title: setting.name) {
            Toggle(setting.name, isOn: .init(get: { _ = autoplay; return value.wrappedValue == "true" }, set: { value.wrappedValue = String($0) }))
                .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Theme.accent)
        }
    }
}

// MARK: Seiten

private struct AppearancePage: View {
    @AppStorage("appearance") private var appearance = "system"
    var body: some View {
        Group {
            Row(title: "Modus") { Switcher(options: [("system", "System"), ("light", "Hell"), ("dark", "Dunkel")], selection: $appearance) }
        }
    }
}

private struct LearningPage: View {
    @Environment(Library.self) private var library
    @State private var deck: Int64 = 0
    var body: some View {
        Group(title: "Allgemein") {
            SwitchRow(setting: .autoplay)
            SwitchRow(setting: .fsrs)
            NumberRow(setting: .dayStart, unit: "Uhr")
            NumberRow(setting: .learnAhead, unit: "Min")
        }
        let decks = library.flatDecks.filter { !$0.filtered }
        let current = decks.contains { $0.id == deck } ? deck : decks.first?.id ?? 1
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Je Stapel").font(.system(size: 13, weight: .medium)).padding(.leading, 2)
                Spacer()
                DeckMenuButton(deck: .init(get: { current }, set: { deck = $0 }))
            }
            Group {
                if let preset = library.preset(for: current) {
                    Row(title: "Profil") {
                        Text(preset.uses > 1 ? "\(preset.config.name), gilt für \(preset.uses) Stapel" : preset.config.name).font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
                NumberRow(setting: .newPerDay, deck: current)
                NumberRow(setting: .reviewsPerDay, deck: current)
                if library.value(of: .fsrs) == "true" { RetentionRow(deck: current) }
                NumberRow(setting: .learnSteps, deck: current)
                NumberRow(setting: .relearnSteps, deck: current)
            }
            Button("Alle Stapeloptionen") { library.sheet = .deckOptions(current) }.buttonStyle(QuietButtonStyle()).padding(.top, 4)
        }
    }
}

private struct RetentionRow: View {
    @Environment(Library.self) private var library
    let deck: Int64
    @State private var value = 0.9
    var body: some View {
        Row(title: Setting.retention.name) {
            Slider(value: $value, in: 0.7...0.97, step: 0.01) { editing in
                if !editing { SettingValue(setting: .retention, deck: deck).binding(library).wrappedValue = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value) }
            }
            .frame(width: 180).tint(Theme.accent)
            Text(value, format: .percent.precision(.fractionLength(0))).font(.system(size: 13)).monospacedDigit().frame(width: 40, alignment: .trailing)
        }
        .onChange(of: "\(deck) \(library.revision)", initial: true) { value = Double(library.value(of: .retention, deck: deck)) ?? 0.9 }
    }
}

private struct AccountPage: View {
    @AppStorage("demoAccount") private var account = ""
    @AppStorage("demoSynced") private var synced = 0.0
    @State private var email = ""
    @State private var syncing = false
    var body: some View {
        HStack(spacing: 8) { Icon(.warning).foregroundStyle(Theme.warning); Text("Demo. Es werden keine Daten übertragen.").font(.system(size: 13)) }
        Group {
            if account.isEmpty {
                Row(title: "E-Mail") {
                    TextField("name@beispiel.de", text: $email).textFieldStyle(.plain).font(.system(size: 13)).multilineTextAlignment(.trailing).frame(maxWidth: 260)
                    Button("Anmelden") { account = email }.buttonStyle(PrimaryButtonStyle()).disabled(!email.contains("@"))
                }
            } else {
                Row(title: "Angemeldet als") { Text(account).font(.system(size: 13)).foregroundStyle(.secondary); Button("Abmelden") { account = ""; synced = 0 }.buttonStyle(QuietButtonStyle()) }
                Row(title: "Zuletzt synchronisiert") {
                    Text(synced == 0 ? "Nie" : Date(timeIntervalSince1970: synced).formatted(date: .abbreviated, time: .shortened)).font(.system(size: 13)).foregroundStyle(.secondary)
                    if syncing { ProgressView().controlSize(.small) }
                    Button("Synchronisieren") { syncing = true; Task { try? await Task.sleep(for: .seconds(1.2)); synced = Date.now.timeIntervalSince1970; syncing = false } }
                        .buttonStyle(QuietButtonStyle()).disabled(syncing)
                }
            }
        }
    }
}

private struct DataPage: View {
    @Environment(Library.self) private var library
    @State private var status = ""
    var body: some View {
        Group(title: "Sicherung") {
            Row(title: "Sammlung sichern") { Button("Jetzt sichern") { do { try library.backup(); library.toast = "Gesichert" } catch { library.errorMessage = error.localizedDescription } }.buttonStyle(QuietButtonStyle()) }
            Row(title: "Sicherungen") { Button("Im Finder zeigen") { NSWorkspace.shared.open(library.backupFolder) }.buttonStyle(QuietButtonStyle()) }
        }
        Group(title: "Austausch") {
            Row(title: "Stapel oder Sammlung laden") { Button("Importieren") { library.pickImport() }.buttonStyle(QuietButtonStyle()) }
            Row(title: "Stapel oder Sammlung weitergeben") { Button("Exportieren") { library.sheet = .export(deck: nil) }.buttonStyle(QuietButtonStyle()) }
        }
        Group(title: "Wartung") {
            Row(title: "Notiztypen") { Button("Bearbeiten") { library.sheet = .noteTypes }.buttonStyle(QuietButtonStyle()) }
            Row(title: "Datenbank") {
                if !status.isEmpty { Text(status).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(3) }
                Button("Prüfen") {
                    let problems = library.perform { try $0.checkDatabase().problems }
                    if let problems { status = problems.isEmpty ? "Alles in Ordnung" : problems.joined(separator: " ") }
                }.buttonStyle(QuietButtonStyle())
            }
        }
    }
}

// MARK: Agent

/// Anbieter links, Einzelheiten rechts.
private struct AgentPage: View {
    @Environment(Library.self) private var library
    @State private var selected = Provider.claude
    private var store: AgentStore { library.agent }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Anbieter").font(.system(size: 13, weight: .medium)).padding(.leading, 2)
                Spacer()
                if store.checking { ProgressView().controlSize(.small) }
                else if let date = store.status.values.map(\.checked).max() { Text("Geprüft um \(date.formatted(date: .omitted, time: .shortened))").font(.system(size: 12)).foregroundStyle(.secondary) }
                IconButton(.retry, "Erneut prüfen", size: 15) { Task { await store.check() } }.disabled(store.checking)
            }
            Panel(radius: 14) {
                HStack(alignment: .top, spacing: 0) {
                    VStack(spacing: 1) { ForEach(Provider.all) { row($0) } }.padding(6).frame(width: 270)
                    Hairline(vertical: true)
                    ProviderDetail(provider: selected).id(selected.id)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task { selected = store.provider; await store.check() }
    }

    private func row(_ provider: Provider) -> some View {
        let status = store.status[provider.id] ?? ProviderStatus()
        return HStack(spacing: 11) {
            Icon(provider.glyph, size: 19).foregroundStyle(status.path == nil ? .tertiary : .primary)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(provider.name).font(.system(size: 13, weight: .medium))
                    Text(status.version).font(.system(size: 12)).foregroundStyle(.tertiary)
                }
                Text(status.text(for: provider)).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if provider.supported, status.path != nil {
                Toggle(provider.name, isOn: .init(get: { _ = store.settingsRevision; return provider.enabled }, set: { provider.enabled = $0; store.touch() }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.mini).tint(Theme.accent)
            }
        }
        .padding(.horizontal, 10).frame(height: 54)
        .background(Theme.wash(selected: provider.id == selected.id), in: .rect(cornerRadius: 8))
        .contentShape(.rect).onTapGesture { selected = provider }
        .accessibilityElement(children: .combine).accessibilityAddTraits(provider.id == selected.id ? [.isButton, .isSelected] : .isButton)
    }
}

private struct ProviderDetail: View {
    @Environment(Library.self) private var library
    let provider: Provider
    @State private var path = ""
    private var store: AgentStore { library.agent }

    var body: some View {
        let status = store.status[provider.id] ?? ProviderStatus()
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) { Icon(provider.glyph, size: 20); Text(provider.name).font(.system(size: 16, weight: .semibold)); Spacer() }.padding(.horizontal, 16).frame(height: 54)
            Hairline()
            Row(title: "Status") { Text(status.text(for: provider)).font(.system(size: 13)).foregroundStyle(.secondary) }
            if status.path != nil, status.login == .no {
                Hairline()
                Row(title: "Anmelden im Terminal") {
                    Text(provider.login).font(.system(size: 12.5, design: .monospaced)).textSelection(.enabled)
                    IconButton(.copy, "Befehl kopieren", size: 15) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(provider.login, forType: .string) }
                }
            }
            if provider.supported, status.path != nil {
                Hairline()
                Row(title: "Modell") {
                    MenuButton { for model in provider.models { MenuEntry.item(model.name, checked: model == store.model(for: provider)) { store.set(model, for: provider) } } } label: {
                        HStack(spacing: 4) { Text(store.model(for: provider).name).font(.system(size: 13)); Icon(.down, size: 15).foregroundStyle(.secondary) }.padding(.horizontal, 9).frame(height: 30)
                    }
                }
                Hairline()
                Row(title: "Im Agenten verwenden") {
                    let active = store.provider.id == provider.id
                    Button(active ? "Aktiv" : "Verwenden") { store.provider = provider }.buttonStyle(QuietButtonStyle()).disabled(active || !status.ready || !provider.enabled)
                }
            }
            Hairline()
            Row(title: "Pfad") {
                TextField(status.path.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "Automatisch", text: $path).textFieldStyle(.plain).font(.system(size: 12.5)).multilineTextAlignment(.trailing).onSubmit(save)
                IconButton(.more, "Programm wählen", size: 15) {
                    let panel = NSOpenPanel(); panel.showsHiddenFiles = true; panel.canChooseDirectories = false
                    if panel.runModal() == .OK, let url = panel.url { path = url.path(percentEncoded: false); save() }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { path = provider.customPath }
    }
    private func save() { provider.customPath = path.trimmingCharacters(in: .whitespaces); store.touch(); Task { await store.check() } }
}
