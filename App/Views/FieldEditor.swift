import AppKit
import SwiftUI
import WebKit

/// Zustand des nativen Popovers für eine angeklickte Lücke.
struct ActiveCloze: Equatable {
    let id: String
    var number: Int
    var hint: String
    /// Karten der anderen Lücken, jeweils mit einer Lücke als Beispiel.
    var others: [Other]
    /// Nummer für eine eigene Karte.
    var own: Int
    /// Wird allein abgefragt.
    var alone: Bool { !others.contains { $0.number == number } }
    struct Other: Equatable { let number: Int; let text: String }
    var rect: CGRect
}

/// WKWebView mit Drag-and-Drop für Bilder, Ton und Video aus Finder, Schreibtisch oder anderen Apps.
final class EditorWebView: WKWebView {
    var onDropHighlight: ((CGPoint?) -> Void)?
    var onDropMedia: ((CGPoint, [(Data, String)]) -> Void)?

    private static let mediaExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "svg", "heic", "tiff", "tif", "bmp", "avif",
        "mp3", "m4a", "wav", "ogg", "flac", "mp4", "mov", "webm",
    ]

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        registerForDraggedTypes([.fileURL, .png, .tiff])
    }
    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    private func cssPoint(_ sender: NSDraggingInfo) -> CGPoint {
        let p = convert(sender.draggingLocation, from: nil)
        return CGPoint(x: p.x, y: isFlipped ? p.y : bounds.height - p.y)
    }

    private func mediaURLs(from pb: NSPasteboard) -> [URL] {
        let urls = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        return urls.filter { Self.mediaExtensions.contains($0.pathExtension.lowercased()) }
    }

    private func hasMedia(in pb: NSPasteboard) -> Bool {
        if !mediaURLs(from: pb).isEmpty { return true }
        return pb.availableType(from: [.png, .tiff]) != nil
    }

    private func extractMedia(from pb: NSPasteboard) -> [(Data, String)] {
        let urls = mediaURLs(from: pb)
        if !urls.isEmpty {
            return urls.compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return (data, url.lastPathComponent)
            }
        }
        let stamp = Int(Date.now.timeIntervalSince1970 * 1000)
        if let png = pb.data(forType: .png) { return [(png, "karto-\(stamp).png")] }
        if let tiff = pb.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            return [(png, "karto-\(stamp).png")]
        }
        return []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard hasMedia(in: sender.draggingPasteboard) else { return super.draggingEntered(sender) }
        onDropHighlight?(cssPoint(sender))
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard hasMedia(in: sender.draggingPasteboard) else { return super.draggingUpdated(sender) }
        onDropHighlight?(cssPoint(sender))
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDropHighlight?(nil)
        super.draggingExited(sender)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onDropHighlight?(nil)
        super.draggingEnded(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        hasMedia(in: sender.draggingPasteboard) ? true : super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDropHighlight?(nil)
        guard hasMedia(in: sender.draggingPasteboard) else { return super.performDragOperation(sender) }
        let items = extractMedia(from: sender.draggingPasteboard)
        guard !items.isEmpty else { return false }
        onDropMedia?(cssPoint(sender), items)
        return true
    }
}

