import AppKit
import SwiftUI

/// Das ganze Anki in einem Schritt übernehmen.
struct AnkiView: View {
    @Environment(Library.self) private var library
    @State private var profiles = AnkiProfile.all
    @State private var profile: AnkiProfile?
    @State private var contents: AnkiContents?
    @State private var options = AnkiOptions()
    @State private var blockers: [pid_t] = []
    @State private var failure: String?
    @State private var done: AnkiContents?

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: L("Anki übernehmen")) { IconButton(.back, L("Zurück"), keys: "Esc") { library.back() } } actions: { EmptyView() }
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if let done { finished(done) } else if profile == nil { none } else { form }
                }
                .frame(maxWidth: 600).padding(.horizontal, Theme.gutter).padding(.vertical, 36).frame(maxWidth: .infinity)
            }
        }
        .disabled(library.busy != nil)
        .task(id: profile) { await read() }
        .onAppear { profile = profile ?? profiles.first }
        .background { if !library.keysBusy, library.marked.isEmpty, library.busy == nil { Button("") { library.back() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) } }
    }

    private var none: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Auf diesem Mac ist keine Anki-Sammlung").font(.system(size: 20, weight: .semibold))
            Text("Exportiere in Anki deine Sammlung und öffne die Datei hier.").font(.system(size: 14)).foregroundStyle(.secondary)
            Button("Datei wählen") { library.pickImport() }.buttonStyle(PrimaryButtonStyle())
        }
    }

    @ViewBuilder private var form: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(profile?.name ?? "").font(.system(size: 24, weight: .semibold))
                if profiles.count > 1 { ChoiceButton(title: L("Wechseln")) { for item in profiles { MenuEntry.item(item.name, checked: item == profile) { profile = item } } } }
            }
            if let contents { Text("\(contents.decks.formatted()) Stapel, \(contents.cards.asCards), \(contents.reviews.formatted()) Antworten").font(.system(size: 14)).foregroundStyle(.secondary) }
            else if let failure { Text(failure).font(.system(size: 14)).foregroundStyle(Theme.warning) }
            else { ProgressView().controlSize(.small) }
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("Mitnehmen").font(.system(size: 14, weight: .medium)).padding(.leading, 2)
            RowPanel {
                FormRow(title: L("Karten, Stapel und Medien")) { Text("Immer").font(.system(size: 13.5)).foregroundStyle(.secondary) }
                toggle(L("Lernstand"), L("Wann jede Karte wieder dran ist"), $options.progress)
                toggle(L("Statistik"), L("Alle bisherigen Antworten, damit Analyse und Serie stimmen"), $options.statistics)
                toggle(L("Einstellungen"), L("Stapeloptionen, FSRS und Tagesbeginn"), $options.settings)
            }
            Text("Add-ons, Ankis Aussehen und dein AnkiWeb-Konto bleiben in Anki.").font(.system(size: 12.5)).foregroundStyle(.secondary).padding(.leading, 2)
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("Deine Karten in Karto").font(.system(size: 14, weight: .medium)).padding(.leading, 2)
            Panel(radius: 14) { OptionList(options: [(AnkiOptions.Mode.merge, L("Behalten und ergänzen")), (.replace, L("Durch Anki ersetzen"))], selection: $options.mode).padding(5) }
        }
        HStack(spacing: 10) {
            if !blockers.isEmpty {
                Icon(.warning).foregroundStyle(Theme.warning); Text("Anki ist noch offen").font(.system(size: 13.5))
                Button("Anki beenden") { quit() }.buttonStyle(QuietButtonStyle())
            }
            Spacer()
            Button("Andere Datei") { library.pickImport() }.buttonStyle(QuietButtonStyle())
            Button(String(localized: "anki.uebernehmen", defaultValue: "Übernehmen")) { ask() }.buttonStyle(PrimaryButtonStyle()).disabled(contents == nil || !blockers.isEmpty || library.busy != nil)
        }
    }
    private func toggle(_ title: String, _ help: String, _ value: Binding<Bool>) -> some View {
        FormRow(title: title, help: help) { Toggle(title, isOn: value).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Theme.accent) }
    }

    private func finished(_ contents: AnkiContents) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Icon(.done, size: 34).foregroundStyle(Theme.due)
            VStack(alignment: .leading, spacing: 6) {
                Text("Anki ist da").font(.system(size: 24, weight: .semibold))
                Text("\(contents.cards.asCards) in \(contents.decks.formatted()) Stapeln. Dein Anki ist unverändert.").font(.system(size: 14)).foregroundStyle(.secondary)
            }
            Button("Zu Heute") { library.go(.today) }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
        }
    }

    private func read() async {
        guard let profile else { return }
        contents = nil; failure = nil
        do { contents = try await AnkiTransfer.look(into: profile) } catch { failure = error.localizedDescription }
        while !Task.isCancelled, done == nil {
            blockers = await profile.openBy()
            try? await Task.sleep(for: .seconds(2))
        }
    }
    private func quit() { for pid in blockers { NSRunningApplication(processIdentifier: pid)?.terminate() } }
    private func ask() {
        guard options.mode == .replace, library.flatDecks.contains(where: { $0.total > 0 }) else { return start() }
        library.confirmation = .init(title: L("Karten in Karto ersetzen?"), detail: L("Deine jetzige Sammlung kommt vorher in den Ordner Sicherungen."), button: L("Ersetzen")) { start() }
    }
    private func start() {
        guard let profile, let contents else { return }
        Task { do { try await library.take(profile, options); done = contents } catch { library.errorMessage = error.localizedDescription; library.reload() } }
    }
}
