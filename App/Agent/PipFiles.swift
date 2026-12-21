import Foundation

/// Das Modell darf nur eine bekannte Datei einem relativen Verzeichnis zuordnen.
struct PipFiles {
    struct Source: Identifiable {
        let id: String
        let url: URL
        let name: String
        let stamp: String
        let copy: Bool
    }
    struct Plan: Identifiable {
        let source: Source
        let directory: String
        var id: String { source.id }
        var relative: String { directory.isEmpty ? source.url.lastPathComponent : directory + "/" + source.url.lastPathComponent }
    }
    let folder: PipFolder
    let sources: [Source]
    let context: [String]
    private static let fm = FileManager.default

    private static func stamp(_ file: URL) throws -> String {
        let values = try URL(fileURLWithPath: file.path).resourceValues(forKeys: [.isRegularFileKey, .isAliasFileKey, .isSymbolicLinkKey, .isHiddenKey])
        guard file.isFileURL, values.isRegularFile == true, values.isAliasFile != true, values.isSymbolicLink != true,
              values.isHidden != true, file.resolvingSymlinksInPath().path == file.path else { throw CocoaError(.fileReadNoPermission) }
        let info = try fm.attributesOfItem(atPath: file.path)
        guard let id = info[.systemFileNumber], let size = info[.size], let date = info[.modificationDate] as? Date else {
            throw CocoaError(.fileReadUnknown)
        }
        return "\(id)/\(size)/\(date.timeIntervalSinceReferenceDate)"
    }

    init(folder: PipFolder, incoming: [URL]) throws {
        try folder.verify()
        guard folder.writable else { throw CocoaError(.fileWriteNoPermission) }
        self.folder = folder
        var files: [Source] = []
        var paths: [String] = []
        let prefix = folder.url.path + "/"
        guard let contents = Self.fm.enumerator(at: folder.url, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { throw CocoaError(.fileReadNoPermission) }
        for case let url as URL in contents {
            try Task.checkCancellation()
            let file = url.standardizedFileURL
            guard file.path.hasPrefix(prefix), let info = try? file.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]),
                  info.isSymbolicLink != true, info.isPackage != true else { continue }
            let name = String(file.path.dropFirst(prefix.count))
            if info.isDirectory == true { paths.append(name + "/"); continue }
            guard let stamp = try? Self.stamp(file) else { continue }
            if incoming.isEmpty {
                files.append(Source(id: "f\(files.count)", url: file, name: name, stamp: stamp, copy: false))
            } else { paths.append(name) }
        }
        for file in incoming.map(\.standardizedFileURL) where !files.contains(where: { $0.url == file }) {
            let copy = !file.path.hasPrefix(prefix)
            files.append(Source(id: "f\(files.count)", url: file, name: copy ? file.lastPathComponent : String(file.path.dropFirst(prefix.count)),
                                stamp: try Self.stamp(file), copy: copy))
        }
        self.sources = files
        self.context = paths
    }

    private func target(_ item: Plan) throws -> URL {
        try folder.verify()
        guard folder.writable, sources.contains(where: { $0.id == item.id && $0.url == item.source.url }),
              try Self.stamp(item.source.url) == item.source.stamp else { throw CocoaError(.fileReadUnknown) }
        var base = folder.url
        let components = item.directory.isEmpty ? [] : item.directory.components(separatedBy: "/")
        guard components.count < 16 else { throw CocoaError(.fileWriteInvalidFileName) }
        for name in components {
            guard !name.isEmpty, !name.hasPrefix("."), !name.contains(":"), !name.contains("\\"),
                  name == name.trimmingCharacters(in: .whitespacesAndNewlines),
                  name.rangeOfCharacter(from: .controlCharacters) == nil else { throw CocoaError(.fileWriteInvalidFileName) }
            base.append(component: name)
            if let attrs = try? Self.fm.attributesOfItem(atPath: base.path) {
                guard attrs[.type] as? FileAttributeType == .typeDirectory,
                      try base.resourceValues(forKeys: [.isPackageKey]).isPackage != true else { throw CocoaError(.fileWriteNoPermission) }
            }
            guard base.resolvingSymlinksInPath().path == base.path else { throw CocoaError(.fileWriteNoPermission) }
        }
        let destination = base.appending(component: item.source.url.lastPathComponent)
        guard (try? Self.fm.attributesOfItem(atPath: destination.path)) == nil else { throw CocoaError(.fileWriteFileExists) }
        return destination
    }

    func plans(_ output: [Changeset.Destination]) throws -> [Plan] {
        var ids = Set<String>(), names = Set<String>()
        var items = [Plan]()
        for row in output {
            guard let source = sources.first(where: { $0.id == row.id }), ids.insert(row.id).inserted else { continue }
            let item = Plan(source: source, directory: row.destination)
            if !source.copy, item.relative == source.name { continue }
            let path = try target(item).path.lowercased()
            guard names.insert(path).inserted else { throw CocoaError(.fileWriteFileExists) }
            items.append(item)
        }
        return items
    }

    func apply(_ items: [Plan], current: PipFolder?) throws {
        guard current?.identity == folder.identity, current?.url == folder.url, current?.writable == true else {
            throw CocoaError(.fileWriteNoPermission)
        }
        for item in items { _ = try target(item) }
        var done = 0
        do {
            for item in items {
                let destination = try target(item)
                try Self.fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                _ = try target(item)
                if item.source.copy { try Self.fm.copyItem(at: item.source.url, to: destination) }
                else { try Self.fm.moveItem(at: item.source.url, to: destination) }
                done += 1
            }
        } catch {
            throw AgentError.failed(L("\(done) Dateien abgelegt. \(error.localizedDescription)"))
        }
    }
}
