import AuthenticationServices
import CryptoKit
import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Wohin Karto die Sync-Kopie legt. Karto selbst betreibt keinen Server.
enum CloudProvider: String, CaseIterable, Identifiable, Sendable {
    case iCloud = "icloud", googleDrive = "drive"
    var id: String { rawValue }
    var name: String { switch self { case .iCloud: "iCloud"; case .googleDrive: L("Google Drive") } }
}

struct CloudItem: Sendable {
    let name: String
    let modified: Date
}

/// Ein flacher Ablageort für Dateien. Namen sind eindeutig und werden nie überschrieben.
protocol CloudStore: Sendable {
    func list() async throws -> [CloudItem]
    func download(_ name: String, to file: URL) async throws
    func upload(_ file: URL, as name: String) async throws
    func delete(_ name: String) async throws
    /// Gleich werden viele Dateien gebraucht. Wer kann, holt sie schon von selbst.
    func prepare(_ names: [String]) async
}
extension CloudStore { func prepare(_ names: [String]) async {} }

enum CloudError: LocalizedError {
    case noICloud, notConnected, missing(String), server(Int, String)
    var errorDescription: String? {
        switch self {
        case .noICloud: L("iCloud ist auf diesem Gerät nicht verfügbar")
        case .notConnected: L("Google Drive ist nicht verbunden")
        case .missing(let name): L("\(name) fehlt in der Cloud")
        case .server(let status, let text): L("Google Drive antwortet nicht (\(status))\(text.isEmpty ? "" : ": \(text)")")
        }
    }
}

// MARK: Ordner und iCloud

/// Ein Ordner im Dateisystem. Für iCloud mit Dateikoordination, damit iCloud Dateien erst lädt und sauber übernimmt.
struct FolderStore: CloudStore {
    let folder: URL
    var coordinated = false

    func list() async throws -> [CloudItem] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        return urls.compactMap { url in
            var name = url.lastPathComponent
            // Noch nicht geladene iCloud-Dateien heißen auf dem iPhone ".name.icloud".
            if name.hasPrefix("."), name.hasSuffix(".icloud") { name = String(name.dropFirst().dropLast(7)) }
            else if name.hasPrefix(".") { return nil }
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return CloudItem(name: name, modified: date)
        }
    }

    func download(_ name: String, to file: URL) async throws {
        let source = folder.appending(path: name)
        try await Task.detached {
            if coordinated { try? FileManager.default.startDownloadingUbiquitousItem(at: source) }
            try coordinate(source, writing: false) { url in
                try? FileManager.default.removeItem(at: file)
                try FileManager.default.copyItem(at: url, to: file)
            }
        }.value
    }

    /// iCloud lädt angeforderte Dateien selbst, auch während iOS die App anhält.
    func prepare(_ names: [String]) async {
        guard coordinated else { return }
        await Task.detached { for name in names { try? FileManager.default.startDownloadingUbiquitousItem(at: folder.appending(path: name)) } }.value
    }

    func upload(_ file: URL, as name: String) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appending(path: name)
        // Erst neben dem Ziel fertig schreiben, dann umbenennen. So sieht kein Gerät eine halbe Datei.
        let part = folder.appending(path: ".\(UUID().uuidString).part")
        try await Task.detached {
            try FileManager.default.copyItem(at: file, to: part)
            do {
                try coordinate(target, writing: true) { url in
                    try? FileManager.default.removeItem(at: url)
                    try FileManager.default.moveItem(at: part, to: url)
                }
            } catch { try? FileManager.default.removeItem(at: part); throw error }
        }.value
    }

    func delete(_ name: String) async throws {
        let target = folder.appending(path: name)
        try await Task.detached {
            try coordinate(target, writing: true, deleting: true) { url in
                if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            }
        }.value
    }

    private func coordinate(_ url: URL, writing: Bool, deleting: Bool = false, _ work: (URL) throws -> Void) throws {
        guard coordinated else { return try work(url) }
        var failure: Error?
        var outer: NSError?
        let coordinator = NSFileCoordinator()
        if writing {
            coordinator.coordinate(writingItemAt: url, options: deleting ? .forDeleting : .forReplacing, error: &outer) { url in
                do { try work(url) } catch { failure = error }
            }
        } else {
            coordinator.coordinate(readingItemAt: url, options: [], error: &outer) { url in
                do { try work(url) } catch { failure = error }
            }
        }
        if let error = outer ?? failure { throw error }
    }
}

enum ICloud {
    static let container = "iCloud.app.karto"

    /// Unsichtbarer Ordner im iCloud-Container von Karto, auf Mac und iPhone derselbe.
    /// Nicht auf dem Hauptthread aufrufen, das System fragt dabei iCloud.
    nonisolated static func folder() -> URL? {
        if let url = FileManager.default.url(forUbiquityContainerIdentifier: container) { return url.appending(path: "Sync") }
        #if os(macOS)
        // Ohne Berechtigung im Programm liegt derselbe Container hier, wenn iCloud Drive an ist.
        let shared = URL.homeDirectory.appending(path: "Library/Mobile Documents")
        if FileManager.default.fileExists(atPath: shared.path) {
            return shared.appending(path: container.replacingOccurrences(of: ".", with: "~")).appending(path: "Sync")
        }
        #endif
        return nil
    }

