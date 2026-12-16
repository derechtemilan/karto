import AppKit
import SwiftUI

struct ImportSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var dismiss
    let url: URL
    @State private var preview: PackageSummary?
    @State private var csv: TextPlan?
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
            HStack(spacing: 28) { figure(preview.cards, L("Karten")); figure(preview.notes, L("Notizen")); figure(preview.media, L("Medien")) }
            Panel {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(preview.decks.filter { $0.total > 0 }) { deck in
                            HStack { Text(deck.name.replacingOccurrences(of: "::", with: " / ")).lineLimit(1); Spacer()
                                Text(deck.total, format: .number).monospacedDigit().foregroundStyle(.secondary) }
                                .padding(.horizontal, 14).frame(height: 32)
                        }
                    }.padding(.vertical, 4)
                }.frame(maxHeight: 180).fixedSize(horizontal: false, vertical: true)
            }
            if preview.hasProgress { SwitchLine(title: L("Lernstand und Statistik übernehmen"), isOn: $scheduling) }
            SwitchLine(title: L("Stapeloptionen übernehmen"), isOn: $presets)
        } else { ProgressView().frame(maxWidth: .infinity, minHeight: 80) }
    }

    @ViewBuilder private var table: some View {
        if let csv {
            Panel {
                ScrollView(.horizontal) {
                    Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
                        ForEach(Array(csv.preview.enumerated()), id: \.offset) { _, row in
                            GridRow { ForEach(Array(row.enumerated()), id: \.offset) { _, cell in Text(cell).lineLimit(1).frame(maxWidth: 180, alignment: .leading) } }
                        }
                    }.padding(14)
                }
            }
            VStack(spacing: 0) {
                FormRow(title: L("Stapel")) { DeckPicker(deck: $csvDeck) }
                FormRow(title: L("Notiztyp")) {
                    ChoiceButton(title: library.noteTypes.first { $0.id == csvType }?.name ?? "", filled: true) {
                        let grouped = library.groupedNoteTypes
                        for item in grouped.standard { MenuEntry.item(item.name, checked: item.id == csvType) { csvType = item.id; Task { await inspect() } } }
                        if !grouped.standard.isEmpty && !grouped.custom.isEmpty { MenuEntry.divider }
                        for item in grouped.custom { MenuEntry.item(item.name, checked: item.id == csvType) { csvType = item.id; Task { await inspect() } } }
                    }
                }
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
        let url = url, type = csvType == 0 ? nil : csvType
        do {
            if kind == "apkg" {
                preview = try await library.core.background { try $0.inspect(package: url) }
            } else if kind != "colpkg" {
                let plan = try await library.core.background { try $0.inspect(text: url, type: type) }
                csv = plan
                if csvType == 0 { csvType = plan.type; csvDeck = plan.deck }
            }
        } catch { failure = error.localizedDescription }
    }

    private func run() async {
        working = true; defer { working = false }
        if kind == "colpkg" { await library.importCollection(url); dismiss(); return }
        let url = url, progress = scheduling, options = presets, plan = csv, deck = csvDeck, job = CoreJob()
        do {
            let counts = try await library.core.background { core in
                if let plan { try core.importText(url, plan, deck: deck, job: job) } else { try core.importPackage(url, progress: progress, options: options) }
            }
            library.reload()
            result = (counts.new, counts.updated, counts.same)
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
        let chosen = deck == 0 ? nil : deck, format = format, scheduling = scheduling, media = media, library = library, job = CoreJob()
        dismiss()
        Task {
            let done: Bool? = await library.changeSlow(L("Export läuft"), reloading: false, job: job) { core in
                switch format {
                case .apkg: try core.exportPackage(to: url, deck: chosen, progress: scheduling, options: scheduling, media: media, job: job)
                case .text: try core.exportText(to: url, deck: chosen, job: job)
                case .colpkg: try core.exportAll(to: url, media: media, job: job)
                }
                return true
            }
            // Manche Kerne schließen die Sammlung dabei.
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
