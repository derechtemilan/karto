import Foundation
import SQLite3

/// Kleiner Zugriff auf die Datei der Sammlung, wenn der Kern sie gerade nicht offen hat.
final class SQLiteFile {
    private var db: OpaquePointer?

    init(_ url: URL, readOnly: Bool) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { throw CocoaError(.fileNoSuchFile) }
        let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE
        guard sqlite3_open_v2(url.path, &db, flags, nil) == SQLITE_OK else { defer { sqlite3_close(db) }; throw failure() }
        sqlite3_busy_timeout(db, 3000)
        // Anki sortiert Namen mit eigener Regel. Für diese Abfragen genügt Groß- und Kleinschreibung zu ignorieren.
        sqlite3_create_collation_v2(db, "unicase", SQLITE_UTF8, nil, { _, l1, p1, l2, p2 in
            let a = String(decoding: UnsafeRawBufferPointer(start: p1, count: Int(l1)), as: UTF8.self).lowercased()
            let b = String(decoding: UnsafeRawBufferPointer(start: p2, count: Int(l2)), as: UTF8.self).lowercased()
            return a < b ? -1 : a > b ? 1 : 0
        }, nil)
    }
    deinit { sqlite3_close(db) }

    func run(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            let error = failure()
            sqlite3_exec(db, "rollback", nil, nil, nil)
            throw error
        }
    }

    func rows(_ sql: String) throws -> [[Int64?]] {
        try query(sql) { statement, i in sqlite3_column_type(statement, i) == SQLITE_NULL ? nil : sqlite3_column_int64(statement, i) }
    }
    func text(_ sql: String) throws -> [[String?]] {
        try query(sql) { statement, i in sqlite3_column_text(statement, i).map { String(cString: $0) } }
    }

    private func query<T>(_ sql: String, _ value: (OpaquePointer?, Int32) -> T) throws -> [[T]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw failure() }
        defer { sqlite3_finalize(statement) }
        var result: [[T]] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            result.append((0..<sqlite3_column_count(statement)).map { value(statement, $0) })
        }
        return result
    }

    private func failure() -> Error {
        NSError(domain: "SQLite", code: Int(sqlite3_errcode(db)), userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
    }
}
