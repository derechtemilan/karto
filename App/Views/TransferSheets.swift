import AnkiCore
import AppKit
import SwiftUI

struct ImportSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var dismiss
    let url: URL
    @State private var preview: ApkgInspection?
    @State private var csv: Anki_ImportExport_CsvMetadata?
    @State private var csvType: Int64 = 0
    @State private var csvDeck: Int64 = 1
    @State private var scheduling = true
    @State private var presets = false
    @State private var working = false
    @State private var failure: String?
    @State private var result: (new: Int, updated: Int, same: Int)?

    private var kind: String { url.pathExtension.lowercased() }

    var body: some View {
        SheetFrame(title: result == nil ? L("Importieren") : L("Import fertig"), width: 480) {
            VStack(alignment: .leading, spacing: 16) {
                if let result { summary(result) }
                else if let failure { notice(failure) }
                else if kind == "apkg" { package }
                else if kind == "colpkg" {
                    Text(url.lastPathComponent).font(.headline)
                    notice(L("Ersetzt deine ganze Sammlung. Vorher wird gesichert."))
                } else { table }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22)
        } footer: {
            if result != nil || failure != nil {
                Button("Fertig") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(PrimaryButtonStyle())
            } else {
                if working { ProgressView().controlSize(.small) }
                Button("Abbrechen") { dismiss() }.buttonStyle(QuietButtonStyle())
                Button(kind == "colpkg" ? "Ersetzen" : "Importieren") { Task { await run() } }
                    .keyboardShortcut(.defaultAction).buttonStyle(PrimaryButtonStyle())
                    .disabled(working || (kind == "apkg" && preview == nil) || (!["apkg", "colpkg"].contains(kind) && csv == nil))
            }
        }
        .interactiveDismissDisabled(working)
        .task { await inspect() }
    }

    @ViewBuilder private var package: some View {
        if let preview {
            HStack(spacing: 28) { figure(preview.cardCount, L("Karten")); figure(preview.noteCount, L("Notizen")); figure(preview.mediaCount, L("Medien")) }
            Panel {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(preview.decks.filter { $0.totalIncludingChildren > 0 }) { deck in
                            HStack { Text(deck.name.replacingOccurrences(of: "::", with: " / ")).lineLimit(1); Spacer()
                                Text(deck.totalIncludingChildren, format: .number).monospacedDigit().foregroundStyle(.secondary) }
                                .padding(.horizontal, 14).frame(height: 32)
                        }
                    }.padding(.vertical, 4)
                }.frame(maxHeight: 180).fixedSize(horizontal: false, vertical: true)
            }
            if preview.hasScheduling { SwitchLine(title: L("Lernstand und Statistik übernehmen"), isOn: $scheduling) }
            SwitchLine(title: L("Stapeloptionen übernehmen"), isOn: $presets)
        } else { ProgressView().frame(maxWidth: .infinity, minHeight: 80) }
    }

    @ViewBuilder private var table: some View {
        if let csv {
            Panel {
                ScrollView(.horizontal) {
                    Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
                        ForEach(Array(csv.preview.prefix(5).enumerated()), id: \.offset) { _, row in
                            GridRow { ForEach(Array(row.vals.enumerated()), id: \.offset) { _, cell in Text(cell).lineLimit(1).frame(maxWidth: 180, alignment: .leading) } }
                        }
                    }.padding(14)
                }
            }
            VStack(spacing: 0) {
                FormRow(title: L("Stapel")) { DeckPicker(deck: $csvDeck) }
                FormRow(title: L("Notiztyp")) { ChoiceButton(title: library.noteTypes.first { $0.id == csvType }?.name ?? "", filled: true) { for item in library.noteTypes { MenuEntry.item(item.name, checked: item.id == csvType) { csvType = item.id; Task { await inspect() } } } } }
            }.padding(.horizontal, -16)
        } else { ProgressView().frame(maxWidth: .infinity, minHeight: 80) }
    }

    private func summary(_ r: (new: Int, updated: Int, same: Int)) -> some View {
        HStack(spacing: 28) { figure(r.new, L("Neu")); figure(r.updated, L("Aktualisiert")); figure(r.same, L("Unverändert")) }
    }
    private func notice(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) { Icon(.warning).foregroundStyle(Theme.warning); Text(text) }
    }
    private func figure(_ n: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(n, format: .number).font(.title.weight(.semibold).monospacedDigit()); Text(label).foregroundStyle(.secondary)
        }
    }

    private func inspect() async {
        let path = url.path
        do {
            if kind == "apkg" {
                preview = try await Task.detached { try AnkiCoreBackendClient.inspectApkg(atPath: path) }.value
            } else if kind != "colpkg" {
                var request = Anki_ImportExport_CsvMetadataRequest(); request.path = path
                if csvType != 0 { request.notetypeID = csvType }
                let data = try await library.client.runAsync { [request] in try $0.getCsvMetadata(request) }
                csv = data
                if csvType == 0 { csvType = data.globalNotetype.id; csvDeck = data.deckID == 0 ? 1 : data.deckID }
            }
        } catch { failure = error.localizedDescription }
    }

    private func run() async {
        working = true; defer { working = false }
        if kind == "colpkg" { await library.importCollection(url); dismiss(); return }
        let client = library.client
        do {
            let response: Anki_ImportExport_ImportResponse
            if kind == "apkg" {
                var request = Anki_ImportExport_ImportAnkiPackageRequest()
                request.packagePath = url.path
                request.options.withScheduling = scheduling; request.options.withDeckConfigs = presets
                response = try await client.runAsync { [request] in try $0.importAnkiPackage(request) }
            } else {
                var request = Anki_ImportExport_ImportCsvRequest()
                request.path = url.path; request.metadata = csv ?? .init(); request.metadata.deckID = csvDeck
                response = try await client.runAsync { [request] in try $0.importCsv(request) }
            }
            library.reload()
            result = (response.log.new.count, response.log.updated.count, response.log.duplicate.count)
        } catch { failure = error.localizedDescription }
    }
}

