import AppKit
import Security

/// Sucht neue Versionen auf GitHub, lädt sie und setzt sie beim Neustart ein.
/// Eingesetzt wird nur, was mit dem eigenen Zertifikat signiert und neuer als die laufende Version ist.
@MainActor @Observable
final class Updater {
    static let shared = Updater()
    nonisolated static let team = "863NFUR6J9"

    struct Release: Equatable {
        let version: String, notes: String, file: URL
    }
    enum Phase: Equatable {
        case idle, checking, found(Release), loading(Release, Double), ready(Release, URL)
    }
    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    private(set) var phase = Phase.idle
    @ObservationIgnored weak var library: Library?
    private static let pause: TimeInterval = 3600
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var looked = Date.distantPast

    static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    /// `KARTO_UPDATES` zeigt beim Testen auf eine eigene Datei. Die Signatur wird trotzdem geprüft.
    private static var feed: URL {
        ProcessInfo.processInfo.environment["KARTO_UPDATES"].flatMap(URL.init(string:)) ?? URL(string: "https://api.github.com/repos/derechtemilan/karto/releases/latest")!
    }

    var release: Release? {
        switch phase {
        case .found(let release), .loading(let release, _), .ready(let release, _): release
        case .idle, .checking: nil
        }
    }
    var title: String {
        switch phase {
        case .idle, .checking: L("Nach Updates suchen")
        case .found(let release): L("Update auf \(release.version)")
        case .loading: L("Update wird geladen")
        case .ready: L("Neu starten für Update")
        }
    }

    // MARK: Suchen

    /// Beim Start: meldet, ob das letzte Update geklappt hat, und sucht jedes Mal. Danach sucht Karto jede Stunde, solange es offen ist.
    func start(_ library: Library) {
        self.library = library
        if let wanted = UserDefaults.standard.string(forKey: "updateTo") {
            UserDefaults.standard.removeObject(forKey: "updateTo")
            if wanted == Self.current { library.toast = L("Karto \(wanted) ist eingesetzt") }
            else { library.errorMessage = L("Das Update auf \(wanted) ließ sich nicht einsetzen. Es läuft weiter Version \(Self.current).") }
        }
        look()
        clock?.cancel()
        clock = Task { [weak self] in
            while true {
                do { try await Task.sleep(for: .seconds(Self.pause)) } catch { return }
                self?.look()
            }
        }
    }

    /// Sucht still. Ließ sich ein gefundenes Update nicht laden, versucht Karto es hier noch einmal.
    private func look() {
        guard library != nil else { return }
        looked = .now
        guard case .found = phase else { Task { await check(quiet: true) }; return }
        if case .update = library?.sheet { return }
        load(quiet: true)
    }

    /// Wenn Karto wieder nach vorn kommt, zum Beispiel nach dem Aufklappen des Macs.
    func lookAgain() {
        if abs(looked.timeIntervalSinceNow) > Self.pause { look() }
    }

    /// Der Knopf im Menü: sucht oder zeigt, was schon gefunden ist.
    func open() {
        #if !KARTO_TESTFASSUNG
        if release != nil { library?.sheet = .update } else { Task { await check(quiet: false) } }
        #endif
    }

