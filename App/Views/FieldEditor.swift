import AppKit
import SwiftUI
import WebKit

/// Formatierter Editor für alle Felder einer Notiz. Das HTML der Felder bleibt Anki-kompatibel.
@MainActor
final class FieldEditorController: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let web: WKWebView
    private let scheme: MediaScheme
    private let library: Library
    var onChange: (([String]) -> Void)?
    private var loadedKey = ""
    private var nonce = UUID().uuidString

    init(library: Library) {
        self.library = library
        scheme = MediaScheme(media: library.mediaFolder)
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(scheme, forURLScheme: "karto-edit")
        config.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: .zero, configuration: config)
        super.init()
        config.userContentController.add(WeakHandler(self), name: "karto")
        web.setValue(false, forKey: "drawsBackground")
        web.navigationDelegate = self
    }

    func load(names: [String], values: [String], key: String) {
        guard key != loadedKey else { return }
        loadedKey = key
        nonce = UUID().uuidString
        let data = (try? JSONSerialization.data(withJSONObject: ["names": names, "values": values])) ?? Data()
        let json = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "</", with: "<\\/")
        scheme.page = """
        <!doctype html><html lang="de"><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'self' data:; img-src * data:; style-src 'unsafe-inline'; script-src 'nonce-\(nonce)'; connect-src 'none'">
        <style>\(Self.css)</style></head><body><script nonce="\(nonce)">const data=\(json);\(Self.js)</script></body></html>
        """
        web.load(URLRequest(url: URL(string: "karto-edit://editor/__page/\(UUID().uuidString)")!))
    }

    func command(_ name: String, _ value: String = "") {
        let literal = String(decoding: (try? JSONEncoder().encode([name, value])) ?? Data(), as: UTF8.self)
        web.evaluateJavaScript("run(...\(literal))")
        web.window?.makeFirstResponder(web)
    }

    func insertMedia() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .audio, .movie]
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url),
              let name = library.addMedia(data, name: url.lastPathComponent) else { return }
        insert(media: name)
    }
    private func insert(media name: String) {
        let image = ["png", "jpg", "jpeg", "gif", "webp", "svg", "heic", "tiff", "avif"].contains((name as NSString).pathExtension.lowercased())
        command("insertHTML", image ? "<img src=\"\(name)\">" : "[sound:\(name)]")
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any] else { return }
        if let fields = body["fields"] as? [String] { onChange?(fields) }
        if let base64 = body["image"] as? String, let data = Data(base64Encoded: base64) {
            let ext = body["ext"] as? String ?? "png"
            if let name = library.addMedia(data, name: "karto-\(Int(Date.now.timeIntervalSince1970 * 1000)).\(ext)") { insert(media: name) }
        }
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        action.request.url?.scheme == "karto-edit" ? .allow : .cancel
    }

    private final class WeakHandler: NSObject, WKScriptMessageHandler {
        weak var target: FieldEditorController?
        init(_ target: FieldEditorController) { self.target = target }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { target?.userContentController(c, didReceive: m) }
    }

    private static let css = """
    :root{color-scheme:light dark;--line:#e3e6e6;--face:#fff;--accent:#1f7a5c}
    @media (prefers-color-scheme:dark){:root{--line:#303536;--face:#202324;--accent:#4db58f}}
    body{margin:0;padding:2px 24px 8px;font:15px/1.5 -apple-system;background:transparent;color:CanvasText;cursor:default}
    label{display:block;font-size:12px;font-weight:600;margin:14px 0 6px;opacity:.62}
    label:first-of-type{margin-top:0}
    .f{min-height:24px;max-height:280px;overflow:auto;padding:9px 12px;border-radius:9px;border:1px solid var(--line);background:var(--face);outline:none;cursor:text}
    .f:focus{border-color:var(--accent);box-shadow:0 0 0 3px color-mix(in srgb,var(--accent) 18%,transparent)}
    img{max-width:100%;max-height:200px;border-radius:4px}
    """
    private static let js = """
    let last=null;const post=m=>webkit.messageHandlers.karto.postMessage(m);const els=[];
    const send=()=>post({fields:els.map(e=>{const h=e.innerHTML;return h==='<br>'?'':h})});
    data.names.forEach((n,i)=>{const l=document.createElement('label');l.textContent=n;l.id='l'+i;const d=document.createElement('div');
      d.className='f';d.contentEditable='true';d.setAttribute('role','textbox');d.setAttribute('aria-multiline','true');d.setAttribute('aria-labelledby','l'+i);
      d.innerHTML=data.values[i]||'';d.addEventListener('input',send);d.addEventListener('focus',()=>last=d);
      d.addEventListener('keydown',e=>{if(e.key==='Tab'){e.preventDefault();els[(i+(e.shiftKey?-1:1)+els.length)%els.length].focus()}});
      d.addEventListener('paste',e=>{e.preventDefault();const f=[...e.clipboardData.files].find(f=>f.type.startsWith('image/'));
        if(f){const r=new FileReader();r.onload=()=>post({image:r.result.split(',')[1],ext:f.type.split('/')[1].replace('jpeg','jpg').replace('svg+xml','svg')});r.readAsDataURL(f)}
        else document.execCommand('insertText',false,e.clipboardData.getData('text/plain'))});
      els.push(d);document.body.append(l,d)});
    document.execCommand('defaultParagraphSeparator',false,'div');
    setTimeout(()=>els[0]?.focus(),60);
    function run(name,value){if(!last)last=els[0];if(document.activeElement!==last)last.focus();
      if(name==='cloze'){const all=els.map(e=>e.textContent).join(' ');const used=[...all.matchAll(/\\{\\{c(\\d+)::/g)].map(m=>+m[1]);
        const n=value==='same'?Math.max(1,...used):Math.max(0,...used)+1;const sel=getSelection().toString();
        document.execCommand('insertText',false,`{{c${n}::${sel}}}`);
        if(!sel){const s=getSelection();for(let i=0;i<2;i++)s.modify('move','backward','character')}}
      else if(name==='math'){const s=getSelection().toString();document.execCommand('insertText',false,`\\\\(${s}\\\\)`)}
      else document.execCommand(name,false,value||null);send()}
    """
}

struct FieldEditor: NSViewRepresentable {
    let controller: FieldEditorController
    func makeNSView(context: Context) -> WKWebView { controller.web }
    func updateNSView(_ view: WKWebView, context: Context) {}
}

struct FormatBar: View {
    let controller: FieldEditorController
    var cloze = false
    var body: some View {
        HStack(spacing: 2) {
            tool("bold", "Fett", "b") { controller.command("bold") }
            tool("italic", "Kursiv", "i") { controller.command("italic") }
            tool("underline", "Unterstrichen", "u") { controller.command("underline") }
            tool("list.bullet", "Liste") { controller.command("insertUnorderedList") }
            tool("function", "Formel", "m") { controller.command("math") }
            tool("paperclip", "Bild oder Ton") { controller.insertMedia() }
            if cloze {
                Button { controller.command("cloze") } label: { Icon(.cloze, size: 16).frame(width: 30, height: 28).contentShape(.rect) }
                    .keyboardShortcut("c", modifiers: [.command, .shift]).help("Lücke").accessibilityLabel("Lücke")
            }
        }
        .buttonStyle(.plain)
    }
    private func tool(_ symbol: String, _ name: String, _ key: KeyEquivalent? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 30, height: 28).contentShape(.rect) }
            .keyboardShortcut(key.map { KeyboardShortcut($0) })
            .help(name).accessibilityLabel(name)
    }
}
