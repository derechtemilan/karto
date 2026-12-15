import AnkiCore
import SwiftUI
import UniformTypeIdentifiers
import WebKit

#if os(macOS)
typealias NativeColor = NSColor
#else
typealias NativeColor = UIColor
#endif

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

/// Hält den Controller nur schwach, sonst bliebe er über die Webansicht für immer bestehen.
private final class ReadySignal: NSObject, WKScriptMessageHandler {
    weak var controller: CardWebController?
    init(_ controller: CardWebController) { self.controller = controller }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated { self.controller?.ready() }
    }
}

@MainActor
final class CardWebController: NSObject, WKNavigationDelegate {
    let scheme: MediaScheme
    let web: WKWebView
    var onPlay: ((Bool, Int) -> Void)?
    /// Hintergrund der Karte, damit die Umgebung dieselbe Farbe annehmen kann.
    var onBackground: ((NativeColor?) -> Void)?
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
    #if os(iOS)
    var onTap: (() -> Void)?
    fileprivate var insets: [CGFloat] = []
    /// Bild der vorigen Karte. Liegt über der Webansicht, bis die neue Karte fertig gesetzt ist.
    private var cover: UIView?
    #endif

    init(media: URL, scrolls: Bool = true) {
        scheme = MediaScheme(media: media)
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(scheme, forURLScheme: "karto-card")
        config.websiteDataStore = Self.store
        config.mediaTypesRequiringUserActionForPlayback = []
        #if os(macOS)
        web = scrolls ? WKWebView(frame: .zero, configuration: config) : StillWebView(frame: .zero, configuration: config)
        super.init()
        web.setValue(false, forKey: "drawsBackground")
        #else
        config.allowsInlineMediaPlayback = true
        web = WKWebView(frame: .zero, configuration: config)
        super.init()
        web.isOpaque = false; web.backgroundColor = .clear; web.scrollView.backgroundColor = .clear
        // Die Abstände zu den schwebenden Leisten stehen im Stil der Seite.
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.isScrollEnabled = scrolls
        web.scrollView.showsVerticalScrollIndicator = false; web.scrollView.showsHorizontalScrollIndicator = false
        web.allowsLinkPreview = false
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.delegate = self
        web.addGestureRecognizer(tap)
        #endif
        web.navigationDelegate = self
        config.userContentController.add(ReadySignal(self), name: "kartoReady")
    }

    func show(_ html: String) {
        guard html != scheme.page else { return }
        #if os(iOS)
        hold()
        #endif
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
            onBackground(numbers.count >= 3 ? Self.color(numbers.map { $0 / 255 }) : nil)
        }
    }
    private static func color(_ rgb: [Double]) -> NativeColor {
        #if os(macOS)
        NSColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
        #else
        UIColor(red: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
        #endif
    }
    /// Die Seite meldet sich, sobald Formeln gesetzt sind und nichts mehr springt.
    fileprivate func ready() {
        #if os(iOS)
        reveal()
        #endif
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
            if action.navigationType == .linkActivated { Self.open(url) }
            return .cancel
        default: return .cancel
        }
    }
}

private extension CardWebController {
    static func open(_ url: URL) {
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #else
        UIApplication.shared.open(url)
        #endif
    }
}

#if os(macOS)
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

#endif

#if os(macOS)
struct CardWebView: NSViewRepresentable {
    let controller: CardWebController
    let html: String
    func makeNSView(context: Context) -> WKWebView { controller.web }
    func updateNSView(_ view: WKWebView, context: Context) { controller.show(html) }
}
#else
struct CardWebView: UIViewRepresentable {
    let controller: CardWebController
    let html: String
    // Ein eigener Rahmen, weil SwiftUI die Ansicht beim Übergang neu anlegen kann. Die Webansicht zieht dann mit um.
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ view: UIView, context: Context) {
        let web = controller.web
        if web.superview !== view {
            view.subviews.forEach { $0.removeFromSuperview() }
            web.frame = view.bounds; web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(web)
        }
        controller.show(html)
    }
}

extension UIColor {
    /// Helle Karten brauchen dunkle Bedienelemente und umgekehrt, egal welches Aussehen die App hat.
    var scheme: ColorScheme {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: nil)
        return 0.299 * r + 0.587 * g + 0.114 * b > 0.55 ? .light : .dark
    }
}

