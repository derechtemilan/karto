import SwiftUI

struct PipMenu: View {
    @Environment(Library.self) private var library
    @Environment(\.openWindow) private var openWindow
    @State private var dropping = false
    private var pip: PipStore { library.pip }
    private var filing: PipFiling { pip.filing }
    private var choices: [Deck] { library.flatDecks.filter { pip.state.folders[$0.id] != nil } }
    private var current: Int64? { choices.first(where: { $0.id == filing.deck })?.id ?? choices.first?.id }

    var body: some View {
        @Bindable var filing = filing
        VStack(spacing: 12) {
            HStack {
                Button("Karto öffnen") { show(nil) }.buttonStyle(.plain)
                Spacer()
                Button("Beenden") { NSApp.terminate(nil) }.buttonStyle(.plain).disabled(filing.busy)
            }.font(.system(size: 12)).foregroundStyle(.secondary)
            PipHeading(working: filing.busy) { show(current) }
            if let id = current, let folder = pip.state.folders[id] {
                Picker("Arbeitsordner", selection: Binding(get: { id }, set: { filing.deck = $0; filing.reset() })) {
                    ForEach(choices) { deck in
                        Text((pip.state.folders[deck.id]?.url.lastPathComponent ?? "") + "  —  " + deck.name).tag(deck.id)
                    }
                }.labelsHidden().disabled(filing.busy || !filing.plans.isEmpty)
                if !folder.writable {
                    Button("Schreibzugriff einrichten") { show(id, folder: true) }.buttonStyle(QuietButtonStyle())
                } else if filing.busy {
                    PipThinking(title: filing.plans.isEmpty ? L("Pip prüft deinen Ordner") : L("Pip legt Dateien ab"))
                } else {
                    if !filing.notice.isEmpty {
                        Text(filing.notice).font(.system(size: 13)).lineLimit(4)
                            .foregroundStyle(filing.success ? Theme.due : Theme.ink)
                    }
                    if filing.plans.isEmpty { input(id) } else { review(id) }
                }
            } else {
                Text("Verbinde einen Arbeitsordner in der Ablage.").foregroundStyle(.secondary)
                Button("Ordner verbinden") { show(library.currentDeckID ?? library.flatDecks.first?.id, folder: true) }
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(16).frame(width: 364)
        .background(dropping ? Color.blue.opacity(0.08) : Color.clear)
        .dropDestination(for: URL.self) { urls, _ in
            guard !filing.busy, filing.plans.isEmpty, let current, pip.state.folders[current]?.writable == true else { return false }
            filing.reset()
            filing.incoming += urls.filter(\.isFileURL)
            return true
        } isTargeted: { dropping = $0 }
    }

    private func input(_ id: Int64) -> some View {
        @Bindable var filing = filing
        return VStack(spacing: 10) {
            Button {
                let panel = NSOpenPanel()
                panel.allowsMultipleSelection = true
                if panel.runModal() == .OK { filing.reset(); filing.incoming += panel.urls }
            } label: {
                Label("Dateien auswählen oder hier ablegen", systemImage: "plus").frame(maxWidth: .infinity).padding(.vertical, 11)
            }.buttonStyle(WashButtonStyle(radius: 12)).background(.primary.opacity(0.05), in: .rect(cornerRadius: 12))
            if !filing.incoming.isEmpty {
                ScrollView {
                    ForEach(Array(filing.incoming.enumerated()), id: \.offset) { i, file in
                        Button { filing.incoming.remove(at: i) } label: {
                            Label(file.lastPathComponent, systemImage: "xmark.circle").lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain)
                    }
                }.frame(height: min(96, CGFloat(filing.incoming.count) * 24))
            }
            TextField("Sortiere meinen Ordner nach Kapiteln", text: $filing.instruction, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(1...4).padding(11).background(Theme.field, in: .rect(cornerRadius: 12))
                .onSubmit { if ready { Task { await filing.preview(id, library: library) } } }
            Text("Pips Modell erhält Dateinamen und relative Pfade. Externe Dateien werden kopiert.").font(.system(size: 12)).foregroundStyle(.secondary)
            Button("Vorschau") { Task { await filing.preview(id, library: library) } }
                .buttonStyle(PrimaryButtonStyle()).disabled(!ready)
        }
    }

    private var ready: Bool { !filing.incoming.isEmpty || !filing.instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func review(_ id: Int64) -> some View {
        VStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(filing.plans) { item in
                        Button {
                            if !filing.excluded.insert(item.id).inserted { filing.excluded.remove(item.id) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.source.copy ? L("Kopie von \(item.source.name)") : item.source.name).foregroundStyle(.secondary)
                                    Text("→ " + item.relative).fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer()
                                Image(systemName: filing.excluded.contains(item.id) ? "circle" : "checkmark.circle.fill").foregroundStyle(Theme.due)
                            }.contentShape(.rect)
                        }.buttonStyle(.plain)
                    }
                }
            }.frame(maxHeight: 250)
            HStack {
                Button("Abbrechen") { filing.reset() }.buttonStyle(QuietButtonStyle())
                Button("Übernehmen") { Task { await filing.apply(id, pip: pip) } }
                    .buttonStyle(PrimaryButtonStyle()).disabled(filing.plans.count == filing.excluded.count)
            }
        }
    }

    private func show(_ id: Int64?, folder: Bool = false) {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
        if let id { library.sheet = folder ? .folder(id) : .pip(library.pip.chatAgent(id)) }
    }
}
