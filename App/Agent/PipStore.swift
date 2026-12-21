import Foundation
import Observation

extension Library {
    func pipDeck(_ focus: AgentFocus) -> Int64? {
        switch focus {
        case .deck(let id), .options(let id): return id
        case .card(let id):
            if let session { return session.deckID }
            guard let first = try? search("nid:\(id)", sort: "noteCrt", reverse: false).first, let card = card(first) else { return nil }
            return card.homeDeckID == 0 ? card.deckID : card.homeDeckID
        case .cards: return currentDeckID
        default: return nil
        }
    }
}

struct PipRule: Codable, Equatable {
    var enabled = false
    var children = true
    var uploads = true
    var folder = true
    var revisions = false
    /// Leer bedeutet automatische Wahl, sonst Anbieter und die genaue Modellkennung.
    var model = ""
}

struct PipBatch: Codable, Identifiable {
    let id: UUID
    let deck: Int64
    let source: String
    let model: String
    let cards: [Changeset.Create]
    var response: String?
    var moves: [PipMove]?
    var answers: [PipAnswer]?
    var excluded = Set<Int>()
    var selected: [Changeset.Create] { cards.indices.compactMap { excluded.contains($0) ? nil : cards[$0] } }
    var selectedMoves: [PipMove] {
        (moves ?? []).enumerated().compactMap { excluded.contains(cards.count + $0.offset) ? nil : $0.element }
    }
    var answerOffset: Int { cards.count + (moves?.count ?? 0) }
    var selectedAnswers: [PipAnswer] {
        (answers ?? []).enumerated().compactMap { excluded.contains(answerOffset + $0.offset) ? nil : $0.element }
    }
    var count: Int { answerOffset + (answers?.count ?? 0) }
    var selectedCount: Int { count - excluded.count }
}

@Observable @MainActor
final class PipStore {
    enum Phase {
        case waiting, reading, thinking, writing, comparing
        var title: String {
            switch self {
            case .waiting: L("Pip wartet")
            case .reading: L("Pip prüft Unterlagen")
            case .thinking: L("Pip denkt nach")
            case .writing: L("Pip bereitet Karten vor")
            case .comparing: L("Pip gleicht Karten ab")
            }
        }
    }
    var phase = Phase.waiting
    let filing = PipFiling()
    struct Summary: Codable {
        var cards = 0
        var changes = 0
        var destinations: [String: Int] = [:]

        var message: String {
            if changes > 0 {
                let total = cards + changes
                return total == 1 ? L("Ich habe eine Änderung übernommen.") : L("Ich habe \(total) Änderungen übernommen.")
            }
            if cards == 0 { return L("Die Karten waren schon vorhanden.") }
            if cards == 1 { return L("Ich habe eine Karte hinzugefügt.") }
            if destinations.count > 1 { return L("Ich habe \(cards) Karten auf \(destinations.count) Stapel verteilt.") }
            return L("Ich habe \(cards) Karten hinzugefügt.")
        }

        mutating func add(_ items: [Changeset.Create], moves: Int) {
            cards += items.count
            changes += moves
            for card in items { destinations[card.deck, default: 0] += 1 }
        }
    }

    struct Line: Codable, Identifiable {
        var id = UUID()
        let user: Bool
        let text: String
        var batch: UUID?
        var model: String?
        var scope: Int64? // Eigenständige Regeln teilen die Ansicht, aber keinen Modellkontext.
        var receipt: String? // Nur in älteren Versionen pro Vorschlag gespeichert.
        var summary: Summary?
    }
    struct Job: Codable, Identifiable {
        let file: ShelfFile
        let digest: String
        var question: String?
        var attachments: [Data]?
        var revision = false
        var report: Bool? // Eine direkt abgelegte Datei bekommt auch ohne Vorschläge eine Rückmeldung.
        var id: UUID { file.id }
        var error: String?
    }
    struct State: Codable {
        var threads: [Int64: [Line]]?
        var lastConversation: Int64?
        var rules: [Int64: PipRule] = [:]
        var folders: [Int64: PipFolder] = [:]
        var next = 1_000_000
        var jobs: [Job] = []
        var proposals: [PipBatch] = []
        var seen: [Int64: Set<String>] = [:]
    }
    private(set) var state = State()
    var requestedChat: Int64?
    struct Draft {
        var text = ""
        var files: [Attachment] = []
    }
    // Nur im Arbeitsspeicher, damit ein Wechsel zum Agenten den Entwurf nicht verwirft.
    var drafts: [Int64: Draft] = [:]
    private(set) var scanning = Set<Int64>()
    private(set) var issues: [Int64: String] = [:]
    private(set) var running: Job?
    @ObservationIgnored var modelOptions: [PipModel]?
    @ObservationIgnored var generate: ((Provider, AgentRequest) async throws -> AgentOutput)?
    @ObservationIgnored weak var library: Library?
    @ObservationIgnored private var watch: PipWatch?
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var scans: [Int64: Task<Void, Never>] = [:]
    @ObservationIgnored private var rescan = Set<Int64>()
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored var runner: AgentRunner?
    @ObservationIgnored private var invalid = false
    let root: URL
    private var index: URL { root.appending(path: "pip.json") }
    private func cache(_ file: ShelfFile) -> URL { root.appending(path: "\(file.id).json") }

