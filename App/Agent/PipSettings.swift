import SwiftUI

struct PipFolderButton: View {
    @Environment(Library.self) private var library
    let deck: Int64
    var body: some View {
        let linked = library.pip.connection(deck)
        let label = linked == nil ? L("Ordner verbinden") : L("Arbeitsordner verwalten")
        Button { Tips.shared.clear(); library.sheet = .folder(deck) } label: {
            Icon(linked == nil ? .newDeck : .folder, size: 18)
                .frame(width: 30, height: 30)
        }
        .buttonStyle(WashButtonStyle()).foregroundStyle(Theme.ink).tip(label).accessibilityLabel(label)
    }
}

struct PipFolderSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var close
    let deck: Int64
    @State private var selected: URL?
    @State private var write = false
    private var connection: (owner: Int64, folder: PipFolder)? { library.pip.connection(deck) }
    private var folder: PipFolder? { connection?.folder }
    private var owner: Int64 { connection?.owner ?? deck }
    private var same: Bool { selected != nil && selected == folder?.url }

    var body: some View {
        SheetFrame(title: L("Arbeitsordner"), width: 424, leadingAction: folder != nil) {
            VStack(alignment: .leading, spacing: 15) {
                if owner != deck, let parent = library.deck(owner), same {
                    Text("Über „\(parent.name)“").lineLimit(1)
                }
                Button(action: choose) {
                    HStack(spacing: 12) {
                        Image(systemName: "folder.fill").font(.system(size: 24)).foregroundStyle(.blue.gradient)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(selected?.lastPathComponent ?? L("Ordner auswählen")).fontWeight(.medium).foregroundStyle(Theme.ink).lineLimit(1)
                            Text(selected?.deletingLastPathComponent().path(percentEncoded: false) ?? library.deck(deck)?.path ?? "")
                                .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        Icon(.right).foregroundStyle(.secondary)
                    }.padding(12)
                }
                .buttonStyle(WashButtonStyle(radius: 12)).background(Theme.surface, in: .rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line).allowsHitTesting(false) }
                Switcher(options: [(false, L("Nur lesen")), (true, L("Lesen und schreiben"))], selection: $write)
                    .foregroundStyle(Theme.ink)
                    .accessibilityLabel("Zugriff").disabled(owner != deck && same)
                Text(write ? L("Pip kann nach deiner Freigabe Dateien einsortieren und Markdown-Dateien ablegen. Bestehende Dateien werden nicht überschrieben.") : L("Der Agent kann Unterlagen und Unterordner lesen. Die Originale bleiben im Finder."))
                Text("Passende Inhalte gehen bei einem Auftrag an den gewählten KI-Anbieter. Automatische Aufträge lassen sich bei Pip aktivieren.")
                if same, let folder {
                    HStack {
                        if library.pip.scanning.contains(owner) { ProgressView().controlSize(.small); Text("Wird gelesen") }
                        else { Text("\(folder.documents.count) Dokumente") }
                        Spacer()
                        Button("Aktualisieren") { library.pip.scan(owner) }.buttonStyle(QuietButtonStyle())
                        Button("Im Finder öffnen") { NSWorkspace.shared.open(folder.url) }.buttonStyle(QuietButtonStyle())
                    }
                    if let problem = library.pip.issues[owner] { Text(problem).foregroundStyle(Theme.warning).lineLimit(2) }
                }
            }
            .font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 22)
        } footer: {
            if owner != deck, same {
                Button("Verwalten") { library.sheet = .folder(owner) }.buttonStyle(QuietButtonStyle())
                Spacer()
            } else if owner == deck, folder != nil {
                Button("Trennen", action: confirmDisconnect)
                    .buttonStyle(PipDestructiveStyle()).padding(.leading, -10)
                Spacer()
            }
            Button("Abbrechen") { close() }.buttonStyle(QuietButtonStyle())
            if owner != deck, same {
                Button("Eigener Ordner", action: choose).buttonStyle(PrimaryButtonStyle())
            } else {
                Button(same ? L("Sichern") : L("Verbinden"), action: connect)
                    .buttonStyle(PrimaryButtonStyle()).disabled(selected == nil).keyboardShortcut(.defaultAction)
            }
        }
        .onAppear { selected = folder?.url; write = folder?.writable ?? false }
    }

    private func confirmDisconnect() {
        guard let folder else { return }
        let detail = L("Pip prüft „\(folder.url.lastPathComponent)“ für diesen Stapel nicht mehr. Deine Dateien und Karten bleiben erhalten.")
        library.confirmation = Confirmation(title: L("Arbeitsordner trennen?"), detail: detail, button: L("Trennen")) {
            guard self.folder?.identity == folder.identity else { return }
            library.pip.connect(nil, deck: deck)
            close()
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = L("Auswählen")
        if panel.runModal() == .OK { selected = panel.url; write = same ? folder?.writable ?? false : false }
    }

    private func connect() {
        guard let selected else { return }
        do {
            let item = try PipFolder(selected, writable: write)
            guard !library.root.path.hasPrefix(item.url.path + "/"), !item.url.path.hasPrefix(library.root.path + "/"),
                  item.url.path != library.root.path, item.url.path != "/" else {
                throw AgentError.failed(L("Wähle einen Ordner außerhalb der Karto-Daten."))
            }
            library.pip.connect(item, deck: deck)
            close()
        } catch { library.errorMessage = error.localizedDescription }
    }
}

extension PipRule {
    var settingsTitle: String { enabled ? L("Pip bearbeiten") : L("Pip einrichten") }
}

