import AnkiCore
import SwiftUI

struct ImportSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let file: Flow.File
    @State private var preview: ApkgInspection?
    @State private var progress = true
    @State private var options = true
    @State private var working = false
    @State private var failure: String?
    @State private var result: (new: Int, updated: Int, same: Int)?
    @State private var replaced = false

    private var kind: String { file.url.pathExtension.lowercased() }
    private var done: Bool { result != nil || replaced }

    var body: some View {
        NavigationStack {
            Form {
                if let failure { Section { Text(failure) } }
                else if let result {
                    Section { LabeledContent("Neu", value: result.new.formatted()); LabeledContent("Aktualisiert", value: result.updated.formatted()); LabeledContent("Unverändert", value: result.same.formatted()) }
                } else if replaced {
                    Section { LabeledContent(Word.decks, value: (library.flatDecks + library.flatArchive).count.formatted()); LabeledContent("Karten", value: library.decks.reduce(library.archiveRoot?.total ?? 0) { $0 + $1.total }.formatted()) }
                } else if kind == "colpkg" {
                    Section { Text(file.url.lastPathComponent) } footer: { Text("Ersetzt die ganze Sammlung auf diesem iPhone. Der jetzige Stand wird vorher gesichert.") }
                } else if let preview { package(preview) }
                else { ProgressView().frame(maxWidth: .infinity) }
                if working { HStack(spacing: 12) { ProgressView(); Text("Wird übernommen").foregroundStyle(.secondary) } }
            }
            .navigationTitle(done ? "Import fertig" : "Importieren").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if done || failure != nil { ToolbarItem(placement: .confirmationAction) { Button("Fertig", role: .confirm) { dismiss() } } }
                else {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .cancel) { dismiss() } label: { Label(L("Abbrechen"), glyph: .close) }.disabled(working) }
                    ToolbarItem(placement: .confirmationAction) { Button(kind == "colpkg" ? "Ersetzen" : "Importieren") { Task { await run() } }.disabled(working || kind != "colpkg" && preview == nil) }
                }
            }
        }
        .presentationDetents(kind == "colpkg" ? [.medium] : [.large])
        .interactiveDismissDisabled(working)
        .task { await inspect() }
        .onChange(of: working) { UIApplication.shared.isIdleTimerDisabled = working }
    }

    @ViewBuilder private func package(_ preview: ApkgInspection) -> some View {
        Section { LabeledContent("Karten", value: preview.cardCount.formatted()); LabeledContent("Medien", value: preview.mediaCount.formatted()) }
        Section {
            if preview.hasScheduling { Toggle("Lernstand übernehmen", isOn: $progress).tint(Theme.due) }
            Toggle("Stapeloptionen übernehmen", isOn: $options).tint(Theme.due)
        }
        Section(Word.decks) {
            ForEach(preview.decks.filter { $0.totalIncludingChildren > 0 }) { deck in
                LabeledContent(deck.name.replacingOccurrences(of: "::", with: " / "), value: deck.totalIncludingChildren.formatted())
            }
        }
    }

    private func inspect() async {
        guard kind != "colpkg" else { return }
        guard kind == "apkg" else { failure = L("Karto öffnet hier nur Anki-Dateien mit der Endung apkg oder colpkg."); return }
        let path = file.url.path
        do { preview = try await Task.detached { try AnkiCoreBackendClient.inspectApkg(atPath: path) }.value } catch { failure = error.localizedDescription }
    }

    private func run() async {
        working = true; defer { working = false }
        if kind == "colpkg" {
            await library.importCollection(file.url)
            if let message = library.errorMessage { failure = message; library.errorMessage = nil } else { replaced = true }
            return
        }
        var request = Anki_ImportExport_ImportAnkiPackageRequest()
        request.packagePath = file.url.path
        request.options.withScheduling = progress; request.options.withDeckConfigs = options
        do {
            let log = try await library.client.runAsync { [request] in try $0.importAnkiPackage(request) }.log
            library.reload()
            result = (log.new.count, log.updated.count, log.duplicate.count)
        } catch { failure = error.localizedDescription }
    }
}
