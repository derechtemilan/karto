import AppKit
import SwiftUI
import WebKit

/// Zustand des nativen Popovers für eine angeklickte Lücke.
struct ActiveCloze: Equatable {
    let id: String
    var number: Int
    var hint: String
    var numbers: [Int]
    /// > 0 nur dann, wenn eine weitere Lücke dieselbe Kartennummer teilt und abgespalten werden kann.
    var nextCard: Int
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

    @ObservationIgnored private let large: Bool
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
        activeCloze = nil
        nonce = UUID().uuidString
        let payload: [String: Any] = [
            "names": names,
            "values": values,
            "cloze": cloze,
            "canCloze": cloze || canSwitchToCloze,
            "ui": [
                "placeholder": L("Text eingeben und ein Wort markieren, um eine Lücke zu erstellen …"),
                "cloze": L("Lücke"),
                "samePrefix": L("Karte"),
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
        web.evaluateJavaScript("run(...\(literal))")
        web.window?.makeFirstResponder(web)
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
        if let pop = body["clozePop"] as? [String: Any],
           let id = pop["id"] as? String,
           let number = pop["number"] as? Int,
           let hint = pop["hint"] as? String,
           let numbers = pop["numbers"] as? [Int],
           let nextCard = pop["nextCard"] as? Int,
           let x = pop["x"] as? Double, let y = pop["y"] as? Double,
           let w = pop["w"] as? Double, let h = pop["h"] as? Double {
            activeCloze = ActiveCloze(id: id, number: number, hint: hint, numbers: numbers, nextCard: nextCard, rect: CGRect(x: x, y: y, width: w, height: h))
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
      --c0:#00824a;--c0b:rgba(0,154,87,.11);--c0r:rgba(0,154,87,.30);
      --c1:#2563eb;--c1b:rgba(37,99,235,.10);--c1r:rgba(37,99,235,.28);
      --c2:#b45309;--c2b:rgba(217,119,6,.11);--c2r:rgba(217,119,6,.28);
      --c3:#6d28d9;--c3b:rgba(124,58,237,.10);--c3r:rgba(124,58,237,.28);
      --c4:#be185d;--c4b:rgba(219,39,119,.10);--c4r:rgba(219,39,119,.28);
      --c5:#0e7490;--c5b:rgba(8,145,178,.10);--c5r:rgba(8,145,178,.28);
    }
    @media (prefers-color-scheme:dark){
      :root{
        --line:#2f2f2f;--face:#252525;--pop:#2d2d2d;--pop-line:rgba(255,255,255,.12);
        --accent:#00b36b;
        --c0:#34d399;--c0b:rgba(52,211,153,.16);--c0r:rgba(52,211,153,.36);
        --c1:#60a5fa;--c1b:rgba(96,165,250,.16);--c1r:rgba(96,165,250,.36);
        --c2:#fbbf24;--c2b:rgba(251,191,36,.16);--c2r:rgba(251,191,36,.36);
        --c3:#a78bfa;--c3b:rgba(167,139,250,.16);--c3r:rgba(167,139,250,.36);
        --c4:#f472b6;--c4b:rgba(244,114,182,.16);--c4r:rgba(244,114,182,.36);
        --c5:#22d3ee;--c5b:rgba(34,211,238,.16);--c5r:rgba(34,211,238,.36);
      }
    }
    body{margin:0;padding:2px 24px 8px;font:15px/1.55 -apple-system;background:transparent;color:CanvasText;cursor:default}
    label{display:block;font-size:12px;font-weight:600;margin:14px 0 6px;opacity:.62}
    label:first-of-type{margin-top:0}
    .f{position:relative;min-height:24px;max-height:280px;overflow:auto;padding:9px 12px;border-radius:9px;border:1px solid var(--line);background:var(--face);outline:none;cursor:text;transition:border-color .12s,background .12s}
    .f:focus{border-color:color-mix(in srgb,CanvasText 32%,transparent)}
    .f.drop{border-color:var(--accent);background:color-mix(in srgb,var(--accent) 5%,var(--face))}
    .f[data-ph]:empty::before{content:attr(data-ph);opacity:.38;pointer-events:none}
    img{max-width:100%;max-height:200px;border-radius:6px;vertical-align:middle}

    /* Dezente Lücken-Markierung im Karto-Stil */
    .clz{
      --fg:var(--c0);--bg:var(--c0b);--br:var(--c0r);
      display:inline;padding:1px 6px 2px 5px;margin:0 1px;border-radius:5px;
      background:var(--bg);
      -webkit-box-decoration-break:clone;box-decoration-break:clone;
      cursor:pointer;transition:background .12s,box-shadow .12s;
    }
    .clz[data-k="1"]{--fg:var(--c1);--bg:var(--c1b);--br:var(--c1r)}
    .clz[data-k="2"]{--fg:var(--c2);--bg:var(--c2b);--br:var(--c2r)}
    .clz[data-k="3"]{--fg:var(--c3);--bg:var(--c3b);--br:var(--c3r)}
    .clz[data-k="4"]{--fg:var(--c4);--bg:var(--c4b);--br:var(--c4r)}
    .clz[data-k="5"]{--fg:var(--c5);--bg:var(--c5b);--br:var(--c5r)}
    .clz:hover{box-shadow:inset 0 0 0 1px var(--br)}
    .clz.active{box-shadow:inset 0 0 0 1.5px var(--fg)}
    .clz::before{
      content:attr(data-c);display:inline;margin-right:4px;
      color:var(--fg);font-size:.72em;font-weight:700;opacity:.82;
      vertical-align:1px;font-variant-numeric:tabular-nums;
    }
    .clz[data-h]:not([data-h=""])::after{
      content:" · " attr(data-h);font-size:.82em;opacity:.48;
    }

    /* Schwebender Auswahl-Knopf im ruhigen Karto-Menü-Stil */
    #selbar{
      position:fixed;z-index:20;display:none;align-items:center;gap:2px;
      padding:4px;border-radius:12px;background:var(--pop);
      border:1px solid var(--pop-line);box-shadow:0 8px 24px rgba(0,0,0,.22);
      transform:translate(-50%,-100%);
    }
    #selbar.show{display:flex}
    #selbar button{
      appearance:none;border:0;background:transparent;color:CanvasText;
      font:500 12.5px/1 -apple-system;padding:6px 10px;border-radius:8px;cursor:pointer;
      display:inline-flex;align-items:center;gap:5px;white-space:nowrap;
    }
    #selbar button:hover{background:color-mix(in srgb,CanvasText 9%,transparent)}
    #selbar .brace{font:600 12px/1 ui-monospace,SFMono-Regular,monospace;opacity:.55}
    #selbar .sep{width:1px;height:16px;background:var(--pop-line);margin:0 1px}
    #selbar .sub{opacity:.78;font-weight:400}
    """
    /// Für die Seite „Neue Karte“: die ersten beiden Felder groß und ruhig.
    private static let largeCSS = """
    body{font-size:17px;line-height:1.55}.f{padding:14px 16px;border-radius:14px;max-height:none}.f:nth-of-type(1),.f:nth-of-type(2){min-height:88px}label{font-weight:500;font-size:12.5px;margin:18px 2px 7px}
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
              out+=`<span class="clz" data-id="${id}" data-c="${n}" data-k="${(n-1)%6}" data-h="${escAttr(hint)}">${ans}</span>`;
              i=end+2;continue;
            }
          }
        }
        out+=ch;i++;
      }
      return out;
    }

    // Sorgt dafür, dass vor und nach jeder Lücke immer ein Textknoten liegt, damit der Cursor nie eingesperrt ist.
    function ensureAnchors(root){
      for(const sp of root.querySelectorAll('span.clz')){
        if(!sp.dataset.id)sp.dataset.id='c'+(nextId++);
        const p=sp.parentNode;if(!p)continue;
        if(!sp.previousSibling||sp.previousSibling.nodeType!==3||sp.previousSibling.nodeValue.length===0){
          p.insertBefore(document.createTextNode(ZW),sp);
        }
        if(!sp.nextSibling||sp.nextSibling.nodeType!==3||sp.nextSibling.nodeValue.length===0){
          p.insertBefore(document.createTextNode(ZW),sp.nextSibling);
        }
      }
    }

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
      const pos=prev.nodeValue===ZW?0:prev.nodeValue.length;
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

    const send=()=>post({fields:els.map(serialize)});

    function cleanEmptyClozes(el){
      for(const sp of [...el.querySelectorAll('span.clz')]){
        if(!sp.textContent.replace(/\\u200B/g,'')&&!sp.querySelector('img')){
          if(activeClz===sp){clearActiveCloze();post({clozeClose:true})}
          sp.remove();
        }
      }
    }

    // Schwebender Auswahl-Knopf direkt über markiertem Text
    const selbar=document.createElement('div');selbar.id='selbar';
    const bNew=document.createElement('button');bNew.type='button';
    const bBrace=document.createElement('span');bBrace.className='brace';bBrace.textContent='{}';
    const bNewText=document.createElement('span');bNewText.textContent=ui.cloze||'Lücke';
    bNew.append(bBrace,bNewText);
    const bSep=document.createElement('span');bSep.className='sep';
    const bSame=document.createElement('button');bSame.type='button';bSame.className='sub';
    selbar.append(bNew,bSep,bSame);
    document.body.appendChild(selbar);

    function hideSelbar(){selbar.classList.remove('show')}
    function clearActiveCloze(){
      if(activeClz)activeClz.classList.remove('active');
      activeClz=null;
    }

    function openClozePop(sp){
      if(!data.cloze||!sp)return;
      hideSelbar();
      if(activeClz&&activeClz!==sp)activeClz.classList.remove('active');
      activeClz=sp;sp.classList.add('active');
      if(!sp.dataset.id)sp.dataset.id='c'+(nextId++);
      const cur=Math.max(1,+sp.dataset.c||1);
      const others=allClozeCounts(sp);
      const hasSiblings=(others.get(cur)||0)>0;
      const numSet=new Set([1,cur,...others.keys()]);
      const numbers=[...numSet].sort((a,b)=>a-b);
      const maxAll=Math.max(1,...numbers);
      const nextCard=hasSiblings?maxAll+1:0;
      const r=sp.getBoundingClientRect();
      post({
        clozePop:{
          id:sp.dataset.id,
          number:cur,
          hint:sp.dataset.h||'',
          numbers,
          nextCard,
          x:r.left,y:r.top,w:r.width,h:r.height
        }
      });
    }

    function findCloze(id){
      for(const e of els){const sp=e.querySelector(`span.clz[data-id="${id}"]`);if(sp)return sp}
      return null;
    }

    function setClozeNum(id,numStr){
      const sp=findCloze(id);if(!sp)return;
      const n=Math.max(1,+numStr||1);
      sp.dataset.c=String(n);sp.dataset.k=String((n-1)%6);
      send();openClozePop(sp);
    }

    function setClozeHint(id,hint){
      const sp=findCloze(id);if(!sp)return;
      sp.dataset.h=hint||'';
      send();
    }

    function removeCloze(id){
      const sp=findCloze(id);if(!sp)return;
      const field=sp.closest('.f');
      clearActiveCloze();
      const p=sp.parentNode;
      if(p){while(sp.firstChild)p.insertBefore(sp.firstChild,sp);sp.remove()}
      send();field?.focus();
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
        bSame.textContent=`+ ${ui.samePrefix||'Karte'} ${cur}`;
        bSep.style.display='';bSame.style.display='';
      }else{
        bSep.style.display='none';bSame.style.display='none';
      }
      selbar.classList.add('show');
      const bw=selbar.offsetWidth||90;
      const x=Math.max(bw/2+10,Math.min(window.innerWidth-bw/2-10,rect.left+rect.width/2));
      const y=rect.top>44?rect.top-8:rect.bottom+38;
      selbar.style.left=x+'px';selbar.style.top=y+'px';
    }

    bNew.addEventListener('mousedown',e=>e.preventDefault());
    bNew.addEventListener('click',()=>run('cloze',''));
    bSame.addEventListener('mousedown',e=>e.preventDefault());
    bSame.addEventListener('click',()=>run('cloze','same'));

    document.addEventListener('selectionchange',()=>{requestAnimationFrame(updateSelbar)});
    document.addEventListener('mousedown',e=>{
      if(!e.target.closest?.('span.clz')&&activeClz){clearActiveCloze();post({clozeClose:true})}
    });
    document.addEventListener('keydown',e=>{
      if(e.key==='Escape'&&activeClz){e.preventDefault();clearActiveCloze();post({clozeClose:true})}
    });
    window.addEventListener('scroll',()=>{hideSelbar();if(activeClz){clearActiveCloze();post({clozeClose:true})}},true);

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
    }
    function dropInsert(x,y,html){
      dropHover(-1,-1);
      const target=fieldAt(x,y);if(!target)return;
      last=target;target.focus();
      const sel=getSelection();
      if(document.caretRangeFromPoint){
        const r=document.caretRangeFromPoint(x,y);
        if(r&&target.contains(r.startContainer)){sel.removeAllRanges();sel.addRange(r)}
      }
      document.execCommand('insertHTML',false,html);
      send();
    }

    data.names.forEach((n,i)=>{
      const l=document.createElement('label');l.textContent=n;l.id='l'+i;
      const d=document.createElement('div');
      d.className='f';d.contentEditable='true';d.setAttribute('role','textbox');
      d.setAttribute('aria-multiline','true');d.setAttribute('aria-labelledby','l'+i);
      if(data.cloze&&i===0&&ui.placeholder)d.dataset.ph=ui.placeholder;
      d.innerHTML=parseCloze(data.values[i]||'');
      if(data.cloze)ensureAnchors(d);
      d.addEventListener('input',()=>{
        cleanEmptyClozes(d);
        if(data.cloze)ensureAnchors(d);
        send();
      });
      d.addEventListener('focus',()=>{last=d});
      d.addEventListener('click',e=>{
        const sp=e.target.closest?.('span.clz');
        if(sp&&d.contains(sp)){
          const sel=getSelection();
          if(!sel||sel.isCollapsed)openClozePop(sp);
          return;
        }
        // Klick rechts hinter der letzten Lücke im Feld: Cursor sauber dahinter setzen.
        if(e.target===d&&data.cloze){
          const spans=d.querySelectorAll('span.clz');
          if(spans.length){
            const lastSp=spans[spans.length-1],r=lastSp.getBoundingClientRect();
            if(e.clientX>=r.right&&e.clientY>=r.top-4&&e.clientY<=r.bottom+12){
              placeAfter(lastSp);
            }
          }
        }
      });
      d.addEventListener('keydown',e=>{
        if(e.key==='Tab'){e.preventDefault();clearActiveCloze();post({clozeClose:true});els[(i+(e.shiftKey?-1:1)+els.length)%els.length].focus();return}
        if(!data.cloze)return;
        const sel=getSelection();
        if(!sel||sel.rangeCount===0||!sel.isCollapsed)return;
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
      sp.className='clz';sp.dataset.id='c'+(nextId++);sp.dataset.c=String(n);sp.dataset.k=String((n-1)%6);sp.dataset.h='';
      if(r.collapsed){
        const z=document.createTextNode(ZW);sp.appendChild(z);
        r.insertNode(sp);
        ensureAnchors(last);
        const nr=document.createRange();nr.setStart(z,1);nr.collapse(true);
        sel.removeAllRanges();sel.addRange(nr);
      }else{
        const frag=r.extractContents();
        for(const old of [...frag.querySelectorAll('span.clz')]){
          const p=old.parentNode;while(old.firstChild)p.insertBefore(old.firstChild,old);old.remove();
        }
        sp.appendChild(frag);
        r.insertNode(sp);
        ensureAnchors(last);
        placeAfter(sp);
      }
      hideSelbar();send();
    }

    function run(name,value){
      if(!last)last=els[0];
      if(document.activeElement!==last)last.focus();
      if(name==='cloze'){wrapCloze(value==='same');return}
      else if(name==='math'){const s=getSelection().toString();document.execCommand('insertText',false,`\\\\(${s}\\\\)`)}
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
    @State private var popSize = CGSize(width: 224, height: 140)

    var body: some View {
        GeometryReader { box in
            ZStack(alignment: .topLeading) {
                FieldEditorWeb(controller: controller)
                if let cloze = controller.activeCloze {
                    let x = max(8, min(box.size.width - popSize.width - 8, cloze.rect.midX - popSize.width / 2))
                    let fitsBelow = cloze.rect.maxY + 8 + popSize.height < box.size.height - 8
                    let y = fitsBelow ? cloze.rect.maxY + 8 : max(8, cloze.rect.minY - popSize.height - 8)
                    ClozePopover(cloze: cloze, controller: controller)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { popSize = $0 }
                        .offset(x: x, y: y)
                }
            }
        }
    }
}

/// Natives Karto-Popover für eine angeklickte Lücke im selben Stil wie alle Menüs.
private struct ClozePopover: View {
    let cloze: ActiveCloze
    let controller: FieldEditorController
    @State private var hint = ""
    @State private var hoverRemove = false

    private var showCardPicker: Bool { cloze.numbers.count > 1 || cloze.nextCard > 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showCardPicker {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("Karte"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(cloze.numbers, id: \.self) { n in
                                CardNumPill(label: "\(n)", selected: n == cloze.number) {
                                    controller.updateClozeNumber(cloze.id, to: n)
                                }
                            }
                            if cloze.nextCard > 0 {
                                CardNumPill(label: "+ \(cloze.nextCard)", selected: false, muted: true) {
                                    controller.updateClozeNumber(cloze.id, to: cloze.nextCard)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 10)
            }
            TextField(L("Tipp (optional)"), text: $hint)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .padding(.horizontal, 9).padding(.vertical, 7)
                .background(.primary.opacity(0.055), in: .rect(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.08)))
                .padding(.horizontal, 8).padding(.top, showCardPicker ? 0 : 8).padding(.bottom, 6)
                .onSubmit { controller.closeClozePopover(refocus: true) }
                .onExitCommand { controller.closeClozePopover(refocus: true) }
                .onChange(of: hint) { _, value in
                    if value != cloze.hint { controller.updateClozeHint(cloze.id, to: value) }
                }
            Color.primary.opacity(0.1).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 5)
            Button { controller.removeCloze(cloze.id) } label: {
                HStack(spacing: 9) {
                    Icon(.delete, size: 15)
                    Text(L("Lücke entfernen")).font(.system(size: 13))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Theme.danger)
                .padding(.horizontal, 10).frame(height: 32)
                .background(hoverRemove ? Theme.danger.opacity(0.14) : .clear, in: .rect(cornerRadius: 10))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .onHover { hoverRemove = $0 }
        }
        .padding(5)
        .frame(width: 224)
        .background(Theme.menu)
        .clipShape(.rect(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
        .onAppear { hint = cloze.hint }
        .onChange(of: cloze.id) { _, _ in hint = cloze.hint }
    }
}

private struct CardNumPill: View {
    let label: String
    let selected: Bool
    var muted = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                .monospacedDigit()
                .foregroundStyle(selected ? Theme.canvas : muted ? .secondary : .primary)
                .padding(.horizontal, 9).frame(minWidth: 28, minHeight: 26, maxHeight: 26)
                .background(
                    selected ? Theme.solid : Color.primary.opacity(hover ? 0.1 : 0.055),
                    in: .rect(cornerRadius: 7)
                )
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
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
            tool(.formula, L("Formel"), "⌘M", "m") { controller.command("math") }
            tool(.picture, L("Bild oder Ton")) { controller.insertMedia() }
            if cloze { tool(.cloze, L("Lücke"), "⇧⌘C", "c", [.command, .shift]) { controller.command("cloze") } }
        }
    }
    private func tool(_ glyph: Glyph, _ name: String, _ keys: String = "", _ key: KeyEquivalent? = nil, _ modifiers: EventModifiers = .command, action: @escaping () -> Void) -> some View {
        IconButton(glyph, name, keys: keys, size: 16, action: action).keyboardShortcut(key.map { KeyboardShortcut($0, modifiers: modifiers) })
    }
}
