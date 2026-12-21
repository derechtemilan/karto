import SwiftUI

extension Library {
    func pipScope(_ id: Int64?, includes other: Int64) -> Bool {
        guard let id else { return true }
        return pip.conversationDeck(id) == pip.conversationDeck(other)
    }
    func pipProposals(for deck: Int64?) -> [PipBatch] {
        pip.state.proposals.filter { pipScope(deck, includes: $0.deck) }
    }
}

/// Eine Schnellaktion wie die anderen. Auch im aktiven Chat bleibt ein fertiger Vorschlag erreichbar.
struct PipRow: View {
    @Environment(Library.self) private var library
    let deck: Int64?
    let review: () -> Void
    private var pip: PipStore { library.pip }
    var body: some View {
        let count = library.pipProposals(for: deck).reduce(0) { $0 + $1.count }
        let jobs = pip.state.jobs.filter { library.pipScope(deck, includes: $0.file.deck) }
        let job = jobs.first { $0.id == pip.running?.id } ?? jobs.first { $0.error == nil } ?? jobs.first
        if count > 0 {
            let moves = library.pipProposals(for: deck).contains { !($0.moves ?? []).isEmpty || !($0.answers ?? []).isEmpty }
            row(moves ? L("Pip schlägt \(count) Änderungen vor") : L("Pip hat \(count) \(Word.card(count)) vorbereitet"), action: review)
        } else if let job, job.error != nil {
            row(L("Pip braucht deine Hilfe")) { library.sheet = .pip(job.file.deck) }
                .help(job.error ?? "")
        } else if let job {
            row((pip.running?.id == job.id ? pip.phase : .waiting).title, working: true) { library.sheet = .pip(job.file.deck) }
                .help(job.file.name)
        }
    }

    private func row(_ title: String, working: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                PipImage(size: 24, thinking: working).frame(width: 18)
                if working { PipThinking(title: title) }
                else { Text(title).font(.system(size: 14)).lineLimit(1).truncationMode(.tail) }
                Spacer(minLength: 0)
            }.padding(.horizontal, 11).frame(height: 38)
        }.buttonStyle(WashButtonStyle(radius: 10))
    }
}

struct PipThinking: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scene
    let title: String

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || scene != .active)) { context in
            let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.2) / 2.2
            let x = reduceMotion || scene != .active ? 0.5 : t * 1.9 - 0.45
            Text(title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                .foregroundStyle(LinearGradient(colors: [.primary.opacity(0.52), .primary, .primary.opacity(0.52)],
                                                startPoint: UnitPoint(x: x - 0.34, y: 0.5),
                                                endPoint: UnitPoint(x: x + 0.34, y: 0.5)))
        }
        .accessibilityLabel(title)
    }
}