struct PipSettings: View {
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var close
    let deck: Int64
    @State private var rule = PipRule()
    @State private var existing = false
    private var pip: PipStore { library.pip }
    private var models: [PipModel] { PipModel.choices(library.agent) }
    private var current: (owner: Int64, value: PipRule) { pip.rule(deck) }

    var body: some View {
        SheetFrame(title: current.value.settingsTitle, width: 436, leadingAction: current.value.enabled) {
            VStack(spacing: 18) {
                VStack(spacing: 4) {
                    PipImage(size: 82)
                    Text(library.deck(deck)?.name ?? "")
                        .font(.system(size: 15, weight: .medium)).lineLimit(1)
                    if current.owner != deck, let parent = library.deck(current.owner) {
                        Text("Über „\(parent.name)“").foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity)
                VStack(spacing: 9) {
                    option(L("Unterstapel einbeziehen"), $rule.children)
                    Hairline()
                    option(L("Neue Dateien in der Ablage"), $rule.uploads)
                    option(L("Neue Dateien im Arbeitsordner"), $rule.folder)
                    option(L("Geänderte Dateien im Arbeitsordner"), $rule.revisions)
                    if library.shelf.files.contains(where: { $0.deck == deck }) || pip.state.folders[deck] != nil {
                        option(L("Vorhandene Dateien jetzt prüfen"), $existing)
                            .disabled(pip.scanning.contains(deck) || !(rule.folder || rule.uploads))
                    }
                    Hairline()
                    HStack {
                        Text("KI-Modell")
                        Spacer()
                        modelButton
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background(.primary.opacity(0.035), in: .rect(cornerRadius: 14))
                if let failure = pip.state.jobs.first(where: { $0.file.deck == deck && $0.error != nil })?.error {
                    Text(failure).foregroundStyle(Theme.warning).lineLimit(2).font(.system(size: 12))
                }
            }
            .font(.system(size: 13)).padding(.horizontal, 22)
        } footer: {
            if current.value.enabled {
                Button("Deaktivieren", action: confirmDeactivation)
                    .buttonStyle(PipDestructiveStyle()).padding(.leading, -10)
                Spacer()
            }
            Button("Abbrechen") { close() }.buttonStyle(QuietButtonStyle())
            Button(current.value.enabled ? L("Sichern") : L("Pip aktivieren")) {
                rule.enabled = true
                pip.finishSetup(rule, deck: deck)
                if existing { pip.analyzeExisting(deck) }
                pip.retry(deck)
                close()
            }
            .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
        }
        .onAppear { rule = current.value }
        .onDisappear { if library.agent.popup == .pipModel { library.agent.popup = nil } }
    }

    private var modelButton: some View {
        let store = library.agent
        let selected = models.first { $0.id == rule.model }
        return Button {
            store.pipSelection = $rule.model
            store.popup = .pipModel
        } label: {
            HStack(spacing: 7) {
                if let selected {
                    ProviderLogo(provider: selected.provider, size: 15)
                    Text(selected.model.name)
                } else if rule.model.isEmpty {
                    Icon(.move, size: 15)
                    Text("Automatisch")
                } else {
                    Text("Nicht verfügbar")
                }
                Icon(.unfolded, size: 10).foregroundStyle(.secondary)
            }
            .lineLimit(1).padding(.horizontal, 10).frame(height: 30)
            .background(.primary.opacity(0.055), in: .rect(cornerRadius: 9))
        }
        .buttonStyle(WashButtonStyle(selected: store.popup == .pipModel, radius: 9))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { store.popupAnchors[.pipModel] = $0 }
    }

    private func confirmDeactivation() {
        let name = library.deck(deck)?.name ?? L("Stapel")
        var saved = current.value
        saved.enabled = false
        let detail = saved.children
            ? L("Pip prüft in „\(name)“ und den Unterstapeln ohne eigene Regel keine neuen Dateien mehr. Deine Vorschläge bleiben erhalten.")
            : L("Pip prüft in „\(name)“ keine neuen Dateien mehr. Deine Vorschläge bleiben erhalten.")
        library.confirmation = Confirmation(title: L("Pip deaktivieren?"), detail: detail, button: L("Deaktivieren")) {
            pip.configure(saved, deck: deck)
            close()
        }
    }

    private func option(_ name: String, _ value: Binding<Bool>) -> some View {
        HStack {
            Text(name)
            Spacer()
            Toggle(name, isOn: value).labelsHidden().toggleStyle(PipSwitchStyle()).accessibilityLabel(name)
        }.frame(maxWidth: .infinity, minHeight: 25, alignment: .leading)
    }
}

/// Die aktive Farbe bleibt auch bei einem inaktiven Fenster sichtbar.
private struct PipSwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule().fill(configuration.isOn ? Theme.due : Color.primary.opacity(0.14))
                .frame(width: 44, height: 20)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule().fill(.white).frame(width: 24, height: 16)
                        .shadow(color: .black.opacity(0.16), radius: 1, y: 1).padding(2)
                }
                .opacity(enabled ? 1 : 0.45)
                .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: configuration.isOn)
                .frame(height: 25).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? L("Ein") : L("Aus"))
    }
}

private struct PipDestructiveStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }
    private struct Face: View {
        let configuration: Configuration
        @State private var hover = false
        var body: some View {
            configuration.label.font(.system(size: 13)).foregroundStyle(Theme.danger)
                .padding(.horizontal, 10).frame(height: 30)
                .background(Theme.danger.opacity(configuration.isPressed ? 0.18 : hover ? 0.1 : 0), in: .rect(cornerRadius: 9))
                .contentShape(.rect).onHover { hover = $0 }
                .animation(.easeOut(duration: 0.12), value: hover)
        }
    }
}