struct ExportSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var dismiss
    let initialDeck: Int64?
    enum Format: String, CaseIterable { case apkg = "Anki-Stapel", colpkg = "Ganze Sammlung", text = "Text" }
    @State private var format: Format = .apkg
    @State private var deck: Int64 = 0
    @State private var scheduling = false
    @State private var media = true

    var body: some View {
        SheetFrame(title: L("Exportieren"), width: 440) {
            VStack(alignment: .leading, spacing: 14) {
                OptionList(options: Format.allCases.map { ($0, L(.init($0.rawValue))) }, selection: $format).padding(.horizontal, -8)
                if format != .colpkg {
                    HStack { Text("Stapel").font(.system(size: 13.5)); Spacer(); DeckMenuButton(deck: $deck, all: L("Alle"), filled: true) }
                }
                if format == .apkg { SwitchLine(title: L("Lernstand und Statistik"), isOn: $scheduling) }
                if format != .text { SwitchLine(title: L("Medien"), isOn: $media) }
            }.padding(.horizontal, 22)
        } footer: {
            Button("Abbrechen") { dismiss() }.buttonStyle(QuietButtonStyle())
            Button("Sichern unter") { save() }.keyboardShortcut(.defaultAction).buttonStyle(PrimaryButtonStyle())
        }
        .onAppear { deck = initialDeck ?? 0 }
    }

    private func save() {
        let panel = NSSavePanel()
        let ext = [Format.apkg: "apkg", .colpkg: "colpkg", .text: "txt"][format]!
        panel.nameFieldStringValue = (format == .colpkg || deck == 0 ? "Karto" : library.deck(deck)?.name ?? "Karto") + "." + ext
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var limit = Anki_ImportExport_ExportLimit()
        if deck == 0 { limit.wholeCollection = .init() } else { limit.deckID = deck }
        let format = format, scheduling = scheduling, media = media, library = library
        dismiss()
        Task {
            let done: Bool? = await library.performSlow(L("Export läuft"), reloading: false) { [limit] client in
                switch format {
                case .apkg:
                    var r = Anki_ImportExport_ExportAnkiPackageRequest()
                    r.outPath = url.path; r.limit = limit
                    r.options.withScheduling = scheduling; r.options.withDeckConfigs = scheduling; r.options.withMedia = media
                    _ = try client.exportAnkiPackage(r)
                case .text:
                    var r = Anki_ImportExport_ExportNoteCsvRequest()
                    r.outPath = url.path; r.limit = limit; r.withHtml = true; r.withTags = true; r.withDeck = true; r.withNotetype = true
                    _ = try client.exportNoteCsv(r)
                case .colpkg:
                    // Der Kern schließt die Sammlung beim Export, sie wird danach neu geöffnet.
                    var r = Anki_ImportExport_ExportCollectionPackageRequest()
                    r.outPath = url.path; r.includeMedia = media
                    try client.exportCollectionPackage(r)
                }
                return true
            }
            if format == .colpkg { library.reopen() }
            if done == true { library.toast = L("Exportiert") }
        }
    }
}

struct SwitchLine: View {
    let title: String
    @Binding var isOn: Bool
    var body: some View {
        HStack { Text(title).font(.system(size: 13.5)); Spacer(); Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Theme.accent) }.frame(minHeight: 30)
    }
}