struct PipReview: View {
    @Environment(Library.self) private var library
    let deck: Int64
    var headerHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let batches = library.pipProposals(for: deck)
        let pip = library.pip
        let lines = pip.lines(deck)
        let linked = Set(lines.compactMap(\.batch))
        let others = batches.filter { !linked.contains($0.id) }
        let jobs = pip.state.jobs.filter { library.pipScope(deck, includes: $0.file.deck) }
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if !others.isEmpty {
                        bubble(L("Hier sind meine Vorschläge. Schau kurz drüber."), user: false)
                        ForEach(others) { batch in PipProposal(batch: batch, conversation: deck) }
                    }
                    if lines.isEmpty && others.isEmpty && jobs.isEmpty {
                        bubble(L("Wenn du neue Folien ablegst, prüfe ich im Hintergrund, welche Karten noch fehlen. Du kannst mir auch schreiben „Prüfe meine Stapelstruktur und schlage passendere Kapitel vor.“"), user: false)
                    }
                    ForEach(lines) { line in
                        VStack(alignment: .leading, spacing: 9) {
                            if line.summary == nil || line.receipt != nil, !line.text.isEmpty, line.text != line.receipt {
                                bubble(line.text, user: line.user).help(line.model ?? "")
                            }
                            if let summary = line.summary {
                                PipConfirmation(summary: summary, root: library.deck(deck)?.path ?? "")
                                    .transition(.scale(scale: 0.96, anchor: .leading).combined(with: .opacity))
                            } else if let batch = batches.first(where: { $0.id == line.batch }) {
                                PipProposal(batch: batch, conversation: deck)
                            }
                        }
                    }
                    if batches.isEmpty, jobs.isEmpty, pip.rule(deck).value.enabled, let deckInfo = library.deck(deck) {
                        let scope = PipScope(root: deckInfo, library: library)
                        if lines.last?.summary != nil, !scope.duplicates.isEmpty {
                            Button("Doppelte Kapitel prüfen") { pip.suggestDuplicates(deck) }
                                .buttonStyle(QuietButtonStyle())
                        }
                        if scope.root.id == deck, !scope.emptyChapters(in: library).isEmpty {
                            Button("Leere Kapitel prüfen") { pip.suggestEmptyChapters(deck) }
                                .buttonStyle(QuietButtonStyle())
                        }
                    }
                    if let job = jobs.first(where: { $0.error != nil }), let failure = job.error {
                        Button { library.sheet = .pip(job.file.deck) } label: {
                            Label(failure, systemImage: "exclamationmark.circle").lineLimit(3).foregroundStyle(Theme.warning)
                        }.buttonStyle(.plain)
                    }
                    if jobs.contains(where: { $0.error == nil }) { PipThinking(title: pip.phase.title) }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
            }
            .contentMargins(.top, headerHeight, for: .scrollContent)
            .contentMargins(.top, headerHeight, for: .scrollIndicators)
            .mask {
                VStack(spacing: 0) {
                    if headerHeight > 0 {
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black.opacity(0.12), location: 0.35),
                            .init(color: .black.opacity(0.42), location: 0.68),
                            .init(color: .black, location: 1)
                        ], startPoint: .top, endPoint: .bottom).frame(height: headerHeight + 10)
                    }
                    Rectangle()
                }
            }
            .onAppear {
                if let line = lines.last, let id = line.batch, batches.contains(where: { $0.id == id }) {
                    reader.scrollTo(line.id, anchor: .top)
                } else if !lines.isEmpty && others.isEmpty {
                    reader.scrollTo("end", anchor: .bottom)
                }
            }
            .onChange(of: lines.last?.id) {
                if let line = lines.last, line.batch != nil {
                    reader.scrollTo(line.id, anchor: .top)
                } else {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { reader.scrollTo("end") }
                }
            }
        }
        if batches.count > 1 {
            let count = batches.reduce(0) { $0 + $1.selectedCount }
            HStack {
                Spacer()
                Button {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.38, bounce: 0.16)) {
                        pip.accept(Set(batches.map(\.id)), in: deck)
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text("Alle übernehmen")
                        Text("\(count)").monospacedDigit().opacity(0.74)
                    }
                }.buttonStyle(PrimaryButtonStyle()).disabled(count == 0 || Sync.shared.running || library.busy != nil)
            }.padding(.horizontal, 16).padding(.vertical, 8)
        }
    }

    private func bubble(_ text: String, user: Bool) -> some View {
        Text(text).font(.system(size: 14)).lineSpacing(2).textSelection(.enabled)
            .foregroundStyle(user ? Color.white : Theme.ink)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(user ? Theme.pipBlue : .primary.opacity(0.055), in: .rect(cornerRadius: 17))
            .padding(user ? .leading : .trailing, 24)
            .frame(maxWidth: .infinity, alignment: user ? .trailing : .leading)
    }
}

private struct PipConfirmation: View {
    let summary: PipStore.Summary
    let root: String
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.due)
                Text(summary.message).textSelection(.enabled).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }.font(.system(size: 14))
            if !summary.destinations.isEmpty {
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 5) {
                        Text(expanded ? L("Details ausblenden") : L("Details anzeigen"))
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                    }.font(.system(size: 12.5)).foregroundStyle(.secondary).contentShape(.rect)
                }.buttonStyle(.plain)
                if expanded {
                    ForEach(summary.destinations.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, id: \.self) { path in
                        let label = path.hasPrefix(root + "::") ? String(path.dropFirst(root.count + 2)) : path
                        HStack(spacing: 8) {
                            Image(systemName: "folder.fill").foregroundStyle(.blue.gradient)
                            Text(label.replacingOccurrences(of: "::", with: " › ")).lineLimit(2).help(path)
                            Spacer(minLength: 4)
                            Text("\(summary.destinations[path] ?? 0)").foregroundStyle(.secondary).monospacedDigit()
                        }.font(.system(size: 13))
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(.primary.opacity(0.055), in: .rect(cornerRadius: 17))
        .padding(.trailing, 24)
    }
}

