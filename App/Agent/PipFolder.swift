import CoreServices
import CryptoKit
import Foundation

/// Die Originale bleiben im Finder. Nur Textauszüge und die letzte Dateiliste liegen neben der Sammlung.
struct PipFolder: Codable, Equatable {
    let url: URL
    let identity: String
    var writable: Bool
    var indexed = false
    var documents: [Document] = []
    var exports: Set<String> = []

    struct Document: Codable, Equatable {
        var file: ShelfFile
        let relative: String
        let modified: Date
        let bytes: Int
        let digest: String
    }

    init(_ url: URL, writable: Bool) throws {
        self.url = url.standardizedFileURL.resolvingSymlinksInPath()
        self.writable = writable
        identity = try Self.identity(self.url)
    }

    private static func identity(_ url: URL) throws -> String {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory,
              let inode = attributes[.systemFileNumber] as? NSNumber,
              let volume = attributes[.systemNumber] as? NSNumber else { throw CocoaError(.fileReadNoSuchFile) }
        return "\(volume):\(inode)"
    }

    func verify() throws {
        guard url.resolvingSymlinksInPath().path == url.path, try Self.identity(url) == identity else {
            throw AgentError.failed(L("Ordner erneut verbinden"))
        }
    }

    func original(_ document: Document) -> URL? {
        let file = url.appending(path: document.relative).standardizedFileURL
        guard (try? verify()) != nil, file.path.hasPrefix(url.path + "/"),
              file.resolvingSymlinksInPath().path == file.path else { return nil }
        return file
    }

    /// Kein Modellpfad und kein Überschreiben. Der Dateiname kommt aus dem Speichern-Dialog.
    mutating func write(_ text: String, as proposed: String) throws -> URL {
        try verify()
        let stem = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard writable, !stem.isEmpty, !stem.hasPrefix("."), !stem.contains("/"), !stem.contains(":"),
              !stem.contains("\0"), !text.isEmpty else { throw CocoaError(.fileWriteNoPermission) }
        let name = stem.hasSuffix(".md") ? stem : stem + ".md"
        let target = url.appending(component: name)
        try Data(text.utf8).write(to: target, options: .withoutOverwriting)
        exports.insert(name)
        return target
    }

    struct Scan {
        var documents: [Document] = []
        var failures: [String] = []
        var texts: [UUID: [String]] = [:]
    }

    static func digest(_ url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        while let chunk = try file.read(upToCount: 1_048_576), !chunk.isEmpty {
            try Task.checkCancellation()
            hash.update(data: chunk)
        }
        return Data(hash.finalize()).base64EncodedString()
    }

    func scan(deck: Int64) throws -> Scan {
        try verify()
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .isAliasFileKey, .contentModificationDateKey, .fileSizeKey]
        var result = Scan()
        guard let entries = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in false })
        else { throw CocoaError(.fileReadNoPermission) }
        let old = Dictionary(uniqueKeysWithValues: documents.map { ($0.relative, $0) })
        for case let entry as URL in entries {
            try Task.checkCancellation()
            // Der Enumerator liefert /private/var auch dann, wenn der Finder /var gewählt hat.
            let path = entry.standardizedFileURL
            guard ShelfReader.reads(path), !path.lastPathComponent.hasPrefix("~$"), path.path.hasPrefix(url.path + "/") else { continue }
            let name = String(path.path.dropFirst(url.path.count + 1))
            guard !exports.contains(name) else { continue }
            do {
                let info = try path.resourceValues(forKeys: keys)
                guard info.isRegularFile == true, info.isSymbolicLink != true, info.isAliasFile != true,
                      path.resolvingSymlinksInPath().path == path.path,
                      let modified = info.contentModificationDate, let bytes = info.fileSize else { continue }
                if let previous = old[name], previous.modified == modified, previous.bytes == bytes {
                    result.documents.append(previous)
                    continue
                }
                let digest = try Self.digest(path)
                let pages = try autoreleasepool { try ShelfReader.pages(of: path) }
                let after = try URL(fileURLWithPath: path.path).resourceValues(forKeys: keys)
                guard after.contentModificationDate == modified, after.fileSize == bytes else { throw CocoaError(.fileReadUnknown) }
                let file = ShelfFile(id: UUID(), nr: 0, deck: deck, name: name, pages: pages.count, added: .now)
                result.documents.append(.init(file: file, relative: name, modified: modified, bytes: bytes, digest: digest))
                result.texts[file.id] = pages
            } catch is CancellationError { throw CancellationError() }
            catch { result.failures.append(name) }
        }
        try verify()
        return result
    }
}

/// FSEvents fasst Änderungen zusammen. Deshalb liest Karto nach einer kurzen Ruhepause das Verzeichnis neu.
final class PipWatch {
    private var stream: FSEventStreamRef?
    private final class Handler {
        let send: @MainActor () -> Void
        init(_ send: @escaping @MainActor () -> Void) { self.send = send }
    }

    init?(urls: [URL], changed: @escaping @MainActor () -> Void) {
        guard !urls.isEmpty else { return nil }
        let handler = Handler(changed)
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(handler).toOpaque(),
            retain: { UnsafeRawPointer(Unmanaged<Handler>.fromOpaque($0!).retain().toOpaque()) },
            release: { Unmanaged<Handler>.fromOpaque($0!).release() }, copyDescription: nil)
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot)
        guard let stream = FSEventStreamCreate(nil, { _, info, _, _, _, _ in
            guard let info else { return }
            let callback = Unmanaged<Handler>.fromOpaque(info).takeUnretainedValue()
            Task { @MainActor in callback.send() }
        }, &context, urls.map(\.path) as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.6, flags) else { return nil }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, .main)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
            return nil
        }
    }

    deinit {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