/// Formatierter Editor für alle Felder einer Notiz. Das HTML der Felder bleibt Anki-kompatibel.
@MainActor @Observable
final class FieldEditorController: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    @ObservationIgnored let web: EditorWebView
    @ObservationIgnored private let scheme: MediaScheme
    @ObservationIgnored private let library: Library
    @ObservationIgnored var onChange: (([String]) -> Void)?
    /// Wird ausgelöst, wenn der Nutzer bei einem normalen Typ eine Lücke anlegt und die Ansicht auf „Lückentext“ wechseln kann.
    @ObservationIgnored var onRequestCloze: (() -> Void)?
    @ObservationIgnored private var loadedKey = ""
    @ObservationIgnored private var nonce = UUID().uuidString
    var activeCloze: ActiveCloze?
    private(set) var pictureSelected = false
    /// Karte der zuletzt angelegten oder angeklickten Lücke. Die Vorschau zeigt sie dann.
    private(set) var focusedCard: FocusedCard?
    struct FocusedCard: Equatable { let number: Int; let turn: Int }
    private func focus(card: Int) { focusedCard = .init(number: card, turn: (focusedCard?.turn ?? 0) + 1) }
    /// Eine Leiste ist offen. Esc schließt dann sie und nicht die Seite.
    var busy: Bool { activeCloze != nil || pictureSelected }
    /// Formelpalette. Sie bleibt offen, solange die Maus über dem Symbol oder der Palette steht.
    private(set) var showsFormulas = false
    @ObservationIgnored private var formulaHover: Set<String> = []
    @ObservationIgnored private var formulaTask: Task<Void, Never>?
    func hoverFormulas(_ part: String, _ inside: Bool) {
        if inside { formulaHover.insert(part) } else { formulaHover.remove(part) }
        formulaTask?.cancel()
        formulaTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(inside ? 120 : 320))
            guard !Task.isCancelled, let self else { return }
            let open = !self.formulaHover.isEmpty
            if open { Tips.shared.clear() }
            if open != self.showsFormulas { self.showsFormulas = open }
        }
    }
    func insertFormula(_ tex: String, slot: String) {
        let args = String(decoding: (try? JSONEncoder().encode([tex, slot])) ?? Data(), as: UTF8.self)
        // Erst der Fokus: Ohne ihn setzt WebKit nichts ein.
        web.window?.makeFirstResponder(web)
        web.evaluateJavaScript("insertFormula(...\(args))")
    }
    /// Die Webansicht setzt den Mauszeiger auch unter einer Leiste der App. Deshalb erfährt sie, welcher gelten soll.
    func cursor(_ name: String?) {
        web.evaluateJavaScript("document.documentElement.dataset.cur='\(name ?? "")';0")
    }

    @ObservationIgnored let large: Bool
    init(library: Library, large: Bool = false) {
        self.library = library; self.large = large
        scheme = MediaScheme(media: library.mediaFolder)
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(scheme, forURLScheme: "karto-edit")
        config.websiteDataStore = .nonPersistent()
        web = EditorWebView(frame: .zero, configuration: config)
        super.init()
        config.userContentController.add(WeakHandler(self), name: "karto")
        web.setValue(false, forKey: "drawsBackground")
        web.navigationDelegate = self
        web.onDropHighlight = { [weak self] point in
            guard let self else { return }
            if let point { self.web.evaluateJavaScript("dropHover(\(point.x),\(point.y))") }
            else { self.web.evaluateJavaScript("dropHover(-1,-1)") }
        }
        web.onDropMedia = { [weak self] point, items in
            self?.handleDrop(at: point, items: items)
        }
    }

    func load(names: [String], values: [String], key: String, cloze: Bool = false, canSwitchToCloze: Bool = false) {
        guard key != loadedKey else { return }
        loadedKey = key
        activeCloze = nil; pictureSelected = false
        nonce = UUID().uuidString
        let payload: [String: Any] = [
            "names": names,
            "values": values,
            "cloze": cloze,
            "canCloze": cloze || canSwitchToCloze,
            "fresh": large,
            "ui": [
                "placeholder": L("Text eingeben und ein Wort markieren, um eine Lücke zu erstellen …"),
                "cloze": L("Lücke"),
                "same": L("Zusammen mit „\("§")“"),
                "small": L("Klein"), "medium": L("Mittel"), "big": L("Groß"), "original": L("Original"),
                "removePicture": L("Bild entfernen"), "above": L("Über den Text"), "below": L("Unter den Text"),
                "reverseHint": L("Erstellt zusätzlich eine zweite Karte andersherum"),
            ],
        ]
        let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data()
        let json = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "</", with: "<\\/")
        scheme.page = """
        <!doctype html><html lang="\(Language.current)"><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'self' data:; img-src * data:; style-src 'unsafe-inline'; script-src 'nonce-\(nonce)'; connect-src 'none'">
        <style>\(Self.css)\(large ? Self.largeCSS : "")</style></head><body><script nonce="\(nonce)">const data=\(json);\(Self.js)</script></body></html>
        """
        web.load(URLRequest(url: URL(string: "karto-edit://editor/?\(UUID().uuidString)")!))
    }

    func command(_ name: String, _ value: String = "") {
        let literal = String(decoding: (try? JSONEncoder().encode([name, value])) ?? Data(), as: UTF8.self)
        web.window?.makeFirstResponder(web)
        web.evaluateJavaScript("run(...\(literal))")
    }

    func updateClozeNumber(_ id: String, to number: Int) {
        let args = String(decoding: (try? JSONEncoder().encode([id, String(number)])) ?? Data(), as: UTF8.self)
        web.evaluateJavaScript("setClozeNum(...\(args))")
    }

    func updateClozeHint(_ id: String, to hint: String) {
        if activeCloze?.id == id { activeCloze?.hint = hint }
        let args = String(decoding: (try? JSONEncoder().encode([id, hint])) ?? Data(), as: UTF8.self)
        web.evaluateJavaScript("setClozeHint(...\(args))")
    }

    func removeCloze(_ id: String) {
        activeCloze = nil
        let arg = String(decoding: (try? JSONEncoder().encode(id)) ?? Data(), as: UTF8.self)
        web.evaluateJavaScript("removeCloze(\(arg))")
        web.window?.makeFirstResponder(web)
    }

    func closeClozePopover(refocus: Bool = false) {
        activeCloze = nil
        web.evaluateJavaScript("clearActiveCloze()")
        if refocus { web.window?.makeFirstResponder(web) }
    }

    func insertMedia() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .audio, .movie]
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url),
              let name = library.addMedia(data, name: url.lastPathComponent) else { return }
        insert(media: name)
    }

    private func mediaHTML(_ name: String) -> String {
        let image = ["png", "jpg", "jpeg", "gif", "webp", "svg", "heic", "tiff", "tif", "bmp", "avif"].contains((name as NSString).pathExtension.lowercased())
        return image ? "<img src=\"\(name)\">" : "[sound:\(name)]"
    }

    private func insert(media name: String) {
        command("insertHTML", mediaHTML(name))
    }

    private func handleDrop(at point: CGPoint, items: [(Data, String)]) {
        let html = items.compactMap { data, name in
            library.addMedia(data, name: name).map(mediaHTML)
        }.joined(separator: " ")
        guard !html.isEmpty else { return }
        let literal = String(decoding: (try? JSONEncoder().encode(html)) ?? Data(), as: UTF8.self)
        web.evaluateJavaScript("dropInsert(\(point.x),\(point.y),\(literal))")
        web.window?.makeFirstResponder(web)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any] else { return }
        if let fields = body["fields"] as? [String] { onChange?(fields) }
        if body["switchCloze"] as? Bool == true { onRequestCloze?() }
        if body["clozeClose"] as? Bool == true { activeCloze = nil }
        if let card = body["gapCard"] as? Int { focus(card: card) }
        if let picked = body["picture"] as? Bool { pictureSelected = picked }
        if let pop = body["clozePop"] as? [String: Any],
           let id = pop["id"] as? String,
           let number = pop["number"] as? Int,
           let hint = pop["hint"] as? String,
           let others = pop["others"] as? [[String: Any]],
           let own = pop["own"] as? Int,
           let x = pop["x"] as? Double, let y = pop["y"] as? Double,
           let w = pop["w"] as? Double, let h = pop["h"] as? Double {
            focus(card: number)
            activeCloze = ActiveCloze(id: id, number: number, hint: hint, others: others.compactMap { item in (item["n"] as? Int).map { .init(number: $0, text: item["text"] as? String ?? "") } }, own: own, rect: CGRect(x: x, y: y, width: w, height: h))
        }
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
    :root{
      color-scheme:light dark;--line:#e6e6e6;--face:#fff;--pop:#fff;--pop-line:rgba(0,0,0,.1);
      --accent:#009a57;
      --mark:rgba(0,154,87,.13);--ink:#00824a;
    }
    @media (prefers-color-scheme:dark){
      :root{
        --line:#2f2f2f;--face:#252525;--pop:#2d2d2d;--pop-line:rgba(255,255,255,.12);
        --accent:#00b36b;
        --mark:rgba(0,179,107,.22);--ink:#34d399;
      }
    }
    body{margin:0;padding:2px 24px 8px;font:15px/1.55 -apple-system;background:transparent;color:CanvasText;cursor:default}
    label{display:block;font-size:12px;font-weight:600;margin:14px 0 6px;opacity:.62}
    label:first-of-type{margin-top:0}
    .f{position:relative;min-height:24px;max-height:280px;overflow:auto;padding:9px 12px;border-radius:9px;border:1px solid var(--line);background:var(--face);outline:none;cursor:text;transition:border-color .12s,background .12s}
    .f:focus{border-color:color-mix(in srgb,CanvasText 32%,transparent)}
    .f.drop{border-color:var(--accent);background:color-mix(in srgb,var(--accent) 5%,var(--face))}
    .f[data-ph]:empty::before{content:attr(data-ph);opacity:.38;pointer-events:none}
    .ftoggle{display:flex;align-items:center;justify-content:space-between;gap:12px;margin-top:14px;padding:10px 14px;border-radius:11px;border:1px solid var(--line);background:var(--face);cursor:pointer;user-select:none}
    .ftoggle span{font-size:13.5px;font-weight:500}
    .ftoggle small{display:block;font-size:11.5px;font-weight:400;opacity:.55;margin-top:1px}
    .sw{position:relative;width:34px;height:20px;border-radius:99px;border:0;padding:0;background:color-mix(in srgb,CanvasText 16%,transparent);cursor:pointer;transition:background .15s;flex-shrink:0}
    .sw::after{content:"";position:absolute;top:2px;left:2px;width:16px;height:16px;border-radius:50%;background:#fff;box-shadow:0 1px 3px rgba(0,0,0,.22);transition:transform .15s}
    .sw[aria-checked="true"]{background:var(--accent)}
    .sw[aria-checked="true"]::after{transform:translateX(14px)}
    img{max-width:100%;height:auto;border-radius:6px;vertical-align:middle}
    .f img{cursor:pointer;-webkit-user-drag:none}
    .f img::selection{background:transparent}
    .f img:not([width]):not([style*="width"]){max-height:200px}

    /* Lücken sehen aus wie mit dem Textmarker markiert. Eine Nummer steht nur da, wenn mehrere Karten entstehen. */
    .clz{
      padding:1px 3px 2px;border-radius:4px;background:var(--mark);
      -webkit-box-decoration-break:clone;box-decoration-break:clone;
      cursor:pointer;transition:background .12s;
    }
    .clz:hover{background:color-mix(in srgb,var(--accent) 26%,transparent)}
    .clz.same{box-shadow:0 0 0 1px color-mix(in srgb,var(--accent) 45%,transparent)}
    .clz.active{background:color-mix(in srgb,var(--accent) 30%,transparent);box-shadow:0 0 0 1.5px var(--accent)}
    .clz[data-h]:not([data-h=""]){text-decoration:underline dotted var(--ink);text-underline-offset:3px}
    .multi .clz::after{
      content:attr(data-c);margin-left:2px;display:inline-block;text-decoration:none;
      color:var(--ink);font:600 .64em/0 -apple-system;vertical-align:.5em;font-variant-numeric:tabular-nums;
    }

    /* Schwebende Leisten über markiertem Text und über einem Bild */
    /* Über einer Leiste der App bestimmt sie den Mauszeiger, sonst setzt ihn die Seite darunter. */
    html[data-cur="default"] *{cursor:default!important} html[data-cur="text"] *{cursor:text!important}
    .bar{
      position:fixed;z-index:20;display:none;align-items:center;gap:2px;
      padding:4px;border-radius:12px;background:var(--pop);
      border:1px solid var(--pop-line);box-shadow:0 6px 20px rgba(0,0,0,.16);
      transform:translate(-50%,-100%);user-select:none;-webkit-user-select:none;
    }
    .bar.show{display:flex}
    .bar button{
      appearance:none;border:0;background:transparent;color:CanvasText;
      font:500 12.5px/1 -apple-system;height:28px;padding:0 10px;border-radius:8px;cursor:pointer;
      display:inline-flex;align-items:center;white-space:nowrap;
    }
    .bar button:hover{background:color-mix(in srgb,CanvasText 8%,transparent)}
    .bar button[aria-pressed="true"]{background:color-mix(in srgb,CanvasText 12%,transparent)}
    .bar .sep{width:1px;height:16px;background:var(--pop-line);margin:0 2px}
    .bar .icon{padding:0 7px}
    .bar svg{width:15px;height:15px;fill:none;stroke:currentColor;stroke-width:1.5;stroke-linecap:round;stroke-linejoin:round}
    #frame{position:fixed;z-index:15;display:none;pointer-events:none;box-sizing:border-box;border:2px solid var(--accent);border-radius:7px}
    #frame.show{display:block}
    #drop{position:fixed;z-index:16;display:none;height:3px;border-radius:2px;background:var(--accent);pointer-events:none}
    #drop.show{display:block} .moving{opacity:.4}
    #grip{position:absolute;right:-7px;bottom:-7px;width:12px;height:12px;border-radius:50%;background:var(--accent);border:2px solid var(--pop);box-shadow:0 1px 3px rgba(0,0,0,.3);pointer-events:auto;cursor:nwse-resize}
    #grip::after{content:"";position:absolute;inset:-8px}
    """
    /// Für die Seite „Neue Karte“: die ersten beiden Felder groß und ruhig.
    private static let largeCSS = """
    body{font-size:17px;line-height:1.55}.f{padding:14px 16px;border-radius:14px;max-height:none}.f:nth-of-type(1),.f:nth-of-type(2){min-height:88px}label{font-weight:500;font-size:12.5px;margin:18px 2px 7px}.f img:not([width]):not([style*="width"]){max-height:420px}
    """
    private static let js = """
    let last=null,activeClz=null,nextId=1;
    const post=m=>webkit.messageHandlers.karto.postMessage(m);
    const els=[];
    const ui=data.ui||{};
    const escAttr=s=>String(s).replace(/&/g,'&amp;').replace(/"/g,'&quot;').replace(/</g,'&lt;');
    const decHTML=s=>{const t=document.createElement('textarea');t.innerHTML=s;return t.value};
    const ZW='\\u200B';

    function parseCloze(html){
      if(!data.cloze||!html||!html.includes('{{c'))return html;
      let out='',i=0,inTag=false;
      while(i<html.length){
        const ch=html[i];
        if(ch==='<'){inTag=true;out+=ch;i++;continue}
        if(ch==='>'){inTag=false;out+=ch;i++;continue}
        if(!inTag&&html[i]==='{'&&html[i+1]==='{'){
          const m=html.slice(i).match(/^\\{\\{c(\\d+)::/);
          if(m){
            const bodyStart=i+m[0].length;
            let j=bodyStart,end=-1,nested=false,tag=false;
            while(j<html.length-1){
              if(html[j]==='<'){tag=true;j++;continue}
              if(html[j]==='>'){tag=false;j++;continue}
              if(!tag&&html[j]==='{'&&html[j+1]==='{'){nested=true;break}
              if(!tag&&html[j]==='}'&&html[j+1]==='}'){end=j;break}
              j++;
            }
            if(!nested&&end!==-1){
              const body=html.slice(bodyStart,end);
              let sep=-1,t2=false;
              for(let k=0;k<body.length-1;k++){
                if(body[k]==='<'){t2=true;continue}
                if(body[k]==='>'){t2=false;continue}
                if(!t2&&body[k]===':'&&body[k+1]===':'){sep=k;break}
              }
              const ans=sep===-1?body:body.slice(0,sep);
              const hint=sep===-1?'':decHTML(body.slice(sep+2));
              const n=Math.max(1,+m[1]);
              const id='c'+(nextId++);
              out+=`<span class="clz" data-id="${id}" data-c="${n}" data-h="${escAttr(hint)}" title="${escAttr(hint)}">${ans}</span>`;
              i=end+2;continue;
            }
          }
        }
        out+=ch;i++;
      }
      return out;
    }

    // Vor und nach jeder Lücke steht ein unsichtbares Zeichen. Ohne das zieht WebKit den Cursor an der Kante in die Lücke hinein.
    const isGap=n=>n?.nodeType===1&&n.classList.contains('clz');
    const bare=t=>t.replace(/\\u200B/g,'');
    function ensureAnchors(root){
      for(const sp of root.querySelectorAll('span.clz')){
        if(!sp.dataset.id)sp.dataset.id='c'+(nextId++);
        if(sp.previousSibling?.nodeType!==3)sp.before(document.createTextNode(ZW));
        if(sp.nextSibling?.nodeType!==3)sp.after(document.createTextNode(ZW));
      }
      const sel=getSelection(),walk=document.createTreeWalker(root,4),nodes=[];
      while(walk.nextNode())nodes.push(walk.currentNode);
      for(const n of nodes){
        if(n.parentElement.closest('.clz'))continue;
        const text=bare(n.nodeValue),lead=isGap(n.previousSibling)?ZW:'',tail=isGap(n.nextSibling)?ZW:'';
        // Die leere Zeile unter einem Bild braucht das Zeichen, damit der Cursor dort stehen kann.
        if(!text&&!lead&&!tail&&n.previousSibling?.nodeName==='BR')continue;
        const want=lead+text+tail;
        if(n.nodeValue===want)continue;
        const at=sel.isCollapsed&&sel.anchorNode===n?bare(n.nodeValue.slice(0,sel.anchorOffset)).length:-1;
        n.nodeValue=want;
        if(at>=0)sel.collapse(n,Math.min(want.length,lead.length+at));
      }
    }
    // Die Lücke direkt neben dem Cursor, wenn dazwischen nur das unsichtbare Zeichen liegt.
    function gapBeside(before){
      const sel=getSelection();if(!sel.isCollapsed||sel.anchorNode?.nodeType!==3)return null;
      const n=sel.anchorNode,o=sel.anchorOffset;if(n.parentElement.closest('.clz'))return null;
      if(bare(before?n.nodeValue.slice(0,o):n.nodeValue.slice(o)))return null;
      const sp=before?n.previousSibling:n.nextSibling;return isGap(sp)?sp:null;
    }
    function enter(sp,end){const sel=getSelection();sel.selectAllChildren(sp);end?sel.collapseToEnd():sel.collapseToStart()}

    function placeAfter(sp){
      const p=sp.parentNode;if(!p)return;
      let next=sp.nextSibling;
      if(!next||next.nodeType!==3||next.nodeValue.length===0){
        next=document.createTextNode(ZW);
        p.insertBefore(next,sp.nextSibling);
      }
      const r=document.createRange();
      const pos=next.nodeValue.startsWith(ZW)?1:0;
      r.setStart(next,pos);r.collapse(true);
      const sel=getSelection();sel.removeAllRanges();sel.addRange(r);
    }

    function placeBefore(sp){
      const p=sp.parentNode;if(!p)return;
      let prev=sp.previousSibling;
      if(!prev||prev.nodeType!==3||prev.nodeValue.length===0){
        prev=document.createTextNode(ZW);
        p.insertBefore(prev,sp);
      }
      const r=document.createRange();
      const pos=prev.nodeValue.endsWith(ZW)?prev.nodeValue.length-1:prev.nodeValue.length;
      r.setStart(prev,pos);r.collapse(true);
      const sel=getSelection();sel.removeAllRanges();sel.addRange(r);
    }

    function caretOffsetIn(sp,r){
      const pre=document.createRange();
      pre.selectNodeContents(sp);
      pre.setEnd(r.startContainer,r.startOffset);
      return pre.toString().replace(/\\u200B/g,'').length;
    }

    function serialize(el){
      if(el.dataset.toggle==='1')return el.dataset.val||'';
      const c=el.cloneNode(true);
      const spans=[...c.querySelectorAll('span.clz')].reverse();
      for(const sp of spans){
        const txt=sp.textContent.replace(/\\u200B/g,'');
        if(!txt&&!sp.querySelector('img')){sp.remove();continue}
        const n=sp.dataset.c||'1',h=(sp.dataset.h||'').trim();
        const p=sp.parentNode;if(!p)continue;
        p.insertBefore(document.createTextNode(`{{c${n}::`),sp);
        while(sp.firstChild)p.insertBefore(sp.firstChild,sp);
        p.insertBefore(document.createTextNode((h?`::${h}`:'')+'}}'),sp);
        sp.remove();
      }
      const h=c.innerHTML.replace(/\\u200B/g,'');
      return h==='<br>'?'':h;
    }

    function allClozeCounts(excludeSp){
      const counts=new Map();
      for(const e of els){
        for(const sp of e.querySelectorAll('span.clz')){
          if(sp===excludeSp)continue;
          const n=+sp.dataset.c;if(n>0)counts.set(n,(counts.get(n)||0)+1);
        }
      }
      return counts;
    }

    function allUsedNumbers(){
      const set=new Set();
      for(const e of els){
        for(const sp of e.querySelectorAll('span.clz')){const n=+sp.dataset.c;if(n>0)set.add(n)}
        for(const m of e.textContent.matchAll(/\\{\\{c(\\d+)::/g)){const n=+m[1];if(n>0)set.add(n)}
      }
      return [...set].sort((a,b)=>a-b);
    }

    // Nummern helfen nur, wenn die Lücken auf mehrere Karten verteilt sind.
    const mark=()=>document.body.classList.toggle('multi',allClozeCounts().size>1);
    const send=()=>{mark();post({fields:els.map(serialize)})};

    function cleanEmptyClozes(el){
      for(const sp of [...el.querySelectorAll('span.clz')]){
        if(!sp.textContent.replace(/\\u200B/g,'')&&!sp.querySelector('img')){
          if(activeClz===sp){clearActiveCloze();post({clozeClose:true})}
          sp.remove();
        }
      }
    }

    // Schwebender Auswahl-Knopf direkt über markiertem Text
    const button=(text,act)=>{
      const b=document.createElement('button');b.type='button';b.textContent=text;
      b.addEventListener('mousedown',e=>e.preventDefault());b.addEventListener('click',act);return b;
    };
    // Leisten hängen neben dem body, damit die Felder dort die ersten Elemente bleiben.
    const line=()=>{const l=document.createElement('span');l.className='sep';return l};
    const bar=id=>{const b=document.createElement('div');b.id=id;b.className='bar';document.documentElement.append(b);return b};
    // Setzt eine Leiste über ein Rechteck oder darunter, je nach Wunsch und Platz.
    function placeBar(b,rect,below){
      b.classList.add('show');
      const w=b.offsetWidth,h=b.offsetHeight;
      b.style.left=Math.max(w/2+8,Math.min(innerWidth-w/2-8,rect.left+rect.width/2))+'px';
      const up=rect.top-6,down=rect.bottom+h+10;
      b.style.top=((below?down<=innerHeight:up<h-6)?Math.min(innerHeight-4,down):Math.max(h,up))+'px';
    }
    const selbar=bar('selbar');
    const bSame=button('',()=>run('cloze','same')),bSep=line();
    selbar.append(button(ui.cloze||'Lücke',()=>run('cloze','')),bSep,bSame);

    function hideSelbar(){selbar.classList.remove('show')}
    function clearActiveCloze(){
      for(const sp of document.querySelectorAll('.clz.active,.clz.same'))sp.classList.remove('active','same');
      activeClz=null;
    }

    function openClozePop(sp){
      if(!data.cloze||!sp)return;
      hideSelbar();dropPicture();clearActiveCloze();
      activeClz=sp;sp.classList.add('active');
      for(const other of document.querySelectorAll('.clz'))if(other!==sp&&other.dataset.c===sp.dataset.c)other.classList.add('same');
      if(!sp.dataset.id)sp.dataset.id='c'+(nextId++);
      const cur=Math.max(1,+sp.dataset.c||1);
      const others=new Map();
      for(const g of document.querySelectorAll('.f .clz'))if(g!==sp&&!others.has(+g.dataset.c))others.set(+g.dataset.c,label(g));
      const own=others.has(cur)?Math.max(...allUsedNumbers())+1:cur;
      const r=sp.getBoundingClientRect();
      post({
        clozePop:{
          id:sp.dataset.id,
          number:cur,
          hint:sp.dataset.h||'',
          others:[...others].sort((a,b)=>a[0]-b[0]).map(([n,text])=>({n,text})),
          own,
          x:r.left,y:r.top,w:r.width,h:r.height
        }
      });
    }

    const label=sp=>{const t=bare(sp.textContent).trim();return t.length>18?t.slice(0,17).trim()+'…':t||'…'};
    // Auf einer neuen Notiz bleiben die Karten lückenlos nummeriert. An bestehenden hängt der Lernstand an der Nummer.
    function renumber(){
      if(!data.fresh||els.some(e=>bare(e.textContent).includes('{{c')))return;
      const order=[...allClozeCounts().keys()].sort((a,b)=>a-b);
      for(const sp of document.querySelectorAll('.f .clz'))sp.dataset.c=String(order.indexOf(+sp.dataset.c)+1);
    }
    function findCloze(id){
      for(const e of els){const sp=e.querySelector(`span.clz[data-id="${id}"]`);if(sp)return sp}
      return null;
    }

    function setClozeNum(id,numStr){
      const sp=findCloze(id);if(!sp)return;
      const n=Math.max(1,+numStr||1);
      sp.dataset.c=String(n);renumber();
      send();openClozePop(sp);
    }

    function setClozeHint(id,hint){
      const sp=findCloze(id);if(!sp)return;
      sp.dataset.h=sp.title=hint||'';
      send();
    }

    function removeCloze(id){
      const sp=findCloze(id);if(!sp)return;
      const field=sp.closest('.f');
      clearActiveCloze();
      const p=sp.parentNode;
      if(p){while(sp.firstChild)p.insertBefore(sp.firstChild,sp);sp.remove();p.normalize();ensureAnchors(field)}
      renumber();send();field?.focus();
    }

    function fieldOf(node){
      if(!node)return null;
      const el=node.nodeType===1?node:node.parentElement;
      return el?.closest?.('.f')||null;
    }

    function updateSelbar(){
      if(!data.canCloze){hideSelbar();return}
      const sel=getSelection();
      if(!sel||sel.rangeCount===0||sel.isCollapsed){hideSelbar();return}
      const text=sel.toString().trim();
      if(!text){hideSelbar();return}
      const r=sel.getRangeAt(0);
      const f1=fieldOf(r.startContainer),f2=fieldOf(r.endContainer);
      if(!f1||f1!==f2){hideSelbar();return}
      const anc=r.commonAncestorContainer.nodeType===1?r.commonAncestorContainer:r.commonAncestorContainer.parentElement;
      if(anc?.closest?.('span.clz')){hideSelbar();return}
      const rect=r.getBoundingClientRect();
      if(rect.width===0&&rect.height===0){hideSelbar();return}
      const used=allUsedNumbers();
      if(data.cloze&&used.length>0){
        const cur=Math.max(...used);
        bSame.textContent=(ui.same||'').replace('§',()=>label([...document.querySelectorAll('.f .clz')].find(g=>+g.dataset.c===cur)||bSame));
        bSep.style.display='';bSame.style.display='';
      }else{
        bSep.style.display='none';bSame.style.display='none';
      }
      placeBar(selbar,rect);
    }

    // Bild anklicken: Rahmen mit Griff zum Ziehen, darüber feste Größen. Gespeichert wird nur die Breite am Bild, wie in Anki.
    let picture=null,drag=null;
    const frame=document.createElement('div');frame.id='frame';
    const grip=document.createElement('div');grip.id='grip';frame.append(grip);document.documentElement.append(frame);
    const picbar=bar('picbar');
    const sizes=[[ui.small||'Klein',160],[ui.medium||'Mittel',280],[ui.big||'Groß',480],[ui.original||'Original',0]]
      .map(([name,w])=>{const b=button(name,()=>{setWidth(w);send()});b.dataset.w=w;return b});
    const bin=button('',()=>{
      const img=picture,field=img?.closest('.f');dropPicture();if(!img||!field)return;
      field.focus();const r=document.createRange();r.selectNode(img);const sel=getSelection();sel.removeAllRanges();sel.addRange(r);
      document.execCommand('delete');if(img.isConnected)img.remove();send();
    });
    bin.className='icon';bin.title=ui.removePicture||'';bin.setAttribute('aria-label',ui.removePicture||'');
    bin.innerHTML='<svg viewBox="0 0 16 16"><path d="M2.5 4h11M6 4V2.5h4V4M4 4l.6 9.5h6.8L12 4M6.6 6.8v4M9.4 6.8v4"/></svg>';
    const arrow=(up,name)=>{
      const b=button('',()=>{const img=picture;if(!img)return;const f=img.closest('.f');lift(img);up?f.prepend(img):f.append(img);ownLine(img);if(data.cloze)ensureAnchors(f);send();pickPicture(img)});
      b.className='icon';b.title=name||'';b.setAttribute('aria-label',name||'');
      b.innerHTML=`<svg viewBox="0 0 16 16"><path d="${up?'M3 2.5h10M8 13.5V6M4.8 9 8 5.8 11.2 9':'M3 13.5h10M8 2.5V10M4.8 7 8 10.2 11.2 7'}"/></svg>`;return b;
    };
    picbar.append(...sizes,line(),arrow(true,ui.above),arrow(false,ui.below),line(),bin);

    // Ein Bild steht immer auf einer eigenen Zeile. Im Feld ist das ein <br>, wie in Anki.
    const blank=n=>n?.nodeType===3&&!n.nodeValue.replace(/[\\s\\u200B]/g,'');
    const breaks=n=>n?.nodeType===1&&/^(BR|DIV|P|UL|OL|HR|TABLE|H[1-6]|BLOCKQUOTE|PRE)$/.test(n.nodeName);
    const beside=(n,side)=>{do n=n[side];while(blank(n));return n};
    const br=()=>document.createElement('br');
    function ownLine(img,caret){
      if(img.closest('.clz'))return;
      const prev=beside(img,'previousSibling'),next=beside(img,'nextSibling');
      if(prev&&!breaks(prev))img.before(br());
      if(next){if(!breaks(next))img.after(br());return}
      if(!caret)return;
      const t=document.createTextNode(ZW);img.after(br(),t);getSelection().collapse(t,1);
    }
    // Nimmt ein Bild heraus, samt der Zeile, die es belegt hat.
    function lift(img){
      const prev=beside(img,'previousSibling'),next=beside(img,'nextSibling'),box=img.parentElement;
      if(next?.nodeName==='BR'&&(!prev||breaks(prev)))next.remove();
      else if(!next&&prev?.nodeName==='BR')prev.remove();
      img.remove();
      if(box!==box.closest('.f')&&!isGap(box)&&!box.textContent.trim()&&!box.querySelector('img'))box.remove();
    }
    // Die Stelle zwischen zwei Zeilen, die dem Mauszeiger am nächsten liegt.
    function gapAt(field,y){
      const lines=[];let cur=null;
      for(const n of field.childNodes){
        if(n.nodeName!=='BR'&&breaks(n)){cur=null;lines.push([n,n]);continue}
        if(blank(n)&&!cur)continue;
        if(cur)cur[1]=n;else lines.push(cur=[n,n]);
        if(n.nodeName==='BR')cur=null;
      }
      const spots=lines.map(([a,b])=>{const q=document.createRange();q.setStartBefore(a);q.setEndAfter(b);const t=q.getBoundingClientRect();return {ref:a,top:t.top,bottom:t.bottom}}).filter(t=>t.bottom>t.top);
      const f=field.getBoundingClientRect(),all=spots.map((t,i)=>({ref:t.ref,y:i?(spots[i-1].bottom+t.top)/2:t.top-3}));
      all.push({ref:null,y:spots.length?spots[spots.length-1].bottom+3:f.top+f.height/2});
      return all.reduce((a,b)=>Math.abs(b.y-y)<Math.abs(a.y-y)?b:a);
    }
    const dropLine=document.createElement('div');dropLine.id='drop';document.documentElement.append(dropLine);
    function showDrop(field,y){
      dropLine.classList.toggle('show',!!field);if(!field)return;
      const f=field.getBoundingClientRect(),at=Math.max(f.top+2,Math.min(f.bottom-5,gapAt(field,y).y));
      dropLine.style.left=f.left+12+'px';dropLine.style.width=f.width-24+'px';dropLine.style.top=at-1+'px';
    }
    function settle(img,field,ref){
      if(ref&&ref.parentNode===field)field.insertBefore(img,ref);else field.append(img);
      ownLine(img);if(data.cloze)ensureAnchors(field);
    }
    let move=null;
    document.addEventListener('mousedown',e=>{
      if(e.button||e.target.tagName!=='IMG'||!e.target.closest('.f'))return;
      e.preventDefault();move={img:e.target,x:e.clientX,y:e.clientY,on:false};
    });
    document.addEventListener('mousemove',e=>{
      if(!move)return;
      if(!move.on){if(Math.hypot(e.clientX-move.x,e.clientY-move.y)<6)return;move.on=true;dropPicture();move.img.classList.add('moving')}
      move.field=document.elementFromPoint(e.clientX,e.clientY)?.closest?.('.f')||move.field||move.img.closest('.f');
      showDrop(move.field,e.clientY);
    });
    document.addEventListener('mouseup',e=>{
      const m=move;move=null;if(!m?.on)return;
      showDrop(null);m.img.classList.remove('moving');if(!m.img.getAttribute('class'))m.img.removeAttribute('class');
      const {ref}=gapAt(m.field,e.clientY);
      if(!ref||!ref.contains(m.img)){const home=m.img.closest('.f');lift(m.img);settle(m.img,m.field,ref);if(data.cloze&&home!==m.field)ensureAnchors(home)}
      moved=true;setTimeout(()=>moved=false,0);send();pickPicture(m.img);
    });
    let moved=false;

    const storedWidth=img=>parseInt(img.getAttribute('width')||img.style.width)||0;
    function placePicture(){
      if(!picture)return;
      const field=picture.isConnected&&picture.closest('.f');if(!field){dropPicture();return}
      const r=picture.getBoundingClientRect(),f=field.getBoundingClientRect();
      const seen=r.bottom>f.top+8&&r.top<f.bottom-8;
      frame.classList.toggle('show',seen);
      if(!seen){picbar.classList.remove('show');return}
      frame.style.left=r.left-3+'px';frame.style.top=r.top-3+'px';frame.style.width=r.width+6+'px';frame.style.height=r.height+6+'px';
      const w=storedWidth(picture);
      for(const b of sizes)b.setAttribute('aria-pressed',String(+b.dataset.w===w));
      // Beim Ziehen stünde die Leiste im Weg.
      if(drag)picbar.classList.remove('show');else placeBar(picbar,{left:r.left,width:r.width,top:Math.max(r.top,0),bottom:r.bottom},true);
    }
    function pickPicture(img){
      hideSelbar();if(activeClz){clearActiveCloze();post({clozeClose:true})}
      if(!picture)post({picture:true});
      picture=img;placePicture();
    }
    function dropPicture(){
      if(!picture)return;
      picture=null;drag=null;frame.classList.remove('show');picbar.classList.remove('show');post({picture:false});
    }
    function setWidth(w){
      if(!picture)return;
      for(const k of ['width','height','max-width','max-height'])picture.style.removeProperty(k);
      if(!picture.getAttribute('style'))picture.removeAttribute('style');
      picture.removeAttribute('height');
      if(w)picture.setAttribute('width',String(Math.round(w)));else picture.removeAttribute('width');
      placePicture();
    }
    grip.addEventListener('pointerdown',e=>{
      if(!picture)return;e.preventDefault();e.stopPropagation();grip.setPointerCapture(e.pointerId);
      const f=picture.closest('.f'),c=getComputedStyle(f);
      drag={x:e.clientX,w:picture.getBoundingClientRect().width,max:f.clientWidth-parseFloat(c.paddingLeft)-parseFloat(c.paddingRight)};
    });
    grip.addEventListener('pointermove',e=>{if(drag)setWidth(Math.max(40,Math.min(drag.max,drag.w+e.clientX-drag.x)))});
    for(const end of ['pointerup','pointercancel'])grip.addEventListener(end,()=>{if(!drag)return;drag=null;placePicture();send()});
    const pictures=()=>new Set(document.querySelectorAll('.f img'));
    // Ein frisch eingefügtes Bild ist gleich ausgewählt, damit die Größen sichtbar sind.
    function pickNew(before){
      const fresh=[...pictures()].filter(i=>!before.has(i));if(!fresh.length)return;
      fresh.forEach(i=>ownLine(i,i===fresh[fresh.length-1]));
      const img=fresh[fresh.length-1],pick=()=>{if(img.isConnected)pickPicture(img)};
      if(img.complete)pick();else img.addEventListener('load',pick,{once:true});
    }
    new ResizeObserver(placePicture).observe(document.body);
    addEventListener('resize',placePicture);

    // Wer die App-Leisten benutzt, schreibt danach an derselben Stelle weiter.
    // Verliert die Seite den Fokus, setzt WebKit den Cursor beim Zurückkommen an den Anfang. `held` hält die alte Stelle fest.
    let spot=null,held=null;
    addEventListener('blur',()=>{held=spot});
    for(const t of ['mousedown','keydown'])addEventListener(t,()=>{held=null},true);
    function refocus(){
      if(!last?.isConnected)last=els.find(e=>e.dataset.toggle!=='1');
      const sel=getSelection();
      if(!held&&document.activeElement===last&&sel.rangeCount&&last.contains(sel.anchorNode))return;
      const back=held||spot;held=null;
      last.focus();
      if(back&&last.contains(back.startContainer)){sel.removeAllRanges();sel.addRange(back)}
      else{sel.selectAllChildren(last);sel.collapseToEnd()}
    }
    document.addEventListener('selectionchange',()=>{
      const sel=getSelection();if(!held&&sel.rangeCount&&fieldOf(sel.anchorNode))spot=sel.getRangeAt(0).cloneRange();
      requestAnimationFrame(updateSelbar);
    });
    document.addEventListener('mousedown',e=>{
      if(!e.target.closest?.('span.clz')&&activeClz){clearActiveCloze();post({clozeClose:true})}
      if(picture&&e.target!==picture&&!e.target.closest?.('#frame,#picbar'))dropPicture();
    });
    document.addEventListener('keydown',e=>{
      if(e.key==='Escape'&&activeClz){e.preventDefault();clearActiveCloze();post({clozeClose:true})}
      if(e.key==='Escape'&&picture){e.preventDefault();dropPicture()}
    });
    window.addEventListener('scroll',()=>{hideSelbar();placePicture();if(activeClz){clearActiveCloze();post({clozeClose:true})}},true);

    // Drag & Drop Highlight + Einfügen an Mausposition
    let dropEl=null;
    function fieldAt(x,y){
      const el=document.elementFromPoint(x,y);
      return el?.closest?.('.f')||last||els[0]||null;
    }
    function dropHover(x,y){
      const target=(x>=0&&y>=0)?fieldAt(x,y):null;
      if(dropEl&&dropEl!==target)dropEl.classList.remove('drop');
      dropEl=target;
      if(dropEl)dropEl.classList.add('drop');
      showDrop(dropEl,y);
    }
    function dropInsert(x,y,html){
      dropHover(-1,-1);
      const target=fieldAt(x,y);if(!target)return;
      last=target;target.focus();
      // Bilder landen zwischen zwei Zeilen, nie mitten im Wort.
      const t=document.createElement('template');t.innerHTML=html;
      const imgs=[...t.content.querySelectorAll('img')];
      if(imgs.length){
        const {ref}=gapAt(target,y);let img;
        for(const i of imgs){img=document.importNode(i);settle(img,target,ref)}
        send();const pick=()=>{if(img.isConnected)pickPicture(img)};
        img.complete?pick():img.addEventListener('load',pick,{once:true});
        html=t.content.textContent.trim();if(!html)return;
      }
      const sel=getSelection();
      if(document.caretRangeFromPoint){
        const r=document.caretRangeFromPoint(x,y);
        if(r&&target.contains(r.startContainer)){sel.removeAllRanges();sel.addRange(r)}
      }
      const before=pictures();
      document.execCommand('insertHTML',false,html);
      pickNew(before);send();
    }

    const TOGGLE_NAMES=new Set(['Umgekehrte Richtung hinzufügen','Rückrichtung','Add Reverse']);
    data.names.forEach((n,i)=>{
      if(TOGGLE_NAMES.has(n)){
        const initial=(data.values[i]||'').trim();
        const row=document.createElement('div');
        row.className='ftoggle';row.dataset.toggle='1';row.dataset.val=initial;
        let savedVal=initial||'1';
        const txt=document.createElement('div');
        const title=document.createElement('span');title.textContent=n;
        const sub=document.createElement('small');sub.textContent=ui.reverseHint||'';
        txt.append(title,sub);
        const sw=document.createElement('button');sw.type='button';sw.className='sw';sw.setAttribute('role','switch');
        sw.setAttribute('aria-checked',initial?'true':'false');
        const flip=()=>{
          const on=sw.getAttribute('aria-checked')!=='true';
          sw.setAttribute('aria-checked',on?'true':'false');
          row.dataset.val=on?savedVal:'';
          send();
        };
        row.addEventListener('click',e=>{e.preventDefault();flip()});
        row.append(txt,sw);
        els.push(row);document.body.append(row);
        return;
      }
      const l=document.createElement('label');l.textContent=n;l.id='l'+i;
      const d=document.createElement('div');
      d.className='f';d.contentEditable='true';d.setAttribute('role','textbox');
      d.setAttribute('aria-multiline','true');d.setAttribute('aria-labelledby','l'+i);
      if(data.cloze&&i===0&&ui.placeholder)d.dataset.ph=ui.placeholder;
      d.innerHTML=parseCloze(data.values[i]||'');
      if(data.cloze)ensureAnchors(d);
      d.addEventListener('input',()=>{
        dropPicture();
        if(activeClz){clearActiveCloze();post({clozeClose:true})}
        cleanEmptyClozes(d);
        if(data.cloze)ensureAnchors(d);
        send();
      });
      d.addEventListener('focus',()=>{last=d});
      d.addEventListener('click',e=>{
        if(e.target.tagName==='IMG'){
          if(moved)return;
          d.focus();
          const r=document.createRange();r.selectNode(e.target);const sel=getSelection();sel.removeAllRanges();sel.addRange(r);
          pickPicture(e.target);return;
        }
        const sp=e.target.closest?.('span.clz'),sel=getSelection();
        if(sp&&d.contains(sp)){
          if(sel&&!sel.isCollapsed)return;
          const other=sel?.anchorNode?.parentElement?.closest('span.clz');
          const edge=other||gapBeside(true);
          if(edge&&edge!==sp){placeAfter(edge);return}
          // Auf der Nummer geklickt: Weiterschreiben geht hinter der Lücke weiter, nicht in ihr.
          const text=document.createRange();text.selectNodeContents(sp);
          const ends=[...text.getClientRects()].pop();
          if(ends&&e.clientX>ends.right&&e.clientY>=ends.top-4)placeAfter(sp);
          openClozePop(sp);return;
        }
        if(!data.cloze||!sel?.isCollapsed)return;
        // Neben einer Lücke geklickt: Der Cursor bleibt draußen.
        const inside=sel.anchorNode?.parentElement?.closest('span.clz');
        const left=inside||gapBeside(true),right=inside||gapBeside(false);
        if(inside){const b=[...inside.getClientRects()].pop();e.clientX>=b.left+b.width/2||e.clientY>b.bottom?placeAfter(inside):placeBefore(inside)}
        else if(left)placeAfter(left);
        else if(right)placeBefore(right);
      });
      d.addEventListener('keydown',e=>{
        if(e.key==='Tab'){
          e.preventDefault();dropPicture();clearActiveCloze();post({clozeClose:true});
          const editable=els.filter(x=>x.dataset.toggle!=='1');
          const pos=editable.indexOf(d);
          if(pos>=0)editable[(pos+(e.shiftKey?-1:1)+editable.length)%editable.length].focus();
          return;
        }
        if(!data.cloze)return;
        const sel=getSelection();
        if(!sel||sel.rangeCount===0||!sel.isCollapsed)return;
        // Die unsichtbaren Zeichen dürfen keinen Tastendruck kosten.
        const plain=!e.shiftKey&&!e.altKey&&!e.metaKey&&!e.ctrlKey;
        if(plain&&(e.key==='Backspace'||e.key==='ArrowLeft')){const g=gapBeside(true);if(g){enter(g,true);if(e.key==='ArrowLeft')e.preventDefault();return}}
        if(plain&&(e.key==='Delete'||e.key==='ArrowRight')){const g=gapBeside(false);if(g){enter(g,false);if(e.key==='ArrowRight')e.preventDefault();return}}
        const r=sel.getRangeAt(0);
        const anc=r.startContainer.nodeType===1?r.startContainer:r.startContainer.parentElement;
        const sp=anc?.closest?.('span.clz');
        if(!sp||!d.contains(sp))return;
        const len=sp.textContent.replace(/\\u200B/g,'').length;
        const off=caretOffsetIn(sp,r);
        if(e.key==='ArrowRight'&&off>=len){
          e.preventDefault();placeAfter(sp);
          if(activeClz){clearActiveCloze();post({clozeClose:true})}
        }else if(e.key==='ArrowLeft'&&off<=0){
          e.preventDefault();placeBefore(sp);
          if(activeClz){clearActiveCloze();post({clozeClose:true})}
        }else if(e.key==='Enter'&&off>=len){
          e.preventDefault();placeAfter(sp);
          if(activeClz){clearActiveCloze();post({clozeClose:true})}
          document.execCommand('insertLineBreak');send();
        }
      });
      d.addEventListener('paste',e=>{
        e.preventDefault();
        const f=[...e.clipboardData.files].find(f=>f.type.startsWith('image/'));
        if(f){
          const r=new FileReader();
          r.onload=()=>post({image:r.result.split(',')[1],ext:f.type.split('/')[1].replace('jpeg','jpg').replace('svg+xml','svg')});
          r.readAsDataURL(f);
        }else{
          document.execCommand('insertText',false,e.clipboardData.getData('text/plain'));
        }
      });
      els.push(d);document.body.append(l,d);
    });
    mark();
    document.execCommand('defaultParagraphSeparator',false,'div');
    setTimeout(()=>els[0]?.focus(),60);

    function wrapCloze(same){
      if(!last)last=els[0];
      if(document.activeElement!==last)last.focus();
      const sel=getSelection();
      if(!data.cloze){
        if(!data.canCloze)return;
        const text=sel?sel.toString():'';
        document.execCommand('insertText',false,`{{c1::${text}}}`);
        hideSelbar();send();post({switchCloze:true});
        return;
      }
      const used=allUsedNumbers();
      const n=same?Math.max(1,...used):(used.length?Math.max(...used)+1:1);
      if(!sel||sel.rangeCount===0)return;
      const r=sel.getRangeAt(0);
      const anc=r.commonAncestorContainer.nodeType===1?r.commonAncestorContainer:r.commonAncestorContainer.parentElement;
      const inside=anc?.closest?.('span.clz');
      if(inside){openClozePop(inside);return}
      const sp=document.createElement('span');
      sp.className='clz';sp.dataset.id='c'+(nextId++);sp.dataset.c=String(n);sp.dataset.h='';
      if(r.collapsed){
        const z=document.createTextNode(ZW);sp.appendChild(z);
        r.insertNode(sp);
        ensureAnchors(last);
        const nr=document.createRange();nr.setStart(z,1);nr.collapse(true);
        sel.removeAllRanges();sel.addRange(nr);
      }else{
        // Ein mitmarkiertes Leerzeichen gehört nicht in die Lücke.
        const blank=c=>c!==undefined&&/[\\s\\u200B]/.test(c);
        while(r.startContainer.nodeType===3&&!r.collapsed&&blank(r.startContainer.nodeValue[r.startOffset]))r.setStart(r.startContainer,r.startOffset+1);
        while(r.endContainer.nodeType===3&&!r.collapsed&&blank(r.endContainer.nodeValue[r.endOffset-1]))r.setEnd(r.endContainer,r.endOffset-1);
        if(r.collapsed)return;
        const frag=r.extractContents();
        for(const old of [...frag.querySelectorAll('span.clz')]){
          const p=old.parentNode;while(old.firstChild)p.insertBefore(old.firstChild,old);old.remove();
        }
        sp.appendChild(frag);
        r.insertNode(sp);
        ensureAnchors(last);
        placeAfter(sp);
      }
      hideSelbar();send();post({gapCard:n});
    }

    // Setzt eine Formel ein. Steht der Cursor schon in einer, kommt nur das Stück dazu. `slot` ist der Teil, den man gleich überschreibt.
    function insertFormula(tex,slot){
      refocus();
      const sel=getSelection(),chosen=bare(sel.toString());
      const n=sel.anchorNode,before=n?.nodeType===3?n.nodeValue.slice(0,Math.min(sel.anchorOffset,sel.focusNode===n?sel.focusOffset:sel.anchorOffset)):'';
      const open=before.lastIndexOf('\\\\(')>before.lastIndexOf('\\\\)')||before.lastIndexOf('\\\\[')>before.lastIndexOf('\\\\]');
      // Nicht das „a“ in „\\frac“ treffen, nur das für sich stehende.
      let at=slot?tex.search(new RegExp('(?<![a-zA-Z\\\\\\\\])'+slot+'(?![a-zA-Z])')):-1,length=slot.length;
      if(chosen&&at>=0){tex=tex.slice(0,at)+chosen+tex.slice(at+slot.length);length=chosen.length}
      else if(chosen&&!tex)tex=chosen;
      else if(chosen&&open);
      else if(chosen)tex=chosen+' '+tex;
      let lead='',tail='';
      if(open){if(/\\\\[a-zA-Z]+$/.test(before)&&/^[a-zA-Z]/.test(tex))lead=' ';if(/\\\\[a-zA-Z]+$/.test(tex))tail=' '}
      else{lead='\\\\(';tail='\\\\)'}
      document.execCommand('insertText',false,lead+tex+tail);
      const node=sel.anchorNode,end=sel.anchorOffset;
      if(node?.nodeType===3){
        const start=end-tail.length-tex.length;
        if(at>=0&&start+at>=0)sel.setBaseAndExtent(node,start+at,node,start+at+length);
        else if(!open&&!chosen&&end-tail.length>=0)sel.collapse(node,end-tail.length);
      }
      send();
    }

    function run(name,value){
      refocus();
      if(name==='cloze'){wrapCloze(value==='same');return}
      if(name==='math'){insertFormula('','');return}
      if(name==='insertHTML'){const before=pictures();document.execCommand(name,false,value);pickNew(before);send();return}
      else document.execCommand(name,false,value||null);
      send();
    }
    """
}

private struct FieldEditorWeb: NSViewRepresentable {
    let controller: FieldEditorController
    func makeNSView(context: Context) -> EditorWebView { controller.web }
    func updateNSView(_ view: EditorWebView, context: Context) {}
}

struct FieldEditor: View {
    let controller: FieldEditorController
    @State private var popSize = CGSize(width: 250, height: 40)

    var body: some View {
        GeometryReader { box in
            ZStack(alignment: .topLeading) {
                FieldEditorWeb(controller: controller)
                if let cloze = controller.activeCloze {
                    let x = max(8, min(box.size.width - popSize.width - 8, cloze.rect.midX - popSize.width / 2))
                    // Über der Lücke, damit der Satz lesbar bleibt.
                    let above = cloze.rect.minY - popSize.height - 6
                    let y = above > -6 ? max(0, above) : cloze.rect.maxY + 8
                    ClozePopover(cloze: cloze, controller: controller)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { popSize = $0 }
                        .offset(x: x, y: y)
                }
                // Das Formelskript lädt schon im Hintergrund, damit die Palette sofort da ist.
                Color.clear.frame(width: 0, height: 0).task { try? await Task.sleep(for: .seconds(0.6)); if !Task.isCancelled { _ = FormulaBoard.shared } }
                if controller.showsFormulas {
                    FormulaPalette { controller.insertFormula($0, slot: $1) }
                        .onHover { controller.hoverFormulas("palette", $0); controller.cursor($0 ? "default" : nil) }
                        .onDisappear { controller.cursor(nil) }
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, alignment: controller.large ? .trailing : .leading)
                }
            }
        }
    }
}

/// Schlanke Leiste über einer angeklickten Lücke: Karte, Tipp, entfernen.
private struct ClozePopover: View {
    let cloze: ActiveCloze
    let controller: FieldEditorController
    @State private var hint = ""
    @State private var overBar = false
    @State private var overHint = false

    var body: some View {
        HStack(spacing: 4) {
            // Bei einer einzigen Lücke gibt es nichts zu wählen.
            if !cloze.others.isEmpty {
                ChoiceButton(title: cloze.others.first { $0.number == cloze.number }.map { L("Mit „\($0.text)“") } ?? L("Eigene Karte")) {
                    MenuEntry.item(L("Eigene Karte"), checked: cloze.alone) { if !cloze.alone { controller.updateClozeNumber(cloze.id, to: cloze.own) } }
                    for other in cloze.others {
                        MenuEntry.item(L("Zusammen mit „\(other.text)“"), checked: other.number == cloze.number) { controller.updateClozeNumber(cloze.id, to: other.number) }
                    }
                }
                .fixedSize()
                separator
            }
            TextField(L("Tipp (optional)"), text: $hint)
                .textFieldStyle(.plain).font(.system(size: 13))
                .padding(.horizontal, 6).frame(width: 132, height: 28)
                .onHover { overHint = $0 }
                .onSubmit { controller.closeClozePopover(refocus: true) }
                .onExitCommand { controller.closeClozePopover(refocus: true) }
                .onChange(of: hint) { _, value in
                    if value != cloze.hint { controller.updateClozeHint(cloze.id, to: value) }
                }
            separator
            IconButton(.delete, L("Lücke entfernen"), size: 15) { controller.removeCloze(cloze.id) }
        }
        .padding(.horizontal, 5).frame(height: 38)
        .background(Theme.menu, in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.16), radius: 10, y: 5)
        .onHover { overBar = $0 }
        .onChange(of: overHint ? "text" : overBar ? "default" : nil) { _, name in controller.cursor(name) }
        .onDisappear { controller.cursor(nil) }
        .onAppear { hint = cloze.hint }
        .onChange(of: cloze.id) { _, _ in hint = cloze.hint }
    }

    private var separator: some View { Color.primary.opacity(0.1).frame(width: 1, height: 16) }
}

struct FormatBar: View {
    let controller: FieldEditorController
    var cloze = false
    var body: some View {
        HStack(spacing: 0) {
            tool(.bold, L("Fett"), "⌘B", "b") { controller.command("bold") }
            tool(.italic, L("Kursiv"), "⌘I", "i") { controller.command("italic") }
            tool(.underline, L("Unterstrichen"), "⌘U", "u") { controller.command("underline") }
            tool(.list, L("Liste")) { controller.command("insertUnorderedList") }
            tool(.formula, L("Formel"), "⌘M", "m") { controller.command("math") }.onHover { controller.hoverFormulas("symbol", $0) }
            tool(.picture, L("Bild oder Ton")) { controller.insertMedia() }
            if cloze { tool(.cloze, L("Lücke"), "⇧⌘C", "c", [.command, .shift]) { controller.command("cloze") } }
        }
    }
    private func tool(_ glyph: Glyph, _ name: String, _ keys: String = "", _ key: KeyEquivalent? = nil, _ modifiers: EventModifiers = .command, action: @escaping () -> Void) -> some View {
        IconButton(glyph, name, keys: keys, size: 16, action: action).keyboardShortcut(key.map { KeyboardShortcut($0, modifiers: modifiers) })
    }
}