    init(root: URL) {
        self.root = root.appending(path: "Agent/Pip")
        do {
            try FileManager.default.createDirectory(at: self.root, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: index.path) {
                state = try JSONDecoder().decode(State.self, from: Data(contentsOf: index))
            }
        } catch { invalid = true }
    }

    func start(_ library: Library) {
        self.library = library
        guard !invalid else { library.errorMessage = L("Pips Daten konnten nicht gelesen werden."); return }
        library.shelf.onAdd = { [weak self] file in self?.uploaded(file) }
        library.shelf.linkedURL = { [weak self] file in
            guard let folder = self?.state.folders[file.deck], let doc = folder.documents.first(where: { $0.file.id == file.id }) else { return nil }
            return folder.original(doc)
        }
        library.shelf.linkedPages = { [weak self] file in
            guard let self, let data = try? Data(contentsOf: self.cache(file)) else { return [] }
            return (try? JSONDecoder().decode([String].self, from: data)) ?? []
        }
        consolidateConversations(library)
        watchFolders()
        drain()
    }

    func stop() {
        watch = nil
        debounce?.cancel()
        for task in scans.values { task.cancel() }
        scans = [:]
        worker?.cancel()
        runner?.cancel()
        library = nil
    }

    private func save() {
        guard !invalid else { return }
        do { try JSONEncoder().encode(state).write(to: index, options: .atomic) }
        catch { library?.errorMessage = error.localizedDescription }
    }

    func rule(_ deck: Int64) -> (owner: Int64, value: PipRule) {
        if let own = state.rules[deck] { return (deck, own) }
        return inheritedRule(deck) ?? (deck, PipRule())
    }

    private func inheritedRule(_ deck: Int64) -> (owner: Int64, value: PipRule)? {
        if let library, let path = library.deck(deck)?.path,
           let parent = library.flatDecks.last(where: { path.hasPrefix($0.path + "::") && state.rules[$0.id] != nil }),
           let inherited = state.rules[parent.id], inherited.children { return (parent.id, inherited) }
        return nil
    }

    func finishSetup(_ rule: PipRule, deck: Int64) {
        let activate = rule.enabled && !self.rule(deck).value.enabled
        configure(rule, deck: deck)
        guard activate else { return }
        if lines(deck).isEmpty {
            let welcome = rule.folder || rule.uploads || rule.revisions
                ? L("Ich gleiche neue Dateien aus deiner Ablage oder deinem Arbeitsordner im Hintergrund mit deinen Karten ab. Ich schlage neue Karten, klarere Antworten und passende Kapitel vor. Du entscheidest, was du übernimmst.")
                : L("Ich schlage neue Karten, klarere Antworten und passende Kapitel vor. Du entscheidest, was du übernimmst.")
            append(Line(user: false, text: welcome), to: deck)
        }
        state.lastConversation = conversationDeck(deck)
        save()
        requestedChat = chatAgent(deck)
        library?.showAgent = true
    }

    func configure(_ rule: PipRule?, deck: Int64) {
        let previous = running.map { self.rule($0.file.deck).value.model }
        state.rules[deck] = rule?.enabled == true && rule == inheritedRule(deck)?.value ? nil : rule
        state.jobs = state.jobs.filter { permitted($0.file, revision: $0.revision) }
        if let running, !permitted(running.file, revision: running.revision) || self.rule(running.file.deck).value.model != previous {
            runner?.cancel()
        }
        save()
        drain()
    }

