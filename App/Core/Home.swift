import Foundation

/// Wo Karto seine Daten ablegt.
enum Home {
    static var folder: URL {
        #if KARTO_PIP
        return .applicationSupportDirectory.appending(path: "Karto Pip")
        #else
        if let own = ProcessInfo.processInfo.environment["KARTO_HOME"] { return URL(filePath: own) }
        #if os(macOS) && KARTO_TESTFASSUNG
        return .applicationSupportDirectory.appending(path: "Karto Kern")
        #else
        return .applicationSupportDirectory.appending(path: "Karto")
        #endif
        #endif
    }

    #if os(macOS) && KARTO_TESTFASSUNG
    /// Die Testfassung beginnt mit einer Kopie der echten Sammlung und lässt das Original in Ruhe.
    /// Auf demselben Laufwerk ist die Kopie ein Klon und braucht kaum Platz.
    static func copyRealCollection() throws {
        let files = FileManager.default, real = URL.applicationSupportDirectory.appending(path: "Karto")
        guard !files.fileExists(atPath: folder.appending(path: "collection.anki2").path), files.fileExists(atPath: real.appending(path: "collection.anki2").path) else { return }
        let fresh = folder.deletingLastPathComponent().appending(path: ".karto-kern-\(UUID().uuidString)")
        defer { try? files.removeItem(at: fresh) }
        try files.createDirectory(at: fresh, withIntermediateDirectories: true)
        for name in ["collection.anki2", "collection.anki2-wal", "collection.media", "Ablage", "lernzeit.json"] where files.fileExists(atPath: real.appending(path: name).path) {
            try files.copyItem(at: real.appending(path: name), to: fresh.appending(path: name))
        }
        try? files.removeItem(at: folder)
        try files.moveItem(at: fresh, to: folder)
    }
    #endif
}
