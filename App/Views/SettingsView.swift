import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(Library.self) private var library
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("autoplay") private var autoplay = true
    @AppStorage("agentModel") private var model = "sonnet"
    @AppStorage("demoAccount") private var account = ""
    @AppStorage("demoSynced") private var synced = 0.0
    @State private var email = ""
    @State private var syncing = false
    @State private var status = ""

    var body: some View {
        TabView {
            form {
                Picker("Darstellung", selection: $appearance) { Text("System").tag("system"); Text("Hell").tag("light"); Text("Dunkel").tag("dark") }
                Toggle("Ton automatisch abspielen", isOn: $autoplay)
            }.tabItem { Label("Allgemein", systemImage: "gearshape") }
            form {
                LabeledContent("Claude Code", value: ClaudeRunner.executable?.path(percentEncoded: false) ?? "Nicht gefunden")
                Picker("Modell", selection: $model) { Text("Sonnet").tag("sonnet"); Text("Opus").tag("opus"); Text("Haiku").tag("haiku") }
            }.tabItem { Label("Agent", systemImage: "sparkles") }
            form {
                Section {
                    if account.isEmpty {
                        TextField("E-Mail", text: $email)
                        Button("Anmelden") { account = email }.disabled(!email.contains("@"))
                    } else {
                        LabeledContent("Angemeldet als", value: account)
                        LabeledContent("Zuletzt synchronisiert", value: synced == 0 ? "Nie" : Date(timeIntervalSince1970: synced).formatted(date: .abbreviated, time: .shortened))
                        HStack {
                            Button("Synchronisieren") { syncing = true; Task { try? await Task.sleep(for: .seconds(1.2)); synced = Date.now.timeIntervalSince1970; syncing = false } }.disabled(syncing)
                            if syncing { ProgressView().controlSize(.small) }
                            Spacer()
                            Button("Abmelden") { account = ""; synced = 0 }
                        }
                    }
                } footer: { Text("Demo. Es werden keine Daten übertragen.").foregroundStyle(Theme.learn) }
            }.tabItem { Label("Konto", systemImage: "person.crop.circle") }
            form {
                Button("Jetzt sichern") { do { try library.backup(); status = "Gesichert" } catch { status = error.localizedDescription } }
                Button("Sicherungen zeigen") { NSWorkspace.shared.open(library.backupFolder) }
                Button("Datenbank prüfen") {
                    let problems = library.perform { try $0.checkDatabase().problems }
                    if let problems { status = problems.isEmpty ? "Alles in Ordnung" : problems.joined(separator: "\n") }
                }
                if !status.isEmpty { Text(status).foregroundStyle(.secondary) }
            }.tabItem { Label("Daten", systemImage: "internaldrive") }
        }
        .frame(width: 480, height: 300)
    }
    private func form(@ViewBuilder _ content: () -> some View) -> some View { Form(content: content).formStyle(.grouped) }
}