    private func permitted(_ file: ShelfFile, revision: Bool = false) -> Bool {
        guard let library, library.flatDecks.contains(where: { $0.id == file.deck && !$0.filtered }) else { return false }
        let r = rule(file.deck).value
        if file.nr == 0 { return r.enabled }
        guard library.shelf.file(nr: file.nr)?.id == file.id else { return false }
        return r.enabled && (file.nr >= 1_000_000 ? (revision ? r.revisions : r.folder) : r.uploads)
    }

    func connection(_ id: Int64) -> (owner: Int64, folder: PipFolder)? {
        if let folder = state.folders[id] { return (id, folder) }
        guard !state.folders.isEmpty, let library, let path = library.deck(id)?.path,
              let ancestor = library.flatDecks.last(where: { state.folders[$0.id] != nil && path.hasPrefix($0.path + "::") }),
              let folder = state.folders[ancestor.id] else { return nil }
        return (ancestor.id, folder)
    }

    func connect(_ folder: PipFolder?, deck: Int64) {
        if state.folders[deck]?.identity == folder?.identity, let folder {
            state.folders[deck]?.writable = folder.writable
        } else {
            for item in state.folders[deck]?.documents ?? [] { forget(item.file) }
            state.folders[deck] = folder
        }
        scans[deck]?.cancel()
        scans[deck] = nil
        scanning.remove(deck)
        issues[deck] = nil
        save()
        watchFolders()
    }

    func export(_ text: String, name: String, deck: Int64) throws -> URL {
        guard var folder = state.folders[deck] else { throw CocoaError(.fileNoSuchFile) }
        let target = try folder.write(text, as: name)
        state.folders[deck] = folder
        save()
        return target
    }

    private func watchFolders() {
        watch = PipWatch(urls: state.folders.values.map(\.url)) { [weak self] in self?.refresh() }
        for deck in state.folders.keys { scan(deck) }
        publishFiles()
    }

