import AuthenticationServices
import CryptoKit
import Foundation

/// Anmeldung bei Supabase. Karto funktioniert auch ohne Konto vollständig.
@MainActor @Observable
final class Account {
    struct Session: Codable, Equatable {
        struct User: Codable, Equatable { var id: String, email: String? }
        var access_token: String, refresh_token: String, expires_at: Double, user: User
    }
    typealias Transport = (URLRequest) async throws -> (Data, URLResponse)

    static var shared = Account()
    nonisolated static let server = URL(string: "https://pjvthdkzyibaqqnzceou.supabase.co/auth/v1")!
    /// Löscht das eigene Konto, siehe `supabase/functions`.
    nonisolated static let deletion = URL(string: "https://pjvthdkzyibaqqnzceou.supabase.co/functions/v1/delete-account")!
    /// Öffentlicher Schlüssel. Er erlaubt nur, was jeder Besucher darf.
    nonisolated static let publicKey = "sb_publishable_EeMQvF81nKDu3OoUHbhJIg_Ia1KbhiC"
    nonisolated static let callback = "karto://login"

    private(set) var session: Session?
    private(set) var busy = false
    /// Google erscheint erst, wenn es auf dem Server eingerichtet ist.
    private(set) var google = false
    var problem: String?

    @ObservationIgnored private let file: URL
    @ObservationIgnored private let send: Transport
    @ObservationIgnored private var refreshing: Task<Session, Error>?
    @ObservationIgnored private var browser: ASWebAuthenticationSession?
    @ObservationIgnored private let anchor = Anchor()

    init(file: URL? = nil, send: @escaping Transport = { try await URLSession.shared.data(for: $0) }) {
        let home = ProcessInfo.processInfo.environment["KARTO_HOME"].map { URL(filePath: $0) } ?? URL.applicationSupportDirectory.appending(path: "Karto")
        self.file = file ?? home.appending(path: "konto.json")
        self.send = send
        session = (try? Data(contentsOf: self.file)).flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
    }

    // MARK: Anmelden

    nonisolated static let shortest = 8

    func signIn(_ address: String, _ password: String) async {
        await run { try self.keep(await self.call("token?grant_type=password", ["email": Self.clean(address), "password": password])) }
    }

    func signUp(_ address: String, _ password: String) async {
        await run {
            guard password.count >= Self.shortest else { throw Failure.weakPassword }
            let data = try await self.call("signup", ["email": Self.clean(address), "password": password])
            // Ohne Sitzung verlangt der Server noch eine Bestätigung per Mail.
            guard let session = try? Self.session(from: data) else { throw Failure.unconfirmed }
            try self.store(session)
        }
    }

    nonisolated private static func clean(_ address: String) -> String { address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    func signInWithGoogle() async {
        await run {
            let verifier = Self.verifier()
            var parts = URLComponents(url: Self.server.appending(path: "authorize"), resolvingAgainstBaseURL: false)!
            parts.queryItems = [.init(name: "provider", value: "google"), .init(name: "redirect_to", value: Self.callback),
                                .init(name: "code_challenge", value: Self.challenge(for: verifier)), .init(name: "code_challenge_method", value: "s256")]
            let answer = try await self.open(parts.url!)
            let code = try Self.code(from: answer)
            try self.keep(await self.call("token?grant_type=pkce", ["auth_code": code, "code_verifier": verifier]))
        }
    }

    func signOut() async {
        guard let session else { return }
        busy = true; defer { busy = false }
        // Auch ohne Netz wird das Gerät abgemeldet.
        _ = try? await call("logout?scope=local", [:], token: session.access_token)
        forget()
    }

    /// Löscht das Konto auf dem Server und meldet ab. Karten und Lernstand bleiben unberührt.
    /// Geht etwas schief, steht der Grund in `problem` und man bleibt angemeldet.
    func delete() async {
        await run {
            do {
                let access = try await self.token()
                _ = try await self.call(Self.deletion, [:], token: access)
            } catch let failure as Failure where ![.signedOut, .ended, .tooMany].contains(failure) {
                throw failure == .server(401) ? Failure.ended : .undeleted
            }
            self.forget()
        }
    }

    // MARK: Sitzung

    /// Prüft, was der Server anbietet, und erneuert die Sitzung, wenn nötig.
    func check() async {
        if session != nil { _ = try? await token() }
        struct Settings: Decodable { let external: [String: Bool] }
        if let data = try? await call("settings", nil), let settings = try? JSONDecoder().decode(Settings.self, from: data) { google = settings.external["google"] == true }
    }

    /// Gültiger Zugang für Anfragen. Mehrere Aufrufe zugleich teilen sich eine Erneuerung.
    func token() async throws -> String {
        guard let session else { throw Failure.signedOut }
        if session.expires_at > Date.now.timeIntervalSince1970 + 60 { return session.access_token }
        if let refreshing { return try await refreshing.value.access_token }
        let task = Task {
            do { return try Self.session(from: await self.call("token?grant_type=refresh_token", ["refresh_token": session.refresh_token])) }
            // Lehnt der Server den Schlüssel ab, ist die Sitzung vorbei. Störungen und Wartezeiten beenden sie nicht.
            catch let failure as Failure where failure != .tooMany && !failure.isOutage { throw Failure.ended }
        }
        refreshing = task; defer { refreshing = nil }
        do {
            let fresh = try await task.value
            // In der Zwischenzeit abgemeldet: nicht wieder anmelden.
            guard self.session == session else { throw Failure.signedOut }
            try store(fresh)
            return fresh.access_token
        } catch let failure as Failure {
            if failure == .ended, self.session == session { forget() }
            throw failure
        }
    }

    private func keep(_ data: Data) throws { try store(Self.session(from: data)) }
    private func store(_ new: Session) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Nur für den eigenen Benutzer lesbar, von Anfang an.
        let part = file.appendingPathExtension("neu")
        try? FileManager.default.removeItem(at: part)
        guard FileManager.default.createFile(atPath: part.path, contents: try JSONEncoder().encode(new), attributes: [.posixPermissions: 0o600]),
              rename(part.path, file.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        session = new
    }
    private func forget() { try? FileManager.default.removeItem(at: file); session = nil }

    // MARK: Server

    private func run(_ work: () async throws -> Void) async {
        guard !busy else { return }
        busy = true; problem = nil; defer { busy = false }
        do { try await work() }
        catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {}
        catch is URLError { problem = L("Keine Verbindung zum Server") }
        catch { problem = error.localizedDescription }
    }

    private func call(_ path: String, _ body: [String: Any]?, token: String? = nil) async throws -> Data {
        try await call(URL(string: "\(Self.server.absoluteString)/\(path)")!, body, token: token)
    }
    private func call(_ url: URL, _ body: [String: Any]?, token: String?) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(Self.publicKey, forHTTPHeaderField: "apikey")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await send(request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw Failure(status: status, data: data) }
        return data
    }