    /// Schnelle Prüfung für die Einstellungen.
    @MainActor static var available: Bool {
        #if os(macOS)
        FileManager.default.ubiquityIdentityToken != nil || FileManager.default.fileExists(atPath: URL.homeDirectory.appending(path: "Library/Mobile Documents").path)
        #else
        FileManager.default.ubiquityIdentityToken != nil
        #endif
    }
}

// MARK: Google Drive

/// Verbindung zu Google Drive, nur für Karto-eigene Daten (versteckter App-Ordner).
@MainActor @Observable
final class GoogleDrive {
    /// Client-ID eines OAuth-Clients vom Typ „iOS“ aus der Google Cloud Console, mit Drive API und Bereich drive.appdata.
    /// Leer, solange Karto dort nicht eingerichtet ist.
    nonisolated static let clientID = "628520154809-8r312lt1me9msr189qsdtprni0tjpk5m.apps.googleusercontent.com"
    nonisolated static var configured: Bool { !clientID.isEmpty }

    struct Tokens: Codable, Equatable { var access: String; var refresh: String; var expires: Double; var email: String? }

    private(set) var tokens: Tokens?
    private(set) var busy = false
    var problem: String?
    var connected: Bool { tokens != nil }
    var email: String? { tokens?.email }

    @ObservationIgnored private let file: URL
    @ObservationIgnored private var refreshing: Task<Tokens, Error>?
    @ObservationIgnored private var browser: ASWebAuthenticationSession?
    @ObservationIgnored private let anchor = AuthAnchor()

    init(home: URL) {
        file = home.appending(path: "google.json")
        tokens = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Tokens.self, from: $0) }
    }

    nonisolated private static var scheme: String { clientID.split(separator: ".").reversed().joined(separator: ".") }
    nonisolated private static var redirect: String { "\(scheme):/oauth2redirect" }

    func connect() async {
        guard Self.configured, !busy else { return }
        busy = true; problem = nil; defer { busy = false }
        do {
            let verifier = Data((0..<48).map { _ in UInt8.random(in: .min ... .max) }).base64URL
            var parts = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
            parts.queryItems = [
                .init(name: "client_id", value: Self.clientID), .init(name: "redirect_uri", value: Self.redirect),
                .init(name: "response_type", value: "code"), .init(name: "scope", value: "openid email https://www.googleapis.com/auth/drive.appdata"),
                .init(name: "code_challenge", value: Data(SHA256.hash(data: Data(verifier.utf8))).base64URL), .init(name: "code_challenge_method", value: "S256"),
                .init(name: "access_type", value: "offline"), .init(name: "prompt", value: "consent"),
            ]
            let answer = try await open(parts.url!)
            guard let code = URLComponents(url: answer, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value else { throw CloudError.notConnected }
            let fresh = try await Self.token(["grant_type": "authorization_code", "code": code, "code_verifier": verifier, "redirect_uri": Self.redirect], old: nil)
            try store(fresh)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
        } catch { problem = error.localizedDescription }
    }

    func disconnect() async {
        if let tokens {
            var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke?token=\(tokens.refresh)")!)
            request.httpMethod = "POST"
            _ = try? await URLSession.shared.data(for: request)
        }
        try? FileManager.default.removeItem(at: file)
        tokens = nil
    }

    /// Gültiger Zugang. Mehrere Aufrufe zugleich teilen sich eine Erneuerung.
    func accessToken() async throws -> String {
        guard let tokens else { throw CloudError.notConnected }
        if tokens.expires > Date.now.timeIntervalSince1970 + 60 { return tokens.access }
        if let refreshing { return try await refreshing.value.access }
        let task = Task { try await Self.token(["grant_type": "refresh_token", "refresh_token": tokens.refresh], old: tokens) }
        refreshing = task; defer { refreshing = nil }
        do {
            let fresh = try await task.value
            guard self.tokens == tokens else { throw CloudError.notConnected }
            try store(fresh)
            return fresh.access
        } catch CloudError.server(let status, _) where status == 400 || status == 401 {
            // Zugriff in Google widerrufen: neu verbinden.
            try? FileManager.default.removeItem(at: file); self.tokens = nil
            throw CloudError.notConnected
        }
    }

    private func store(_ new: Tokens) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let part = file.appendingPathExtension("neu")
        try? FileManager.default.removeItem(at: part)
        guard FileManager.default.createFile(atPath: part.path, contents: try JSONEncoder().encode(new), attributes: [.posixPermissions: 0o600]),
              rename(part.path, file.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        tokens = new
    }

    nonisolated private static func token(_ fields: [String: String], old: Tokens?) async throws -> Tokens {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = (fields.merging(["client_id": clientID]) { a, _ in a }).map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = Data((form.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw CloudError.server(status, String(decoding: data.prefix(200), as: UTF8.self)) }
        struct Answer: Decodable { var access_token: String; var refresh_token: String?; var expires_in: Double; var id_token: String? }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        let email = answer.id_token.flatMap { Self.email(fromIDToken: $0) } ?? old?.email
        guard let refresh = answer.refresh_token ?? old?.refresh else { throw CloudError.notConnected }
        return Tokens(access: answer.access_token, refresh: refresh, expires: Date.now.timeIntervalSince1970 + answer.expires_in, email: email)
    }

    nonisolated private static func email(fromIDToken token: String) -> String? {
        let parts = token.split(separator: ".")
        guard parts.count > 1 else { return nil }
        var text = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 { text += "=" }
        guard let data = Data(base64Encoded: text), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object["email"] as? String
    }

    private func open(_ url: URL) async throws -> URL {
        defer { browser = nil }
        return try await withCheckedThrowingContinuation { done in
            let browser = ASWebAuthenticationSession(url: url, callback: .customScheme(Self.scheme)) { url, error in
                if let url { done.resume(returning: url) } else { done.resume(throwing: error ?? CloudError.notConnected) }
            }
            browser.presentationContextProvider = anchor
            self.browser = browser
            browser.start()
        }
    }
}

private final class AuthAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            #if os(macOS)
            NSApp.keyWindow ?? ASPresentationAnchor()
            #else
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
            #endif
        }
    }
}

