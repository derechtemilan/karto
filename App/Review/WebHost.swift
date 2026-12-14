import AnkiCore
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Liefert die aktuelle Seite, Medien der Sammlung und MathJax. Kein Zugriff auf andere Dateien.
final class MediaScheme: NSObject, WKURLSchemeHandler {
    var page = ""
    let media: URL
    private static let mathjax = Bundle.karto.url(forResource: "mathjax", withExtension: "js", subdirectory: "Web").flatMap { try? Data(contentsOf: $0) }
    init(media: URL) { self.media = media }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        let name = url.path(percentEncoded: false).split(separator: "/").map(String.init)
        var data: Data?, type = "text/html; charset=utf-8"
        // Die Seite liegt ganz oben, damit Bilder mit bloßem Dateinamen gefunden werden.
        if name.isEmpty {
            data = Data(page.utf8)
        } else if name == ["__karto", "mathjax.js"] {
            type = "text/javascript"
            data = Self.mathjax
        } else if name.count == 1, let file = name.first, file != "..", !file.hasPrefix(".") {
            let path = media.appending(path: file)
            type = UTType(filenameExtension: path.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            data = try? Data(contentsOf: path)
        }
        // Anki kodiert ein % im Dateinamen nicht. Solche Adressen zerlegt URL nicht, der Name steht dann nur im Ganzen darin.
        if data == nil, let raw = url.absoluteString.range(of: "://[^/]*/", options: .regularExpression).map({ String(url.absoluteString[$0.upperBound...]) }) {
            for plain in [Self.decoded(raw), Self.decoded(Self.decoded(raw))] where data == nil && !plain.isEmpty && !plain.contains("/") && !plain.hasPrefix(".") {
                data = try? Data(contentsOf: media.appending(path: plain))
                if data != nil { type = UTType(filenameExtension: (plain as NSString).pathExtension)?.preferredMIMEType ?? "application/octet-stream" }
            }
        }
        let response = HTTPURLResponse(url: url, statusCode: data == nil ? 404 : 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": type, "Cache-Control": "no-store"])!
        task.didReceive(response)
        task.didReceive(data ?? Data())
        task.didFinish()
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
    private static func decoded(_ name: String) -> String {
        var bytes: [UInt8] = [], rest = Array(name.utf8)[...]
        while let byte = rest.popFirst() {
            if byte == UInt8(ascii: "%"), let value = UInt8(String(decoding: rest.prefix(2), as: UTF8.self), radix: 16), rest.count >= 2 { bytes.append(value); rest = rest.dropFirst(2) } else { bytes.append(byte) }
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}

@MainActor
final class CardWebController: NSObject, WKNavigationDelegate {
    let scheme: MediaScheme
    let web: WKWebView
    var onPlay: ((Bool, Int) -> Void)?
    /// Hintergrund der Karte, damit die Umgebung dieselbe Farbe annehmen kann.
    var onBackground: ((NSColor?) -> Void)?
    /// Höhe des Inhalts, für Karten im Chat.
    var onHeight: ((CGFloat) -> Void)?
    private var serial = 0
    private static let store = WKWebsiteDataStore.nonPersistent()

    // MARK: Vorrat

    /// Eine fertige Webansicht auf Vorrat. Die erste anzulegen dauert über eine Sekunde, weil dafür ein eigener Prozess startet.
    private static var spare: CardWebController?
    static func prepare(media: URL) {
        guard spare?.scheme.media != media else { return }
        let new = CardWebController(media: media); new.show("<!doctype html>"); spare = new
    }
    static func take(media: URL) -> CardWebController {
        guard let ready = spare, ready.scheme.media == media else { return CardWebController(media: media) }
        spare = nil
        return ready
    }
    /// Leert die Seite, damit Ton und Skripte der letzten Karte enden, und hebt sie auf.
    func giveBack() {
        onPlay = nil; onBackground = nil; onHeight = nil
        show("<!doctype html>")
        if Self.spare == nil { web.removeFromSuperview(); Self.spare = self }
    }

    init(media: URL, scrolls: Bool = true) {
        scheme = MediaScheme(media: media)
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(scheme, forURLScheme: "karto-card")
        config.websiteDataStore = Self.store
        config.mediaTypesRequiringUserActionForPlayback = []
        web = scrolls ? WKWebView(frame: .zero, configuration: config) : StillWebView(frame: .zero, configuration: config)
        super.init()
        web.setValue(false, forKey: "drawsBackground")
        web.navigationDelegate = self
    }

    func show(_ html: String) {
        guard html != scheme.page else { return }
        scheme.page = html
        serial += 1
        web.load(URLRequest(url: URL(string: "karto-card://card/?\(serial)")!))
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if onHeight != nil { Task { [weak self] in
            // Formeln und Bilder kommen etwas später dazu.
            for wait in [0.0, 0.25, 0.9] {
                try? await Task.sleep(for: .seconds(wait))
                if let height = try? await self?.web.evaluateJavaScript("document.body.getBoundingClientRect().height * .82") as? Double { self?.onHeight?(height) }
            }
        } }
        guard let onBackground else { return }
        let script = "[document.documentElement, document.body].map(e => getComputedStyle(e).backgroundColor).find(c => !/, 0\\)$|transparent/.test(c)) ?? ''"
        webView.evaluateJavaScript(script) { value, _ in
            let numbers = (value as? String ?? "").matches(of: /[\d.]+/).compactMap { Double($0.output) }
            onBackground(numbers.count >= 3 ? NSColor(srgbRed: numbers[0] / 255, green: numbers[1] / 255, blue: numbers[2] / 255, alpha: 1) : nil)
        }
    }
    func typedAnswer() async -> String? {
        try? await web.evaluateJavaScript("document.getElementById('typeans')?.value ?? ''") as? String
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        switch url.scheme {
        case "karto-card", "about": return .allow
        case "karto-play":
            onPlay?(url.host() == "q", Int(url.lastPathComponent) ?? 0)
            return .cancel
        case "https", "http":
            if action.targetFrame?.isMainFrame == false { return .allow }
            if action.navigationType == .linkActivated { NSWorkspace.shared.open(url) }
            return .cancel
        default: return .cancel
        }
    }
}

/// Gibt das Scrollen an den Chat weiter.
private final class StillWebView: WKWebView {
    override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
}

/// Karte in voller Gestaltung, so hoch wie ihr Inhalt.
struct CardSnippet: View {
    @Environment(Library.self) private var library
    let card: RenderedCard
    @State private var controller: CardWebController?
    @State private var height: CGFloat = 90
    private static let limit: CGFloat = 420
    var body: some View {
        Group { if let controller { CardWebView(controller: controller, html: CardRenderer.page(card, answer: true, typed: nil, library: library, compact: true)) } else { Color.clear } }
            .frame(height: min(height, Self.limit))
            .onAppear {
                let new = CardWebController(media: library.mediaFolder, scrolls: false)
                new.onHeight = { height = max(40, $0) }
                controller = new
            }
    }
}

struct CardWebView: NSViewRepresentable {
    let controller: CardWebController
    let html: String
    func makeNSView(context: Context) -> WKWebView { controller.web }
    func updateNSView(_ view: WKWebView, context: Context) { controller.show(html) }
}

/// Vorschau einer Karte mit beiden Seiten.
struct CardPreview: View {
    @Environment(Library.self) private var library
    let card: RenderedCard
    var answer = true
    @State private var controller: CardWebController?
    @State private var player = AudioPlayer()
    var body: some View {
        Group {
            if let controller {
                CardWebView(controller: controller, html: CardRenderer.page(card, answer: answer, typed: nil, library: library))
            } else { Color.clear }
        }
        .onAppear { if controller == nil { controller = .take(media: library.mediaFolder) } }
        .onChange(of: card, initial: true) { wire() }
        .onChange(of: controller == nil) { wire() }
        .onDisappear { player.stop(); controller?.giveBack(); controller = nil }
    }
    private func wire() {
        controller?.onPlay = { question, index in
            let tags = question ? card.questionAudio : card.answerAudio
            if let tag = tags[safe: index] { player.play([tag], media: library.mediaFolder) }
        }
    }
}