    private func check(quiet: Bool) async {
        guard phase == .idle else { return }
        phase = .checking
        if !quiet { library?.busy = L("Suche nach Updates") }
        defer { if !quiet { library?.busy = nil } }
        do {
            var request = URLRequest(url: Self.feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            request.setValue("Karto", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            // 404: Es gibt noch keine Veröffentlichung.
            guard status == 200 || status == 404 else { throw Failure(L("GitHub antwortet gerade nicht (\(status)). Versuch es später noch einmal.")) }
            if status == 200, let release = try Self.read(data), Self.isNewer(release.version, than: Self.current) {
                phase = .found(release)
                // Von selbst gefunden, lädt es still. Das Banner erscheint, wenn nur noch der Neustart fehlt.
                if quiet { load(quiet: true) } else { library?.sheet = .update }
            } else {
                phase = .idle
                if !quiet { library?.toast = L("Karto \(Self.current) ist aktuell") }
            }
        } catch {
            phase = .idle
            if !quiet { library?.errorMessage = error.localizedDescription }
        }
    }

    nonisolated static func read(_ data: Data) throws -> Release? {
        struct Answer: Decodable {
            struct Asset: Decodable { let name: String, browser_download_url: URL }
            let tag_name: String, body: String?, assets: [Asset]
        }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        guard let file = answer.assets.first(where: { $0.name.hasSuffix(".dmg") }) else { return nil }
        let version = answer.tag_name.hasPrefix("v") ? String(answer.tag_name.dropFirst()) : answer.tag_name
        return Release(version: version, notes: (answer.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines), file: file.browser_download_url)
    }

    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        let a = a.split(separator: ".").map { Int($0) ?? 0 }, b = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    // MARK: Laden

    func load(quiet: Bool = false) {
        guard case .found(let release) = phase else { return }
        phase = .loading(release, 0)
        Task {
            do {
                let app = Bundle.main.bundleURL
                guard FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
                    throw Failure(L("Karto darf hier nichts ersetzen. Leg die App in den Programme-Ordner und starte sie von dort."))
                }
                // Auf demselben Laufwerk, damit das Einsetzen nur ein Umbenennen ist.
                let stage = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
                do {
                    let image = stage.appending(path: "Karto.dmg")
                    try await download(release, to: image)
                    let new = try await Task.detached { try Self.unpack(image, version: release.version, in: stage) }.value
                    phase = .ready(release, new)
                } catch {
                    try? FileManager.default.removeItem(at: stage)
                    throw error
                }
            } catch {
                phase = .found(release)
                if !quiet { library?.errorMessage = error.localizedDescription }
            }
        }
    }

    private func download(_ release: Release, to target: URL) async throws {
        let watch = Holder()
        defer { watch.timer?.cancel() }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            let task = URLSession.shared.downloadTask(with: release.file) { file, response, error in
                done.resume(with: Result {
                    if let error { throw error }
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 200
                    guard let file, status == 200 else { throw Failure(L("Das Update ließ sich nicht laden (\(status)).")) }
                    try FileManager.default.moveItem(at: file, to: target)
                })
            }
            watch.timer = Task { [weak self] in
                while !Task.isCancelled {
                    self?.phase = .loading(release, task.progress.fractionCompleted)
                    try? await Task.sleep(for: .milliseconds(150))
                }
            }
            task.resume()
        }
    }
    private final class Holder { var timer: Task<Void, Never>? }

    nonisolated private static func unpack(_ image: URL, version: String, in stage: URL) throws -> URL {
        let mount = stage.appending(path: "Abbild"), app = stage.appending(path: "Karto.app")
        try run("/usr/bin/hdiutil", "attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, image.path)
        defer { try? run("/usr/bin/hdiutil", "detach", "-force", mount.path) }
        try run("/usr/bin/ditto", mount.appending(path: "Karto.app").path, app.path)
        try verify(app)
        let info = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))
        guard info?["CFBundleShortVersionString"] as? String == version else { throw Failure(L("Im Update steckt eine andere Version als angekündigt.")) }
        if let system = info?["LSMinimumSystemVersion"] as? String {
            let now = ProcessInfo.processInfo.operatingSystemVersion
            if isNewer(system, than: "\(now.majorVersion).\(now.minorVersion).\(now.patchVersion)") { throw Failure(L("Karto \(version) braucht mindestens macOS \(system).")) }
        }
        return app
    }

    /// Nur Karto, nur mit Developer ID des eigenen Teams.
    nonisolated static func verify(_ app: URL) throws {
        let rule = #"identifier "app.karto.mac" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = "\#(team)""#
        var code: SecStaticCode?, requirement: SecRequirement?
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
        else { throw Failure(L("Das Update ist nicht richtig signiert und wurde verworfen.")) }
    }

    nonisolated private static func run(_ tool: String, _ arguments: String...) throws {
        let process = Process(); process.executableURL = URL(filePath: tool); process.arguments = arguments
        process.standardInput = FileHandle.nullDevice; process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
        try process.run(); process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure(L("Das Update ließ sich nicht auspacken.")) }
    }

    // MARK: Einsetzen

    /// Wartet, bis Karto beendet ist, tauscht die App und öffnet sie wieder. Klappt der Tausch nicht, startet die alte.
    nonisolated static let swap = """
    pid=$1; app=$2; stage=$3; shift 3
    while kill -0 "$pid" 2>/dev/null; do sleep 0.2; done
    if mv "$app" "$stage/alt.app"; then mv "$stage/Karto.app" "$app" || mv "$stage/alt.app" "$app"; fi
    if [ -n "$KARTO_HOME" ]; then open -n --env KARTO_HOME="$KARTO_HOME" "$app" --args "$@"; else open -n "$app" --args "$@"; fi
    [ -d "$app" ] && rm -rf "$stage"
    """

    func restart() {
        guard case .ready(let release, let new) = phase else { return }
        do {
            let process = Process(); process.executableURL = URL(filePath: "/bin/sh")
            process.arguments = ["-c", Self.swap, "karto-update", "\(ProcessInfo.processInfo.processIdentifier)", Bundle.main.bundleURL.path, new.deletingLastPathComponent().path] + ProcessInfo.processInfo.arguments.dropFirst()
            try process.run()
            UserDefaults.standard.set(release.version, forKey: "updateTo")
            NSApp.terminate(nil)
        } catch { library?.errorMessage = error.localizedDescription }
    }

    #if DEBUG
    /// Für Bilder der Oberfläche.
    func show(_ phase: Phase) { self.phase = phase }
    #endif
}
