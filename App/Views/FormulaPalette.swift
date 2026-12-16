import SwiftUI
import WebKit

/// Gesetzte Formeln zum Anklicken. Sie erscheint, wenn die Maus über dem Formelsymbol steht.
struct FormulaPalette: View {
    /// Formel und der Teil darin, der nach dem Einsetzen markiert ist.
    let insert: (String, String) -> Void
    var body: some View {
        FormulaWeb(insert: insert)
            .frame(width: 344, height: 304)
            .background(Theme.menu, in: .rect(cornerRadius: 14))
            .clipShape(.rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.1)))
            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }
}

private struct FormulaWeb: NSViewRepresentable {
    let insert: (String, String) -> Void
    func makeNSView(context: Context) -> WKWebView { FormulaBoard.shared.insert = insert; return FormulaBoard.shared.web }
    func updateNSView(_ view: WKWebView, context: Context) { FormulaBoard.shared.insert = insert }
}

/// Eine Seite für alle Editoren. Das Formelskript ist groß und soll nur einmal laden.
@MainActor
final class FormulaBoard: NSObject, WKScriptMessageHandler {
    static let shared = FormulaBoard()
    let web: WKWebView
    /// Nimmt dem Editor beim Klicken nicht den Fokus weg.
    private final class Quiet: WKWebView {
        override var acceptsFirstResponder: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
    var insert: ((String, String) -> Void)?

    static let shapes: [(tex: String, slot: String)] = [
        (#"\frac{a}{b}"#, "a"), (#"x^{2}"#, "x"), (#"x_{i}"#, "x"), (#"\sqrt{x}"#, "x"), (#"\sqrt[n]{x}"#, "x"), (#"\bar{x}"#, "x"),
        (#"\sum_{i=1}^{n}"#, "i=1"), (#"\int_{a}^{b}"#, "a"), (#"\lim_{x \to 0}"#, "x"), (#"\frac{\partial f}{\partial x}"#, "f"), (#"\binom{n}{k}"#, "n"), (#"\begin{pmatrix} a & b \\ c & d \end{pmatrix}"#, "a"),
    ]
    static let signs = [#"\cdot"#, #"\times"#, #"\pm"#, #"\neq"#, #"\approx"#, #"\leq"#, #"\geq"#, #"\infty"#, #"\in"#, #"\partial"#, #"\to"#, #"\Rightarrow"#, #"\forall"#, #"\exists"#, #"\cup"#, #"\cap"#]
    static let greek = [#"\alpha"#, #"\beta"#, #"\gamma"#, #"\delta"#, #"\varepsilon"#, #"\theta"#, #"\lambda"#, #"\mu"#, #"\pi"#, #"\rho"#, #"\sigma"#, #"\varphi"#, #"\omega"#, #"\Delta"#, #"\Sigma"#, #"\Omega"#]

    private override init() {
        // Nur für das Formelskript. Medien braucht die Palette keine.
        let scheme = MediaScheme(media: FileManager.default.temporaryDirectory.appending(path: "karto-keine-medien"))
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(scheme, forURLScheme: "karto-formel")
        config.websiteDataStore = .nonPersistent()
        web = Quiet(frame: .init(x: 0, y: 0, width: 344, height: 304), configuration: config)
        super.init()
        config.userContentController.add(self, name: "formel")
        web.setValue(false, forKey: "drawsBackground")
        scheme.page = Self.page
        web.load(URLRequest(url: URL(string: "karto-formel://palette/")!))
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let picked = message.body as? [String], picked.count == 2 else { return }
        insert?(picked[0], picked[1])
    }

    private static func escaped(_ text: String) -> String { text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;") }
    private static func buttons(_ items: [(tex: String, slot: String)]) -> String {
        items.map { #"<button type="button" data-tex="\#(escaped($0.tex))" data-slot="\#($0.slot)" title="\#(escaped($0.tex))">\(\#(escaped($0.tex))\)</button>"# }.joined()
    }
    private static var page: String {
        """
        <!doctype html><html lang="\(Language.current)"><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'self' 'unsafe-inline'">
        <style>
        :root{color-scheme:light dark} *{cursor:default}
        body{margin:0;padding:10px 10px 8px;font:12px -apple-system;color:CanvasText;background:transparent;-webkit-user-select:none;overflow:hidden;visibility:hidden} body.ready{visibility:visible}
        h2{font-size:11.5px;font-weight:500;opacity:.55;margin:8px 6px 4px} h2:first-child{margin-top:0}
        div{display:grid;gap:2px} .shapes{grid-template-columns:repeat(6,1fr)} .signs{grid-template-columns:repeat(8,1fr)}
        button{appearance:none;border:0;background:transparent;color:inherit;border-radius:8px;height:30px;padding:0;font-size:14px;display:flex;align-items:center;justify-content:center;overflow:hidden}
        .shapes button{height:46px;font-size:13px}
        button:hover{background:color-mix(in srgb,CanvasText 9%,transparent)} button:active{background:color-mix(in srgb,CanvasText 16%,transparent)}
        mjx-container{pointer-events:none;margin:0!important}
        </style>
        <script>window.MathJax={tex:{inlineMath:[['\\\\(','\\\\)']]},svg:{fontCache:'local'},options:{enableMenu:false},
        startup:{pageReady:()=>MathJax.startup.defaultPageReady().finally(()=>document.body.classList.add('ready'))}};</script>
        <script src="/__karto/mathjax.js" async></script></head><body>
        <h2>\(L("Bausteine"))</h2><div class="shapes">\(buttons(shapes))</div>
        <h2>\(L("Zeichen"))</h2><div class="signs">\(buttons(signs.map { ($0, "") }))</div>
        <h2>\(L("Griechisch"))</h2><div class="signs">\(buttons(greek.map { ($0, "") }))</div>
        <script>const pick=b=>webkit.messageHandlers.formel.postMessage([b.dataset.tex,b.dataset.slot]);
        // Schon beim Drücken: Ein Klick zählt sonst nur, wenn die Maus dabei ganz still steht.
        document.addEventListener('mousedown',e=>{e.preventDefault();const b=e.button===0&&e.target.closest('button');if(b)pick(b)});
        // Tastatur und Bedienungshilfen lösen nur einen Klick ohne Maus aus.
        document.addEventListener('click',e=>{const b=e.detail===0&&e.target.closest('button');if(b)pick(b)});</script>
        </body></html>
        """
    }
}