private struct PipProposal: View {
    @Environment(Library.self) private var library
    let batch: PipBatch
    let conversation: Int64
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var openDeck: String?
    @State private var hoveredDeck: String?
    private var groups: [String] { Array(Set(batch.cards.map(\.deck))).sorted { $0.localizedStandardCompare($1) == .orderedAscending } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Icon(.file, size: 14)
                Text((batch.source as NSString).lastPathComponent).help(batch.source).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .font(.system(size: 12.5)).foregroundStyle(.secondary).help(batch.model)
            Panel(radius: 14) {
                VStack(spacing: 0) {
                    ForEach(Array((batch.answers ?? []).enumerated()), id: \.element.id) { index, answer in
                        let key = batch.answerOffset + index
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(answer.question).fontWeight(.medium)
                                Text("Bisher").font(.caption).foregroundStyle(.secondary)
                                Text(answer.previous).foregroundStyle(.secondary)
                                Text("Vorschlag").font(.caption).foregroundStyle(Theme.due)
                                Text(answer.replacement)
                            }
                            .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            check([key], selected: !batch.excluded.contains(key))
                        }.padding(12)
                        if index + 1 < (batch.answers?.count ?? 0) || batch.answerOffset > 0 { Hairline() }
                    }
                    ForEach(Array((batch.moves ?? []).enumerated()), id: \.element.id) { index, move in
                        let key = batch.cards.count + index
                        HStack(spacing: 10) {
                            Image(systemName: move.isDeck ? "folder.fill" : "rectangle.on.rectangle")
                                .font(.system(size: 18)).foregroundStyle(.blue.gradient)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(move.title).font(.system(size: 13, weight: .medium)).lineLimit(2)
                                if let ids = move.mergeCards {
                                    Text(ids.isEmpty ? L("Leeren Stapel archivieren") : L("\(ids.count) \(Word.card(ids.count)) verschieben und den leeren Stapel archivieren"))
                                        .foregroundStyle(.secondary)
                                }
                                Text(move.from.replacingOccurrences(of: "::", with: " › ")).foregroundStyle(.secondary)
                                if move.mergeCards?.isEmpty != true {
                                    Text("→ " + move.to.replacingOccurrences(of: "::", with: " › ")).foregroundStyle(Theme.due)
                                }
                            }.font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            check([key], selected: !batch.excluded.contains(key))
                        }.padding(11)
                        if index + 1 < (batch.moves?.count ?? 0) || !groups.isEmpty { Hairline() }
                    }
                    ForEach(groups, id: \.self) { path in
                        let indices = batch.cards.indices.filter { batch.cards[$0].deck == path }
                        if path != groups.first { Hairline() }
                        folder(path, indices: indices)
                        if openDeck == path {
                            ForEach(indices, id: \.self) { i in
                                Hairline().padding(.leading, 14)
                                card(i)
                            }
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                Button("\(batch.selectedCount) übernehmen") {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.38, bounce: 0.16)) { library.pip.accept([batch.id], in: conversation) }
                }
                    .buttonStyle(PrimaryButtonStyle()).disabled(batch.selectedCount == 0 || Sync.shared.running || library.busy != nil)
                Button("Verwerfen") { library.pip.discard(batch.id) }.buttonStyle(QuietButtonStyle())
            }
        }
    }

    private func folder(_ path: String, indices: [Int]) -> some View {
        let fresh = !library.flatDecks.contains { $0.path == path }
        let count = indices.filter { !batch.excluded.contains($0) }.count
        let expanded = openDeck == path
        return HStack(spacing: 9) {
            Button {
                withAnimation(.snappy(duration: 0.18)) { openDeck = expanded ? nil : path }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 22)).foregroundStyle(.blue.gradient)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(path.components(separatedBy: "::").last ?? path)
                            .font(.system(size: 13.5, weight: .medium)).lineLimit(2)
                        HStack(spacing: 5) {
                            if fresh { Text("Neu").foregroundStyle(Theme.due).padding(.trailing, 3) }
                            Text("\(count) \(Word.card(count))")
                        }.font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Icon(.right, size: 16).foregroundStyle(.secondary).rotationEffect(.degrees(expanded ? 90 : 0))
                }.contentShape(.rect).padding(.vertical, 12).padding(.leading, 13)
            }.buttonStyle(.plain).help(path)
            check(indices, selected: count == indices.count, partial: count > 0 && count < indices.count)
        }.padding(.trailing, 10)
        .background(.primary.opacity(hoveredDeck == path ? 0.045 : 0))
        .contentShape(.rect)
        .onHover { inside in
            if inside { hoveredDeck = path }
            else if hoveredDeck == path { hoveredDeck = nil }
        }
        .animation(.easeOut(duration: 0.12), value: hoveredDeck)
    }

    private func check(_ indices: [Int], selected: Bool, partial: Bool = false) -> some View {
        Button { library.pip.toggle(batch.id, indices) } label: {
            Image(systemName: partial ? "minus.circle.fill" : selected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 17)).foregroundStyle(selected || partial ? Theme.due : Color.secondary)
                .frame(width: 24, height: 28)
        }.buttonStyle(.plain).accessibilityLabel(selected || partial ? L("Abwählen") : L("Auswählen"))
    }

    private func card(_ i: Int) -> some View {
        let fields = batch.cards[i].fields
        return HStack(alignment: .top, spacing: 8) {
            Button {
                library.sheet = .pipCard(batch.id, i)
            } label: {
                Text(fields[0].plain).font(.system(size: 13, weight: .medium))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6).padding(.horizontal, 7).contentShape(.rect)
            }.buttonStyle(WashButtonStyle(radius: 7)).help(L("Vorschau"))
            check([i], selected: !batch.excluded.contains(i))
        }.padding(.leading, 8).padding(.trailing, 10).padding(.vertical, 6)
    }
}