    func refresh() {
        guard !state.folders.isEmpty else { return }
        debounce?.cancel()
        debounce = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard let self else { return }
            for deck in state.folders.keys { scan(deck) }
        }
    }

    private func publishFiles() {
        library?.shelf.linked = state.folders.values.flatMap { $0.documents.map(\.file) }
    }

    private func forget(_ file: ShelfFile) {
        if running?.id == file.id { runner?.cancel() }
        state.jobs.removeAll { $0.id == file.id }
        try? FileManager.default.removeItem(at: cache(file))
    }

    func scan(_ deck: Int64) {
        guard let folder = state.folders[deck], library?.flatDecks.contains(where: { $0.id == deck }) == true else { return }
        guard scans[deck] == nil else { rescan.insert(deck); return }
        scanning.insert(deck)
        scans[deck] = Task { [weak self] in
            let work = Task.detached(priority: .utility) { try folder.scan(deck: deck) }
            let result = await withTaskCancellationHandler { await work.result } onCancel: { work.cancel() }
            guard let self, !Task.isCancelled, var current = state.folders[deck] else { return }
            defer {
                scanning.remove(deck)
                scans[deck] = nil
                if rescan.remove(deck) != nil { scan(deck) }
                drain()
            }
            do {
                let found = try result.get()
                let old = Dictionary(uniqueKeysWithValues: current.documents.map { ($0.relative, $0) })
                let ids = Set(found.documents.map(\.file.id))
                let r = rule(deck).value
                var docs = [PipFolder.Document]()
                var pending = [Job]()
                var known = Set(current.documents.map(\.digest))
                for var doc in found.documents where !current.exports.contains(doc.relative) {
                    if let pages = found.texts[doc.file.id] {
                        doc.file.nr = state.next
                        state.next += 1
                        try JSONEncoder().encode(pages).write(to: cache(doc.file), options: .atomic)
                        if current.indexed, r.enabled, known.insert(doc.digest).inserted,
                           old[doc.relative] == nil ? r.folder : r.revisions {
                            pending.append(Job(file: doc.file, digest: doc.digest, revision: old[doc.relative] != nil))
                        }
                    }
                    docs.append(doc)
                }
                for previous in current.documents where !ids.contains(previous.file.id) { forget(previous.file) }
                current.documents = docs
                current.indexed = true
                state.folders[deck] = current
                publishFiles()
                for job in pending { enqueue(job) }
                issues[deck] = found.failures.isEmpty ? nil : L("Nicht lesbar: \(found.failures.prefix(3).joined(separator: ", "))")
                save()
            } catch { issues[deck] = error.localizedDescription }
        }
    }

    private func uploaded(_ file: ShelfFile, report: Bool = true) {
        guard permitted(file), let url = library?.shelf.original(file) else { return }
        Task { [weak self] in
            let digest = await Task.detached(priority: .utility) { try? PipFolder.digest(url) }.value
            guard let self, let digest, permitted(file) else { return }
            let job = Job(file: file, digest: digest, report: report)
            if !enqueue(job), report {
                let message: String
                if state.seen[file.deck]?.contains(digest) == true {
                    if connection(file.deck)?.folder.documents.contains(where: { $0.digest == digest }) == true {
                        message = L("„\(file.title)“ liegt auch im Arbeitsordner. Ich habe diese Version schon geprüft.")
                    } else {
                        message = L("Ich habe diese Version von „\(file.title)“ schon geprüft.")
                    }
                } else {
                    message = L("„\(file.title)“ ist schon zur Prüfung vorgemerkt.")
                }
                append(Line(user: false, text: message), to: file.deck)
            }
            save()
            drain()
        }
    }

    func analyzeExisting(_ deck: Int64) {
        let r = rule(deck).value
        if r.folder {
            for doc in state.folders[deck]?.documents ?? [] { enqueue(Job(file: doc.file, digest: doc.digest)) }
        }
        if r.uploads {
            for file in library?.shelf.files ?? [] where file.deck == deck { uploaded(file, report: false) }
        }
        save()
        drain()
    }

    func lines(_ id: Int64) -> [Line] {
        // Bei alten Nachrichten steht die Bestätigung neben der ursprünglichen Antwort.
        // Nur den Status bündeln, die Texte und ihre IDs bleiben im Verlauf erhalten.
        var result = state.threads?[conversationDeck(id)] ?? []
        var legacy = Summary()
        for i in result.indices {
            guard let receipt = result[i].receipt else { continue }
            let count = receipt.split(whereSeparator: { !$0.isNumber }).first.flatMap { Int($0) } ?? 0
            let text = receipt.lowercased()
            if text.contains("änderung") || text.contains("change") { legacy.changes += count }
            else { legacy.cards += count }
            result[i].batch = nil
            if i + 1 == result.count || result[i + 1].receipt == nil {
                result[i].summary = legacy
                legacy = Summary()
            }
        }
        return result
    }

    func conversationDeck(_ id: Int64) -> Int64 {
        guard let library, let path = library.deck(id)?.path else { return id }
        return library.decks.first { path == $0.path || path.hasPrefix($0.path + "::") }?.id ?? id
    }

    /// Die Ansicht ist gemeinsam. Eine nur für ein Kapitel erteilte Freigabe bleibt lokal.
    func chatAgent(_ id: Int64) -> Int64 {
        let top = conversationDeck(id)
        if !rule(top).value.enabled, rule(id).value.enabled { return rule(id).owner }
        return top
    }

    private func consolidateConversations(_ library: Library) {
        var changed = false
        var recovered: [Int64: Set<Int64>] = [:]
        for deck in library.flatDecks {
            guard let own = state.rules[deck.id], own.enabled, let parent = inheritedRule(deck.id),
                  parent.value == own else { continue }
            state.rules[deck.id] = nil
            if deck.total == 0 { recovered[parent.owner, default: []].insert(deck.id) }
            changed = true
        }
        // Alte Verläufe haben keine Zeitstempel. Jeden Block in seiner Reihenfolge behalten.
        let recent = state.lastConversation
        for deck in library.flatDecks where state.threads?[deck.id] != nil {
            let top = conversationDeck(deck.id)
            guard top != deck.id, var lines = state.threads?.removeValue(forKey: deck.id) else { continue }
            let owner = rule(deck.id).owner
            if owner != top {
                for i in lines.indices where lines[i].scope == nil { lines[i].scope = owner }
            }
            if recent == deck.id { state.threads?[top, default: []].append(contentsOf: lines) }
            else { state.threads?[top, default: []].insert(contentsOf: lines, at: 0) }
            changed = true
        }
        if let recent, conversationDeck(recent) != recent {
            state.lastConversation = conversationDeck(recent)
            changed = true
        }
        for (owner, ids) in recovered { suggestEmptyChapters(owner, only: ids) }
        if changed { save() }
    }

    private func append(_ line: Line, to deck: Int64) {
        if state.threads == nil { state.threads = [:] }
        let top = conversationDeck(deck)
        var line = line
        let owner = rule(deck).owner
        if owner != top { line.scope = owner }
        state.threads?[top, default: []].append(line)
    }

    func send(_ text: String, deck: Int64, files: [Attachment] = []) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, rule(deck).value.enabled else { return }
        let file = ShelfFile(id: UUID(), nr: 0, deck: deck, name: L("Pip"), pages: 0, added: .now)
        let content = files.map { "\($0.name)\n\($0.text)" }.joined(separator: "\n")
        let job = Job(file: file, digest: file.id.uuidString, question: text + (content.isEmpty ? "" : "\n" + content),
                      attachments: files.compactMap(\.image))
        guard permitted(file) else { return }
        state.lastConversation = conversationDeck(deck)
        append(Line(user: true, text: (files.map(\.name) + [text]).joined(separator: "\n")), to: deck)
        state.jobs.insert(job, at: 0)
        save()
        drain()
    }

    func suggestEmptyChapters(_ id: Int64, only ids: Set<Int64>? = nil) {
        guard let library, let deck = library.deck(id), rule(id).value.enabled,
              library.pipProposals(for: id).isEmpty else { return }
        let scope = PipScope(root: deck, library: library)
        let moves = scope.emptyChapters(in: library).filter { ids?.contains($0.id) ?? true }.compactMap {
            scope.merge($0.id, into: scope.root.path, library: library)
        }.filter { $0.mergeCards?.isEmpty == true }
        guard !moves.isEmpty else { return }
        let batch = PipBatch(id: UUID(), deck: id, source: L("Stapelstruktur"), model: L("Lokal"), cards: [], moves: moves)
        state.proposals.append(batch)
        append(Line(user: false, text: L("Diese Kapitel sind leer. Soll ich sie archivieren?"), batch: batch.id), to: id)
        state.lastConversation = conversationDeck(id)
        save()
    }

    func suggestDuplicates(_ id: Int64) {
        guard let library, let deck = library.deck(id), rule(id).value.enabled,
              library.pipProposals(for: id).isEmpty else { return }
        let moves = PipScope(root: deck, library: library).proposedMerges(in: library)
        let batch = PipBatch(id: UUID(), deck: id, source: L("Stapelstruktur"), model: L("Lokal"), cards: [], moves: moves)
        if moves.isEmpty {
            append(Line(user: false, text: L("Ich habe keine weiteren Kapitel gefunden, die ich sicher zusammenführen kann.")), to: id)
        } else {
            state.proposals.append(batch)
            append(Line(user: false, text: L("Ich würde diese Kapitel zusammenführen und die leeren Stapel anschließend archivieren."), batch: batch.id), to: id)
        }
        state.lastConversation = conversationDeck(id)
        save()
    }

    @discardableResult private func enqueue(_ job: Job) -> Bool {
        guard permitted(job.file, revision: job.revision), state.seen[job.file.deck]?.contains(job.digest) != true,
              !state.jobs.contains(where: { $0.file.deck == job.file.deck && $0.digest == job.digest }) else { return false }
        state.jobs.append(job)
        return true
    }

    func retry(_ deck: Int64) {
        for i in state.jobs.indices where state.jobs[i].file.deck == deck { state.jobs[i].error = nil }
        save()
        drain()
    }

    private func drain() {
        guard worker == nil, !state.jobs.isEmpty else { return }
        worker = Task { [weak self] in
            guard let self else { return }
            defer { worker = nil; running = nil }
            while !Task.isCancelled, let library,
                  let job = state.jobs.first(where: { $0.error == nil && !self.scanning.contains($0.file.deck) }) {
                guard permitted(job.file, revision: job.revision) else { state.jobs.removeAll { $0.id == job.id }; save(); continue }
                if library.busy != nil || Sync.shared.running || library.agent.running {
                    try? await Task.sleep(for: .seconds(1))
                    continue
                }
                running = job
                phase = .reading
                let choice = rule(job.file.deck).value.model
                do {
                    let result = try await propose(job, library: library, choice: choice)
                    guard !Task.isCancelled, permitted(job.file, revision: job.revision), state.jobs.contains(where: { $0.id == job.id }),
                          choice == rule(job.file.deck).value.model else { continue }
                    if result.count > 0 { state.proposals.append(result) }
                    if job.report == true && result.count == 0 {
                        append(Line(user: false, text: L("Ich habe „\(job.file.title)“ geprüft und keine neuen Vorschläge gefunden."), model: result.model), to: job.file.deck)
                    } else if job.question != nil || job.file.nr == 0 || result.count > 0 {
                        let fallback = result.count > 0 ? L("Schau dir meinen Vorschlag an.") : L("Pip hat keine Änderungen gefunden")
                        let answer = result.response?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        append(Line(user: false, text: answer.isEmpty ? fallback : answer,
                                    batch: result.count > 0 ? result.id : nil, model: result.model), to: job.file.deck)
                    }
                    if job.file.nr != 0 { state.seen[job.file.deck, default: []].insert(job.digest) }
                    state.jobs.removeAll { $0.id == job.id }
                } catch is CancellationError {
                    if Task.isCancelled { return }
                } catch {
                    if let i = state.jobs.firstIndex(where: { $0.id == job.id }) {
                        state.jobs[i].error = error.localizedDescription
                    }
                }
                running = nil
                save()
            }
        }
    }

    func toggle(_ id: UUID, _ indices: [Int]) {
        guard let i = state.proposals.firstIndex(where: { $0.id == id }) else { return }
        if indices.allSatisfy(state.proposals[i].excluded.contains) { state.proposals[i].excluded.subtract(indices) }
        else { state.proposals[i].excluded.formUnion(indices) }
        save()
    }

    func discard(_ id: UUID) {
        state.proposals.removeAll { $0.id == id }
        save()
    }

    func accept(_ id: UUID) { accept([id]) }

    func accept(_ ids: Set<UUID>, in conversation: Int64? = nil) {
        guard let library, !Sync.shared.running, library.busy == nil else { return }
        let batches = state.proposals.filter { ids.contains($0.id) && $0.selectedCount > 0 }
        guard !batches.isEmpty else { return }
        do {
            var cards: [Changeset.Create] = []
            var moves: [PipMove] = []
            let accepted = Set(batches.map(\.id))
            var updates: [Changeset.Update] = []
            var allowed = Set<Int64>()
            var archiveWhenEmpty: [Deck] = []
            var summaries: [Int64: Summary] = [:]
            let threads = Dictionary(uniqueKeysWithValues: batches.map { ($0.id, conversationDeck($0.deck)) })
            let last = conversation.map(conversationDeck) ?? batches.first.flatMap { threads[$0.id] }
            let groups = Dictionary(grouping: batches) { rule($0.deck).owner }
            for (owner, group) in groups {
                guard let deck = library.deck(owner) else { throw AgentError.failed(L("Der Zielstapel wurde geändert.")) }
                let scope = PipScope(root: deck, library: library)
                var known = try existingQuestions(scope.root, library: library)
                var additions: [Changeset.Create] = []
                for batch in group {
                    guard scope.paths[batch.deck] != nil, batch.selected.allSatisfy({ scope.allows($0.deck) })
                    else { throw AgentError.failed(L("Der Zielstapel wurde geändert.")) }
                    let clean = batch.selected.filter { known.insert(Self.key($0.fields[0])).inserted }
                    additions += clean
                    for answer in batch.selectedAnswers {
                        guard allowed.insert(answer.note).inserted else {
                            throw AgentError.failed(L("Die Karte wurde inzwischen geändert. Bitte erneut prüfen."))
                        }
                        updates.append(try answer.update(library, scope: scope))
                    }
                    summaries[conversationDeck(batch.deck), default: Summary()].add(clean, moves: batch.selectedMoves.count + batch.selectedAnswers.count)
                }
                let changes = group.flatMap(\.selectedMoves)
                try scope.validate(changes, cards: additions, library: library, accepting: accepted)
                archiveWhenEmpty += scope.emptiedSources(changes, accepting: accepted, library: library)
                cards += additions
                moves += changes
            }
            if !cards.isEmpty || !moves.isEmpty || !updates.isEmpty {
                try library.apply(Changeset(create: cards, update: updates), allowed: allowed,
                                  organization: moves, archiveWhenEmpty: archiveWhenEmpty)
            }
            for (batch, thread) in threads {
                if let i = state.threads?[thread]?.firstIndex(where: { $0.batch == batch }) {
                    state.threads?[thread]?[i].batch = nil
                }
            }
            for (id, summary) in summaries {
                append(Line(user: false, text: summary.message, summary: summary), to: id)
            }
            state.lastConversation = last
            state.proposals.removeAll { accepted.contains($0.id) }
            save()
        } catch { library.errorMessage = error.localizedDescription }
    }
}
