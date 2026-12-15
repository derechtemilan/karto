import AppKit
import PDFKit
import UniformTypeIdentifiers
import Vision

/// Holt den Text aus Unterlagen, Seite für Seite. Läuft im Hintergrund.
enum ShelfReader {
    static let images = ["png", "jpg", "jpeg", "gif", "webp", "heic", "tiff"], documents = ["docx", "doc", "rtf", "odt"], texts = ["txt", "md", "markdown", "tex", "html", "htm"]
    static var extensions: [String] { ["pdf", "pptx"] + images + documents + texts }
    static var types: [UTType] { extensions.compactMap { UTType(filenameExtension: $0) } }
    static func reads(_ url: URL) -> Bool { extensions.contains(url.pathExtension.lowercased()) }

    static func pages(of url: URL) throws -> [String] {
        let ext = url.pathExtension.lowercased(), pages: [String]
        switch ext {
        case "pdf": pages = try pdf(url)
        case "pptx": pages = try slides(url)
        case _ where images.contains(ext):
            guard let image = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { throw problem(L("lässt sich nicht öffnen"), url) }
            pages = [try recognize(image)]
        case _ where documents.contains(ext):
            guard let text = try? NSAttributedString(url: url, options: [:], documentAttributes: nil).string else { throw problem(L("lässt sich nicht öffnen"), url) }
            pages = sections(text)
        case _ where texts.contains(ext):
            guard let text = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1)) else { throw problem(L("ist keine Textdatei"), url) }
            pages = sections(ext.hasPrefix("htm") ? text.plain : text)
        default: throw problem(L("hat ein Format, das Karto nicht lesen kann"), url)
        }
        let clean = pages.map { $0.replacingOccurrences(of: "\u{0}", with: "").trimmingCharacters(in: .whitespacesAndNewlines) }
        guard images.contains(ext) || clean.contains(where: { !$0.isEmpty }) else { throw problem(L("enthält keinen lesbaren Text"), url) }
        return clean
    }
    private static func problem(_ text: String, _ url: URL) -> AgentError { .failed("\(url.lastPathComponent) \(text)") }

    // MARK: PDF und Bilder

    private static func pdf(_ url: URL) throws -> [String] {
        guard let document = PDFDocument(url: url) else { throw problem(L("lässt sich nicht öffnen"), url) }
        guard !document.isLocked else { throw problem(L("ist mit einem Passwort geschützt"), url) }
        return try (0..<document.pageCount).map { index in
            try Task.checkCancellation()
            return try autoreleasepool {
                guard let page = document.page(at: index) else { return "" }
                let text = page.string ?? ""
                // Eingescannte Seiten haben keinen Text, höchstens eine Seitenzahl.
                if text.filter(\.isLetter).count >= 12 { return text }
                guard let image = picture(of: page, width: 1800) else { return text }
                let found = try recognize(image)
                return found.count > text.count ? found : text
            }
        }
    }
    private static func picture(of page: PDFPage, width: CGFloat) -> CGImage? {
        let box = page.bounds(for: .cropBox)
        guard box.width > 1, box.height > 1 else { return nil }
        let scale = width / max(box.width, box.height)
        return page.thumbnail(of: .init(width: box.width * scale, height: box.height * scale), for: .cropBox).cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
    private static func recognize(_ image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate; request.recognitionLanguages = ["de-DE", "en-US"]; request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    // MARK: PowerPoint

    /// Eine Präsentation ist ein Zip mit einer XML-Datei je Folie. Entpackt wird nur der Text.
    private static func slides(_ url: URL) throws -> [String] {
        let folder = FileManager.default.temporaryDirectory.appending(path: "karto-folien-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let unzip = Process()
        unzip.executableURL = URL(filePath: "/usr/bin/unzip")
        unzip.arguments = ["-qq", "-o", url.path(percentEncoded: false), "ppt/presentation.xml", "ppt/_rels/*", "ppt/slides/*.xml", "ppt/slides/_rels/*", "ppt/notesSlides/*.xml", "-d", folder.path(percentEncoded: false)]
        unzip.standardOutput = FileHandle.nullDevice; unzip.standardError = FileHandle.nullDevice; unzip.standardInput = FileHandle.nullDevice
        try unzip.run(); unzip.waitUntilExit()

        let root = folder.appending(path: "ppt")
        guard let show = xml(root.appending(path: "presentation.xml")) else { throw problem(L("lässt sich nicht öffnen"), url) }
        let targets = links(root.appending(path: "_rels/presentation.xml.rels"))
        let order = nodes(show, "//*[local-name()='sldId']").compactMap { node in node.attributes?.first { $0.name?.hasSuffix(":id") == true }?.stringValue }
        return order.compactMap { targets[$0]?.target }.map { target in
            let file = root.appending(path: target.hasPrefix("/ppt/") ? String(target.dropFirst(5)) : target)
            let notes = links(file.deletingLastPathComponent().appending(path: "_rels/\(file.lastPathComponent).rels")).values.first { $0.type.hasSuffix("/notesSlide") }
            let note = notes.map { text(in: root.appending(path: "notesSlides/\(($0.target as NSString).lastPathComponent)")) } ?? ""
            // Auf der Notizseite steht oft nur die Foliennummer.
            return text(in: file) + (note.contains(where: \.isLetter) ? "\nNotizen: \(note)" : "")
        }
    }
    private static func xml(_ file: URL) -> XMLDocument? {
        // Keine fremden Verweise nachladen, und nichts Riesiges öffnen.
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 20_000_000, let data = try? Data(contentsOf: file) else { return nil }
        return try? XMLDocument(data: data, options: .nodeLoadExternalEntitiesNever)
    }
    private static func nodes(_ node: XMLNode, _ path: String) -> [XMLElement] { ((try? node.nodes(forXPath: path)) ?? []).compactMap { $0 as? XMLElement } }
    private static func links(_ file: URL) -> [String: (type: String, target: String)] {
        guard let document = xml(file) else { return [:] }
        return Dictionary(nodes(document, "//*[local-name()='Relationship']").compactMap { link in
            guard let id = link.attribute(forName: "Id")?.stringValue, let target = link.attribute(forName: "Target")?.stringValue else { return nil }
            return (id, (link.attribute(forName: "Type")?.stringValue ?? "", target))
        }, uniquingKeysWith: { a, _ in a })
    }
    private static func text(in file: URL) -> String {
        guard let document = xml(file) else { return "" }
        return nodes(document, "//*[local-name()='p']").map { line in nodes(line, ".//*[local-name()='t']").compactMap(\.stringValue).joined() }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    // MARK: Fließtext

    /// Teilt langen Text an Absätzen in Stücke von etwa einer Seite.
    static func sections(_ text: String, size: Int = 2_500) -> [String] {
        var result: [String] = [], current = ""
        func flush() { if !current.isEmpty { result.append(current); current = "" } }
        for part in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            var part = Substring(part)
            while part.count > size { flush(); result.append(String(part.prefix(size))); part = part.dropFirst(size) }
            if current.count + part.count > size { flush() }
            current += (current.isEmpty ? "" : "\n") + part
        }
        flush()
        return result.filter { $0.contains { !$0.isWhitespace } }
    }
}

/// Sucht die passenden Seiten. Versteht zusammengesetzte Wörter, also „Elastizität“ auch in „Preiselastizität“.
struct ShelfSearch: Sendable {
    struct Page: Sendable { let file: Int, number: Int, length: Int; let words: [String: Int] }
    private let pages: [Page]
    private let holders: [String: Int]
    private let average: Double

    init(_ files: [(nr: Int, pages: [String])]) {
        pages = files.flatMap { file in file.pages.enumerated().map { i, text in
            let words = Self.words(text)
            return Page(file: file.nr, number: i + 1, length: words.count, words: words.reduce(into: [:]) { $0[$1, default: 0] += 1 })
        } }
        holders = pages.reduce(into: [:]) { all, page in for word in page.words.keys { all[word, default: 0] += 1 } }
        average = max(1, Double(pages.reduce(0) { $0 + $1.length }) / Double(max(1, pages.count)))
    }

    static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE"))
            .split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 && !stop.contains($0) }
    }
    private static let stop: Set<String> = Set("""
    aber alle allem allen aller alles als also auch auf aus bei bin bis bitte das dass dein deine dem den der des dich die dies diese dieser dieses dir doch dort durch ein eine einem einen einer eines \
    erklare erstelle etwas fur gibt habe haben hat hier ich ihr ihre immer ist jede kann karte karten kein keine konnen mach mache man mehr mein meine meinen mir mit muss nach nicht noch nur oder ohne \
    sehr sein seine sich sie sind soll sollen stapel uber und uns unter vom von vor war warum was weil welche welcher welches wenn wer werden wie wird wir wozu zeig zum zur zwischen \
    the and for are with that this from what how why you your about again all any can card cards check compare create deck decks does each explain give has have how into its make many \
    more most not only our out please should show some than them then there these they those tell was were when where which who will would write document documents file files
    """.split { $0.isWhitespace }.map(String.init))

    /// Die besten Seiten, die passendste zuerst. Seiten ohne Treffer fehlen.
    func best(for query: String) -> [(file: Int, number: Int)] {
        let count = Double(pages.count)
        var score = [Double](repeating: 0, count: pages.count)
        for term in Set(Self.words(query)) {
            // Gleiche Wörter zählen voll, verwandte weniger.
            var forms: [String: Double] = [:]
            if holders[term] != nil { forms[term] = 1 }
            if term.count >= 5 {
                let stem = String(term.prefix(max(5, term.count - 2)))
                for word in holders.keys where word != term && word.count >= 5 {
                    if word.contains(stem) { forms[word] = 0.6 } else if term.contains(word) { forms[word] = 0.4 }
                }
            }
            for (form, weight) in forms {
                let found = Double(holders[form] ?? 0), rarity = log(1 + (count - found + 0.5) / (found + 0.5))
                for (i, page) in pages.enumerated() {
                    guard let n = page.words[form].map(Double.init) else { continue }
                    score[i] += weight * rarity * n * 2.2 / (n + 1.2 * (0.25 + 0.75 * Double(page.length) / average))
                }
            }
        }
        return score.indices.filter { score[$0] > 0 }.sorted { (score[$0], -$0) > (score[$1], -$1) }.map { (pages[$0].file, pages[$0].number) }
    }
}