    nonisolated static func session(from data: Data) throws -> Session {
        struct Answer: Decodable { var access_token: String, refresh_token: String, expires_in: Double, expires_at: Double?, user: Session.User }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        return .init(access_token: answer.access_token, refresh_token: answer.refresh_token,
                     expires_at: answer.expires_at ?? Date.now.timeIntervalSince1970 + answer.expires_in, user: answer.user)
    }

    enum Failure: LocalizedError, Equatable {
        case signedOut, ended, wrongPassword, weakPassword, taken, unconfirmed, tooMany, notAllowed, undeleted, server(Int)
        init(status: Int, data: Data) {
            let code = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["error_code"] as? String
            self = switch (code, status) {
            case ("invalid_credentials", _): .wrongPassword
            case ("weak_password", _): .weakPassword
            case ("user_already_exists", _), ("email_exists", _): .taken
            case ("email_not_confirmed", _): .unconfirmed
            case ("email_address_not_authorized", _), ("email_address_invalid", _), ("signup_disabled", _): .notAllowed
            case (_, 429): .tooMany
            default: .server(status)
            }
        }
        var isOutage: Bool { if case .server(let status) = self { !(400..<500).contains(status) } else { false } }
        var errorDescription: String? {
            switch self {
            case .signedOut, .ended: L("Bitte neu anmelden")
            case .wrongPassword: L("E-Mail oder Passwort stimmt nicht")
            case .weakPassword: L("Das Passwort braucht mindestens \(Account.shortest) Zeichen")
            case .taken: L("Für diese Adresse gibt es schon ein Konto")
            case .unconfirmed: L("Diese Adresse ist noch nicht bestätigt")
            case .tooMany: L("Zu viele Versuche. Bitte etwas warten")
            case .notAllowed: L("Diese Adresse kann sich nicht anmelden")
            case .undeleted: L("Das Konto wurde nicht gelöscht. Bitte versuch es später noch einmal.")
            case .server(let status): L("Anmeldung nicht möglich (\(status))")
            }
        }
    }

    // MARK: Browser

    nonisolated static func verifier() -> String { base64(Data((0..<48).map { _ in UInt8.random(in: .min ... .max) })) }
    nonisolated static func challenge(for verifier: String) -> String { base64(Data(SHA256.hash(data: Data(verifier.utf8)))) }
    nonisolated private static func base64(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    nonisolated static func code(from url: URL) throws -> String {
        guard let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value else { throw Failure.server(0) }
        return code
    }

    private func open(_ url: URL) async throws -> URL {
        defer { browser = nil }
        return try await withCheckedThrowingContinuation { done in
            let browser = ASWebAuthenticationSession(url: url, callback: .customScheme("karto")) { url, error in
                if let url { done.resume(returning: url) } else { done.resume(throwing: error ?? Failure.server(0)) }
            }
            browser.presentationContextProvider = anchor
            self.browser = browser
            browser.start()
        }
    }
    private final class Anchor: NSObject, ASWebAuthenticationPresentationContextProviding {
        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
            #if os(macOS)
            MainActor.assumeIsolated { NSApp.keyWindow } ?? ASPresentationAnchor()
            #else
            MainActor.assumeIsolated { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor() }
            #endif
        }
    }
}