/// Der versteckte App-Ordner in Google Drive. Nutzer sehen ihn nicht, Karto sieht nur ihn.
final class DriveStore: CloudStore, @unchecked Sendable {
    private let token: @Sendable () async throws -> String
    private let lock = NSLock()
    /// Name zu Datei-ID, aus der letzten Liste.
    private var ids: [String: String] = [:]

    init(token: @escaping @Sendable () async throws -> String) { self.token = token }

    func list() async throws -> [CloudItem] {
        var items: [CloudItem] = [], found: [String: String] = [:], page: String?
        repeat {
            var parts = URLComponents(string: "https://www.googleapis.com/drive/v3/files")!
            parts.queryItems = [.init(name: "spaces", value: "appDataFolder"), .init(name: "pageSize", value: "1000"),
                                .init(name: "fields", value: "nextPageToken,files(id,name,modifiedTime)")] + (page.map { [.init(name: "pageToken", value: $0)] } ?? [])
            let data = try await call(URLRequest(url: parts.url!))
            struct Page: Decodable { struct File: Decodable { var id: String; var name: String; var modifiedTime: String? }; var files: [File]; var nextPageToken: String? }
            let answer = try JSONDecoder().decode(Page.self, from: data)
            for file in answer.files {
                found[file.name] = file.id
                items.append(CloudItem(name: file.name, modified: file.modifiedTime.flatMap { try? Date($0, strategy: .iso8601) } ?? .distantPast))
            }
            page = answer.nextPageToken
        } while page != nil
        lock.withLock { ids = found }
        return items
    }

    func download(_ name: String, to file: URL) async throws {
        let id = try await id(of: name)
        var request = URLRequest(url: URL(string: "https://www.googleapis.com/drive/v3/files/\(id)?alt=media")!, timeoutInterval: 300)
        request.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
        let (temp, response) = try await URLSession.shared.download(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { try? FileManager.default.removeItem(at: temp); throw CloudError.server(status, "") }
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: temp, to: file)
    }

    func upload(_ file: URL, as name: String) async throws {
        // Fortsetzbares Hochladen: erst die Angaben, dann der Inhalt in einem Stück.
        var start = URLRequest(url: URL(string: "https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable&fields=id")!)
        start.httpMethod = "POST"
        start.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        start.httpBody = try JSONSerialization.data(withJSONObject: ["name": name, "parents": ["appDataFolder"]])
        start.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
        let (_, response) = try await URLSession.shared.data(for: start)
        let http = response as? HTTPURLResponse
        guard http?.statusCode == 200, let location = http?.value(forHTTPHeaderField: "Location").flatMap(URL.init(string:)) else {
            throw CloudError.server(http?.statusCode ?? 0, "")
        }
        var put = URLRequest(url: location, timeoutInterval: 600)
        put.httpMethod = "PUT"
        let (data, done) = try await URLSession.shared.upload(for: put, fromFile: file)
        let status = (done as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw CloudError.server(status, String(decoding: data.prefix(200), as: UTF8.self)) }
        if let id = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["id"] as? String { lock.withLock { ids[name] = id } }
    }

    func delete(_ name: String) async throws {
        guard let id = try? await id(of: name) else { return }
        var request = URLRequest(url: URL(string: "https://www.googleapis.com/drive/v3/files/\(id)")!)
        request.httpMethod = "DELETE"
        do { _ = try await call(request) } catch CloudError.server(404, _) {}
        lock.withLock { ids[name] = nil }
    }

    private func id(of name: String) async throws -> String {
        if let id = lock.withLock({ ids[name] }) { return id }
        _ = try await list()
        guard let id = lock.withLock({ ids[name] }) else { throw CloudError.missing(name) }
        return id
    }

    private func call(_ request: URLRequest) async throws -> Data {
        var request = request
        request.timeoutInterval = 60
        request.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw CloudError.server(status, String(decoding: data.prefix(200), as: UTF8.self)) }
        return data
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
