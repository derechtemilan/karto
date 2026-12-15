import XCTest

final class UpdaterTests: XCTestCase {
    func testVersions() {
        XCTAssertTrue(Updater.isNewer("1.10", than: "1.9"))
        XCTAssertTrue(Updater.isNewer("1.0.1", than: "1.0"))
        XCTAssertFalse(Updater.isNewer("1.0", than: "1.0.0"))
        XCTAssertFalse(Updater.isNewer("0.9", than: "1.0"))
        XCTAssertFalse(Updater.isNewer("unfug", than: "1.0"))
    }

    func testRelease() throws {
        let json = #"{"tag_name":"v1.1","body":"- Neu\n","assets":[{"name":"Notizen.txt","browser_download_url":"https://example.com/a.txt"},{"name":"Karto.dmg","browser_download_url":"https://example.com/Karto.dmg"}]}"#
        XCTAssertEqual(try Updater.read(Data(json.utf8)), .init(version: "1.1", notes: "- Neu", file: URL(string: "https://example.com/Karto.dmg")!))
        XCTAssertNil(try Updater.read(Data(#"{"tag_name":"v1.1","body":null,"assets":[]}"#.utf8)))
    }

    /// Fremde, aber gültig signierte Programme kommen nicht durch.
    func testForeignAppIsRejected() {
        XCTAssertThrowsError(try Updater.verify(URL(filePath: "/System/Applications/Calculator.app")))
    }

    func testSwapReplacesApp() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "karto-swap-\(UUID().uuidString)"), stage = root.appending(path: "stage")
        defer { try? FileManager.default.removeItem(at: root) }
        for path in ["Karto Alt.app", "stage/Karto.app"] { try FileManager.default.createDirectory(at: root.appending(path: path), withIntermediateDirectories: true) }
        try "neu".write(to: stage.appending(path: "Karto.app/version"), atomically: true, encoding: .utf8)
        let process = Process(); process.executableURL = URL(filePath: "/bin/sh")
        // Nichts öffnen: `open` wird durch eine leere Funktion ersetzt.
        process.arguments = ["-c", "open() { :; }\n" + Updater.swap, "karto-update", "999999", root.appending(path: "Karto Alt.app").path, stage.path]
        try process.run(); process.waitUntilExit()
        XCTAssertEqual(try String(contentsOf: root.appending(path: "Karto Alt.app/version"), encoding: .utf8), "neu")
        XCTAssertFalse(FileManager.default.fileExists(atPath: stage.path))
    }
}
