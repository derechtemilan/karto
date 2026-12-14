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
        server.answers = [(200, "{}"), (200, answer("alt", expires: expires))]
        await account.requestCode(for: " A@B.de "); await account.confirm("123 456")
        return account
    }

    func testCodeSignsInAndSurvivesRestart() async throws {
        let server = Server(), account = await signedIn(server)
        XCTAssertEqual(account.session?.user.email, "a@b.de"); XCTAssertNil(account.problem)
        XCTAssertEqual(server.body(0)["email"] as? String, "a@b.de")
        XCTAssertEqual(server.body(1)["token"] as? String, "123456")
        XCTAssertEqual(server.requests[1].url?.path, "/auth/v1/verify")
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
        XCTAssertEqual(Account(file: file, send: server.send).session, account.session)
    }

    func testWrongCodeKeepsTheStep() async {
        let server = Server(), account = Account(file: file, send: server.send)
        server.answers = [(200, "{}"), (403, #"{"code":403,"error_code":"otp_expired","msg":"Token has expired or is invalid"}"#)]
        await account.requestCode(for: "a@b.de"); await account.confirm("000000")
        XCTAssertNil(account.session); XCTAssertEqual(account.step, .code("a@b.de")); XCTAssertEqual(account.problem, "Der Code stimmt nicht oder ist abgelaufen")
    }

    func testExpiredSessionIsRenewedOnlyOnce() async throws {
        let server = Server(), account = await signedIn(server, expires: 5)
        server.answers = [(200, answer("neu"))]
        async let one = account.token(); async let two = account.token()
        let tokens = try await [one, two]
        XCTAssertEqual(tokens, ["neu", "neu"]); XCTAssertEqual(server.requests.count, 3)
        XCTAssertEqual(server.requests[2].url?.query, "grant_type=refresh_token")
        XCTAssertEqual(server.body(2)["refresh_token"] as? String, "r-alt")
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

    func testGoogleOnlyWhenOffered() async {
        let server = Server(), account = Account(file: file, send: server.send)
        server.answers = [(200, #"{"external":{"google":false,"email":true}}"#), (200, #"{"external":{"google":true,"email":true}}"#)]
        await account.check(); XCTAssertFalse(account.google)
        await account.check(); XCTAssertTrue(account.google)
    }

    /// Beispiel aus RFC 7636.
    func testChallenge() {
        XCTAssertEqual(Account.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }
}
