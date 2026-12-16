import AppKit
import SwiftUI

/// Einstellungen im Hauptfenster. Die Bereiche stehen links in der Seitenleiste.
struct SettingsView: View {
    @Environment(Library.self) private var library

    var body: some View {
        @Bindable var library = library
        VStack(spacing: 0) {
            PageBar(title: library.settingsPage.name) {
                Text("Einstellungen").font(.system(size: 13.5)).foregroundStyle(.secondary).padding(.leading, 8)
                Text("/").foregroundStyle(.tertiary).padding(.leading, 4)
            } actions: {
                if !library.sidebarOpen {
                    MenuButton { for page in SettingsPage.allCases { MenuEntry.item(page.name, checked: page == library.settingsPage, glyph: page.glyph) { library.settingsPage = page } } } label: {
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
                    case .sync: SyncPage()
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
            FormRow(title: L("Modus")) { Switcher(options: [("system", L("System")), ("light", L("Hell")), ("dark", L("Dunkel"))], selection: $appearance) }
        }
    }
}

private struct LearningPage: View {
    @Environment(Library.self) private var library
    var body: some View {
        Block(title: L("Allgemein")) { LiveRow(setting: .fsrs); LiveRow(setting: .dayStart); LiveRow(setting: .learnAhead) }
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
    @Environment(Library.self) private var library
    private let account = Account.shared
    var body: some View {
        Block {
            if let session = account.session {
                FormRow(title: L("Angemeldet als")) {
                    Text(session.user.email ?? "").font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1).textSelection(.enabled)
                    Button("Abmelden") { Task { await account.signOut() } }.buttonStyle(QuietButtonStyle()).disabled(account.busy)
                }
                FormRow(title: L("Konto löschen")) {
                    if account.busy { ProgressView().controlSize(.small) }
                    Button(action: askDelete) { HStack(spacing: 6) { Icon(.delete, size: 15).foregroundStyle(Theme.danger); Text("Löschen") } }
                        .buttonStyle(QuietButtonStyle()).disabled(account.busy)
                }
            } else {
                FormRow(title: L("Nicht angemeldet")) { Button("Anmelden") { library.sheet = .login }.buttonStyle(PrimaryButtonStyle()) }
            }
        }
    }

    private func askDelete() {
        library.confirmation = .init(title: L("Konto löschen?"), detail: L("Dein Konto wird endgültig gelöscht. Deine Karten und dein Lernstand bleiben auf diesem Mac."), button: L("Löschen")) {
            Task {
                await account.delete()
                if let problem = account.problem { library.errorMessage = problem; account.problem = nil }
                else if account.session == nil { library.toast = L("Konto gelöscht") }
            }
        }
    }
}

private struct DataPage: View {
    @Environment(Library.self) private var library
    @State private var status = ""
    var body: some View {
        Block(title: L("Sicherung")) {
            FormRow(title: L("Sammlung sichern")) { Button("Jetzt sichern") { do { try library.backup(); library.toast = L("Gesichert") } catch { library.errorMessage = error.localizedDescription } }.buttonStyle(QuietButtonStyle()) }
            FormRow(title: L("Sicherungen")) { Button("Im Finder zeigen") { NSWorkspace.shared.open(library.backupFolder) }.buttonStyle(QuietButtonStyle()) }
        }
        Block(title: L("Austausch")) {
            FormRow(title: L("Stapel oder Sammlung laden")) { Button("Importieren") { library.pickImport() }.buttonStyle(QuietButtonStyle()) }
            FormRow(title: L("Stapel oder Sammlung weitergeben")) { Button("Exportieren") { library.sheet = .export(deck: nil) }.buttonStyle(QuietButtonStyle()) }
        }
        Block(title: L("Wartung")) {
            FormRow(title: L("Notiztypen")) { Button("Bearbeiten") { library.sheet = .noteTypes() }.buttonStyle(QuietButtonStyle()) }
            FormRow(title: L("Datenbank")) {
                if !status.isEmpty { Text(status).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(3) }
                Button("Prüfen") {
                    @MainActor func repair() {
                        let problems = library.change { try $0.repair() }
                        if let problems { status = problems.isEmpty ? L("Alles in Ordnung") : problems.joined(separator: " ") }
                    }
                    if (try? library.core.needsRepair()) == false { repair() } else { library.rebuild(repair) }
                }.buttonStyle(QuietButtonStyle())
            }
        }
    }
}

