import AppKit
import SwiftUI

/// Anbieter links, Einzelheiten rechts. Bei wenig Platz untereinander.
struct AgentPage: View {
    @Environment(Library.self) private var library
    @State private var selected = Provider.claude
    private var store: AgentStore { library.agent }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Anbieter").font(.system(size: 14, weight: .medium)).padding(.leading, 2)
                Spacer()
                if store.checking { ProgressView().controlSize(.small) }
                else if let date = store.status.values.map(\.checked).max() { Text("Geprüft um \(date.formatted(date: .omitted, time: .shortened))").font(.system(size: 12.5)).foregroundStyle(.secondary) }
                IconButton(.retry, L("Erneut prüfen"), size: 15) { Task { await store.check() } }.disabled(store.checking)
            }
            ViewThatFits(in: .horizontal) {
                Panel(radius: 16) {
                    HStack(alignment: .top, spacing: 0) { list.frame(width: 262); Hairline(vertical: true); ProviderDetail(provider: selected).id(selected.id).frame(minWidth: 380) }.fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 14) { Panel(radius: 16) { list }; Panel(radius: 16) { ProviderDetail(provider: selected).id(selected.id) } }
            }
        }
        .task { selected = store.provider; await store.check() }
    }

    private var list: some View { VStack(spacing: 1) { ForEach(Provider.all) { row($0) } }.padding(6) }
    private func row(_ provider: Provider) -> some View {
        let status = store.status[provider.id] ?? ProviderStatus()
        return HStack(spacing: 12) {
            ProviderLogo(provider: provider, size: 22).opacity(status.ready ? 1 : 0.45)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) { Text(provider.name).font(.system(size: 13.5, weight: .medium)); Text(status.version).font(.system(size: 12)).foregroundStyle(.tertiary) }
                Text(status.text).font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if status.ready {
                Toggle(provider.name, isOn: .init(get: { _ = store.settingsRevision; return provider.enabled }, set: { provider.enabled = $0; store.touch() })).labelsHidden().toggleStyle(.switch).controlSize(.mini).tint(Theme.accent)
            }
        }
        .padding(.horizontal, 11).frame(height: 58)
        .background(Theme.wash(selected: provider.id == selected.id), in: .rect(cornerRadius: 10))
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
            HStack(spacing: 11) {
                ProviderLogo(provider: provider, size: 24); Text(provider.name).font(.system(size: 17, weight: .semibold)); Spacer()
                if status.ready, provider.enabled { if store.provider.id == provider.id { Text("Wird benutzt").font(.system(size: 13)).foregroundStyle(.secondary) } else { Button("Benutzen") { store.provider = provider }.buttonStyle(QuietButtonStyle()) } }
            }
            .padding(.horizontal, 16).frame(height: 62)
            Hairline()
            if status.path == nil {
                step(L("Installieren"), provider.install) { store.openTerminal(provider.install, for: provider) }
            } else if status.login == .no {
                step(L("Anmelden"), provider.login) { store.openTerminal(command(provider.login, status), for: provider) }
            } else {
                FormRow(title: L("Konto")) {
                    if case .yes(let plan) = status.login { Text(plan.isEmpty ? L("Angemeldet") : plan).font(.system(size: 13.5)).foregroundStyle(.secondary) }
                    IconMenu(.more, L("Konto"), size: 16) {
                        MenuEntry.item(L("Programm aktualisieren"), glyph: .retry) { store.openTerminal(command("\(provider.command) update", status), for: provider) }
                        MenuEntry.item(L("Konto wechseln"), glyph: .user) { store.openTerminal(command(provider.login, status), for: provider) }
                        MenuEntry.item(L("Abmelden"), destructive: true, glyph: .login) {
                            library.confirmation = .init(title: L("Bei \(provider.name) abmelden?"), detail: L("Das gilt auch im Terminal und in anderen Programmen, die \(provider.command) benutzen."), button: L("Abmelden")) { Task { await store.signOut(provider) } }
                        }
                    }
                }
                Hairline().padding(.leading, 16)
                FormRow(title: L("Modell")) {
                    ChoiceButton(title: store.model(for: provider).name) { for model in store.models(of: provider) { MenuEntry.item(model.name, checked: model.id == store.model(for: provider).id) { store.set(model, for: provider) } } }
                }
                let windows = store.usage[provider.id]?.windows ?? []
                if !windows.isEmpty {
                    Hairline().padding(.leading, 16)
                    VStack(alignment: .leading, spacing: 16) {
                        let groups = windows.reduce(into: [String]()) { if !$0.contains($1.group) { $0.append($1.group) } }
                        ForEach(groups, id: \.self) { group in
                            VStack(alignment: .leading, spacing: 10) { if group.lowercased().hasSuffix("models") { Text(group).font(.system(size: 12.5)).foregroundStyle(.secondary) }; UsageList(windows: windows.filter { $0.group == group }) }
                        }
                    }
                    .padding(16)
                }
            }
            Hairline().padding(.leading, 16)
            HStack(spacing: 8) {
                Text("Pfad").font(.system(size: 13.5))
                TextField(status.path.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? L("Automatisch"), text: $path).textFieldStyle(.plain).font(.system(size: 13)).multilineTextAlignment(.trailing).onSubmit(save)
                IconButton(.more, L("Programm wählen"), size: 15) {
                    let panel = NSOpenPanel(); panel.showsHiddenFiles = true; panel.canChooseDirectories = false
                    if panel.runModal() == .OK, let url = panel.url { path = url.path(percentEncoded: false); save() }
                }
            }
            .padding(.leading, 16).padding(.trailing, 10).frame(minHeight: 48)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { path = provider.customPath }
    }
    /// Liegt das Programm nicht im Suchpfad, braucht das Terminal den ganzen Pfad.
    private func command(_ text: String, _ status: ProviderStatus) -> String {
        guard let path = status.path, let space = text.firstIndex(of: " ") else { return text }
        return "'\(path)'" + text[space...]
    }
    /// Zeigt den Befehl offen und führt ihn auf Klick im Terminal aus.
    private func step(_ title: String, _ command: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(command).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(title, action: action).buttonStyle(PrimaryButtonStyle())
                Text("Öffnet das Terminal").font(.system(size: 12.5)).foregroundStyle(.secondary)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func save() { provider.customPath = path.trimmingCharacters(in: .whitespaces); store.touch(); Task { await store.check() } }
}