extension CardWebController: UIGestureRecognizerDelegate {
    private static var warm: CardWebController?
    /// Startet WebKit im Voraus und lädt das Formelskript einmal, damit schon die erste Karte sofort fertig ist.
    static func warmUp(media: URL) {
        guard warm == nil else { return }
        warm = CardWebController(media: media)
        warm?.show(#"<!doctype html><title></title><script src="/__karto/mathjax.js" async></script>"#)
    }

    /// Hält die gezeigte Karte als Bild fest, solange die nächste lädt. So gibt es weder leeren Grund noch springende Formeln.
    fileprivate func hold() {
        guard cover == nil, !scheme.page.isEmpty, web.window != nil, let host = web.superview,
              let still = web.snapshotView(afterScreenUpdates: false) else { return }
        still.frame = web.frame
        // Tippen geht durch das Bild hindurch an die Karte.
        still.isUserInteractionEnabled = false
        host.addSubview(still)
        cover = still
        // Falls die Seite sich nie meldet, etwa bei kaputten Vorlagen.
        Task { [weak self, weak still] in
            try? await Task.sleep(for: .seconds(2))
            if let self, let still, self.cover === still { self.reveal() }
        }
    }
    fileprivate func reveal() {
        guard let still = cover else { return }
        cover = nil
        UIView.animate(withDuration: 0.12, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) { still.alpha = 0 } completion: { _ in still.removeFromSuperview() }
    }

    /// Platz für schwebende Leisten. Die Karte läuft darunter durch, ihr Inhalt beginnt erst danach.
    func inset(top: CGFloat, bottom: CGFloat) {
        guard insets != [top, bottom] else { return }
        insets = [top, bottom]
        let script = "(s=>{s.setProperty('--top','\(top)px');s.setProperty('--bottom','\(bottom)px')})(document.documentElement.style)"
        let scripts = web.configuration.userContentController
        scripts.removeAllUserScripts()
        scripts.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web.evaluateJavaScript(script)
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    /// Ein Tippen gilt der Karte, außer es trifft etwas Bedienbares darauf.
    @objc func tapped(_ tap: UITapGestureRecognizer) {
        guard let onTap else { return }
        let point = tap.location(in: web), zoom = web.scrollView.zoomScale
        let script = "!!document.elementFromPoint(\(point.x / zoom),\(point.y / zoom))?.closest('a,button,input,textarea,select,audio,video,summary,label,[onclick],[role=button],[contenteditable]')"
        web.evaluateJavaScript(script) { hit, _ in if hit as? Bool != true { onTap() } }
    }
}
#endif

/// Vorschau einer Karte mit beiden Seiten.
struct CardPreview: View {
    @Environment(Library.self) private var library
    let card: RenderedCard
    var answer = true
    #if os(iOS)
    /// Platz für Leisten, unter denen die Karte durchläuft.
    var insets: [CGFloat] = [0, 0]
    var onBackground: ((NativeColor?) -> Void)?
    #endif
    @State private var controller: CardWebController?
    @State private var player = AudioPlayer()
    var body: some View {
        Group {
            if let controller {
                CardWebView(controller: controller, html: CardRenderer.page(card, answer: answer, typed: nil, library: library))
            } else { Color.clear }
        }
        #if os(macOS)
        .onAppear { if controller == nil { controller = .take(media: library.mediaFolder) } }
        .onChange(of: card, initial: true) { wire() }
        .onChange(of: controller == nil) { wire() }
        .onDisappear { player.stop(); controller?.giveBack(); controller = nil }
        #else
        .onAppear {
            // Kommt beim Wechsel zur fertigen Ansicht ein zweites Mal. Die Seite muss in der gezeigten bleiben.
            if controller == nil { controller = CardWebController(media: library.mediaFolder) }
        }
        .onChange(of: card, initial: true) { wire() }
        .onChange(of: controller == nil) { wire() }
        .onDisappear { player.stop() }
        .onChange(of: insets) { wire() }
        #endif
    }
    private func wire() {
        #if os(iOS)
        controller?.inset(top: insets[0], bottom: insets[1])
        controller?.onBackground = onBackground
        #endif
        controller?.onPlay = { question, index in
            let tags = question ? card.questionAudio : card.answerAudio
            if let tag = tags[safe: index] { player.play([tag], media: library.mediaFolder) }
        }
    }
}
