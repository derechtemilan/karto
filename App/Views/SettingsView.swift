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
            if !library.keysBusy {
                Button("") { library.back() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
            }
        }
    }
}

// MARK: Bausteine

private struct Block<Content: View>: View {
    var title = ""
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !title.isEmpty { Text(title).font(.system(size: 14, weight: .medium)).padding(.leading, 2) }
            RowPanel { content }
        }
    }
}

/// Liest und schreibt eine Einstellung sofort, auf demselben Weg wie der Agent.
private struct LiveRow: View {
    @Environment(Library.self) private var library
    let setting: Setting
    var body: some View {
        SettingRow(setting: setting, value: Binding(
            get: { _ = library.revision; return library.value(of: setting) },
            set: { value in guard value != library.value(of: setting) else { return }; do { try library.set(setting, to: value) } catch { library.errorMessage = error.localizedDescription } }))
    }
}

// MARK: Seiten

private struct AppearancePage: View {
    @AppStorage("appearance") private var appearance = "system"
    var body: some View {
        Block {
            FormRow(title: "Modus") { Switcher(options: [("system", "System"), ("light", "Hell"), ("dark", "Dunkel")], selection: $appearance) }
        }
    }
}

private struct LearningPage: View {
    @Environment(Library.self) private var library
    var body: some View {
        Block(title: "Allgemein") { LiveRow(setting: .fsrs); LiveRow(setting: .dayStart); LiveRow(setting: .learnAhead) }
        VStack(alignment: .leading, spacing: 10) {
            Text("Stapeloptionen").font(.system(size: 14, weight: .medium)).padding(.leading, 2)
            Panel(radius: 14) {
                VStack(spacing: 0) {
                    ForEach(library.decks.filter { !$0.filtered }) { deck in
                        Button { library.go(.options(deck.id)) } label: {
                            HStack(spacing: 10) {
                                Text(deck.name).font(.system(size: 13.5)).lineLimit(1)
                                Spacer(); Text(library.preset(for: deck.id)?.config.name ?? "").font(.system(size: 13)).foregroundStyle(.secondary); Icon(.right, size: 16).foregroundStyle(.tertiary)
                            }.padding(.horizontal, 12).frame(height: 42)
                        }.buttonStyle(WashButtonStyle(radius: 9))
                    }
                }.padding(5)
            }
        }
    }
}

private struct AccountPage: View {
    @AppStorage("demoAccount") private var account = ""
    @AppStorage("demoSynced") private var synced = 0.0
    @State private var email = ""
    @State private var syncing = false
    var body: some View {
        HStack(spacing: 8) { Icon(.warning).foregroundStyle(Theme.warning); Text("Demo. Es werden keine Daten übertragen.").font(.system(size: 13)) }
        Block {
            if account.isEmpty {
                FormRow(title: "E-Mail") {
                    TextField("name@beispiel.de", text: $email).textFieldStyle(.plain).font(.system(size: 13)).multilineTextAlignment(.trailing).frame(maxWidth: 260)
                    Button("Anmelden") { account = email }.buttonStyle(PrimaryButtonStyle()).disabled(!email.contains("@"))
                }
            } else {
                FormRow(title: "Angemeldet als") { Text(account).font(.system(size: 13)).foregroundStyle(.secondary); Button("Abmelden") { account = ""; synced = 0 }.buttonStyle(QuietButtonStyle()) }
                FormRow(title: "Zuletzt synchronisiert") {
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
        Block(title: "Sicherung") {
            FormRow(title: "Sammlung sichern") { Button("Jetzt sichern") { do { try library.backup(); library.toast = "Gesichert" } catch { library.errorMessage = error.localizedDescription } }.buttonStyle(QuietButtonStyle()) }
            FormRow(title: "Sicherungen") { Button("Im Finder zeigen") { NSWorkspace.shared.open(library.backupFolder) }.buttonStyle(QuietButtonStyle()) }
        }
        Block(title: "Austausch") {
            FormRow(title: "Stapel oder Sammlung laden") { Button("Importieren") { library.pickImport() }.buttonStyle(QuietButtonStyle()) }
            FormRow(title: "Stapel oder Sammlung weitergeben") { Button("Exportieren") { library.sheet = .export(deck: nil) }.buttonStyle(QuietButtonStyle()) }
        }
        Block(title: "Wartung") {
            FormRow(title: "Notiztypen") { Button("Bearbeiten") { library.sheet = .noteTypes }.buttonStyle(QuietButtonStyle()) }
            FormRow(title: "Datenbank") {
                if !status.isEmpty { Text(status).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(3) }
                Button("Prüfen") {
                    let problems = library.perform { try $0.checkDatabase().problems }
                    if let problems { status = problems.isEmpty ? "Alles in Ordnung" : problems.joined(separator: " ") }
                }.buttonStyle(QuietButtonStyle())
            }
        }
    }
}