/// Zeigt die echte Vorlage, ohne die vorgeschlagene Karte schon in der Sammlung anzulegen.
struct PipCardSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var close
    let batchID: UUID
    @State var index: Int

    var body: some View {
        if let batch = library.pip.state.proposals.first(where: { $0.id == batchID }),
           let card = batch.cards[safe: index] {
            let indices = batch.cards.indices.filter { batch.cards[$0].deck == card.deck }
            let position = indices.firstIndex(of: index) ?? 0
            let type = library.noteTypes.first { $0.name == card.notetype }.flatMap { library.noteType($0.id) }
            SheetFrame(title: card.deck.components(separatedBy: "::").last ?? card.deck, width: 580, leadingAction: true) {
                Panel(radius: 14) {
                    NotePreview(type: type, fields: card.fields, tags: card.tags)
                        .frame(height: 352)
                }.padding(.horizontal, 22)
            } footer: {
                if indices.count > 1 {
                    IconButton(.back, L("Zurück")) { index = indices[position - 1] }
                        .disabled(position == 0).keyboardShortcut(.leftArrow, modifiers: [])
                    Text("\(position + 1) von \(indices.count)").font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary)
                    IconButton(.back, String(localized: "seite.weiter", defaultValue: "Weiter")) { index = indices[position + 1] }
                        .disabled(position + 1 == indices.count).scaleEffect(x: -1).keyboardShortcut(.rightArrow, modifiers: [])
                }
                Spacer()
                Toggle("Ausgewählt", isOn: Binding(get: { !batch.excluded.contains(index) }, set: { _ in
                    library.pip.toggle(batch.id, [index])
                })).toggleStyle(.checkbox).tint(Theme.accent).padding(.trailing, 8)
                Button("Fertig") { close() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
        } else {
            Color.clear.onAppear { close() }
        }
    }
}
