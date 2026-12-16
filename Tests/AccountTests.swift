import XCTest

@MainActor
final class AccountTests: XCTestCase {
    /// Merkt sich Anfragen und antwortet nach Drehbuch.
    private final class Server {
        var requests: [URLRequest] = []
        var answers: [(Int, String)] = []
        var offline = false
        func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
            requests.append(request)
            await Task.yield()
            if offline { throw URLError(.notConnectedToInternet) }
            let (status, text) = answers.isEmpty ? (200, "{}") : answers.removeFirst()
            return (Data(text.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        func body(_ index: Int) -> [String: Any] { (try? JSONSerialization.jsonObject(with: requests[index].httpBody ?? Data())) as? [String: Any] ?? [:] }
    }

    private var file: URL!
    override func setUp() { file = FileManager.default.temporaryDirectory.appending(path: "karto-konto-\(UUID().uuidString)/konto.json") }
    override func tearDown() { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }

    private func answer(_ name: String, expires: Double = 3600) -> String {
        #"{"access_token":"\#(name)","refresh_token":"r-\#(name)","expires_in":\#(expires),"expires_at":\#(Date.now.timeIntervalSince1970 + expires),"user":{"id":"1","email":"a@b.de"}}"#
    }
    private func signedIn(_ server: Server, expires: Double = 3600) async -> Account {
        let account = Account(file: file, send: server.send)
        server.answers = [(200, answer("alt", expires: expires))]
        await account.signIn(" A@B.de ", " geheim 1 ")
        return account
    }

    func testPasswordSignsInAndSurvivesRestart() async throws {
        let server = Server(), account = await signedIn(server)
        XCTAssertEqual(account.session?.user.email, "a@b.de"); XCTAssertNil(account.problem)
        XCTAssertEqual(server.body(0)["email"] as? String, "a@b.de")
        XCTAssertEqual(server.body(0)["password"] as? String, " geheim 1 ", "Das Passwort bleibt, wie es getippt wurde")
        XCTAssertEqual(server.requests[0].url?.query, "grant_type=password")
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("geheim"))
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
        XCTAssertEqual(Account(file: file, send: server.send).session, account.session)
    }

    func testSignUp() async {
        let server = Server(), account = Account(file: file, send: server.send)
        await account.signUp("a@b.de", "kurz"); XCTAssertTrue(server.requests.isEmpty); XCTAssertEqual(account.problem, "Das Passwort braucht mindestens 8 Zeichen")
        server.answers = [(422, #"{"code":422,"error_code":"user_already_exists","msg":"User already registered"}"#)]
        await account.signUp("a@b.de", "lang genug"); XCTAssertEqual(account.problem, "Für diese Adresse gibt es schon ein Konto")
        server.answers = [(200, #"{"id":"1","email":"a@b.de","confirmation_sent_at":"2026-12-14T21:00:00Z"}"#)]
        await account.signUp("a@b.de", "lang genug"); XCTAssertNil(account.session); XCTAssertEqual(account.problem, "Diese Adresse ist noch nicht bestätigt")
        server.answers = [(200, answer("neu"))]
        await account.signUp("a@b.de", "lang genug"); XCTAssertNotNil(account.session); XCTAssertNil(account.problem)
        XCTAssertEqual(server.requests.last?.url?.path, "/auth/v1/signup")
    }

    func testWrongPassword() async {
        let server = Server(), account = Account(file: file, send: server.send)
        server.answers = [(400, #"{"code":400,"error_code":"invalid_credentials","msg":"Invalid login credentials"}"#)]
        await account.signIn("a@b.de", "falsch"); XCTAssertNil(account.session); XCTAssertEqual(account.problem, "E-Mail oder Passwort stimmt nicht")
    }

    func testExpiredSessionIsRenewedOnlyOnce() async throws {
        let server = Server(), account = await signedIn(server, expires: 5)
        server.answers = [(200, answer("neu"))]
        async let one = account.token(); async let two = account.token()
        let tokens = try await [one, two]
        XCTAssertEqual(tokens, ["neu", "neu"]); XCTAssertEqual(server.requests.count, 2)
        XCTAssertEqual(server.requests[1].url?.query, "grant_type=refresh_token")
        XCTAssertEqual(server.body(1)["refresh_token"] as? String, "r-alt")
    }

    func testOfflineKeepsTheSessionButARevokedOneEnds() async {
        let server = Server(), account = await signedIn(server, expires: 5)
        server.offline = true
        await account.check(); XCTAssertNotNil(account.session)
        server.offline = false; server.answers = [(500, "{}")]
        await account.check(); XCTAssertNotNil(account.session)
        server.answers = [(429, "{}")]
        await account.check(); XCTAssertNotNil(account.session)
        // So antwortet Supabase auf einen unbekannten Schlüssel.
        server.answers = [(400, #"{"code":400,"error_code":"validation_failed","msg":"Refresh token is not valid"}"#)]
        await account.check(); XCTAssertNil(account.session); XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testSignOutWorksOffline() async {
        let server = Server(), account = await signedIn(server)
        server.offline = true
        await account.signOut()
        XCTAssertEqual(server.requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer alt")
        XCTAssertNil(account.session); XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testDeleteRemovesTheAccountAndSignsOut() async throws {
        let server = Server(), account = await signedIn(server)
        let cards = file.deletingLastPathComponent().appending(path: "collection.anki2")
        try Data("Karten".utf8).write(to: cards)
        server.answers = [(200, #"{"deleted":true}"#)]
        await account.delete()
        XCTAssertEqual(server.requests.count, 2); XCTAssertEqual(server.requests[1].httpMethod, "POST")
        XCTAssertEqual(server.requests[1].url?.path, "/functions/v1/delete-account")
        XCTAssertEqual(server.requests[1].value(forHTTPHeaderField: "Authorization"), "Bearer alt")
        XCTAssertNil(account.session); XCTAssertNil(account.problem); XCTAssertFalse(account.busy)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try Data(contentsOf: cards), Data("Karten".utf8))
    }

    func testFailedDeleteKeepsTheSession() async {
        let server = Server(), account = await signedIn(server)
        server.offline = true
        await account.delete()
        XCTAssertNotNil(account.session); XCTAssertEqual(account.problem, "Keine Verbindung zum Server")
        server.offline = false
        // 404 kommt, solange die Funktion auf dem Server fehlt.
        for (status, problem) in [(404, "Das Konto wurde nicht gelöscht. Bitte versuch es später noch einmal."), (502, "Das Konto wurde nicht gelöscht. Bitte versuch es später noch einmal."),
                                  (401, "Bitte neu anmelden"), (429, "Zu viele Versuche. Bitte etwas warten")] {
            server.answers = [(status, #"{"error_code":"delete_failed"}"#)]
            await account.delete()
            XCTAssertNotNil(account.session, "\(status)"); XCTAssertEqual(account.problem, problem)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    func testDeleteRenewsAnExpiredSessionFirst() async {
        let server = Server(), account = await signedIn(server, expires: 5)
        server.answers = [(500, "{}")]
        await account.delete()
        XCTAssertNotNil(account.session); XCTAssertEqual(server.requests.count, 2, "Ohne gültigen Zugang fragt Karto gar nicht erst")
        server.answers = [(200, answer("neu")), (200, "{}")]
        await account.delete()
        XCTAssertEqual(server.requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer neu"); XCTAssertNil(account.session)
    }

    /// Beispiel aus RFC 7636.
    func testChallenge() {
        XCTAssertEqual(Account.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }
}
