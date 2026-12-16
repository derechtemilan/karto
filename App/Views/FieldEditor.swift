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
    /// Wird ausgelöst, wenn der Nutzer bei einem normalen Typ eine Lücke anlegt und die Ansicht auf „Lückentext“ wechseln kann.
    var onRequestCloze: (() -> Void)?
    private var loadedKey = ""
    private var nonce = UUID().uuidString

    private let large: Bool
    init(library: Library, large: Bool = false) {
        self.library = library; self.large = large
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

    func load(names: [String], values: [String], key: String, cloze: Bool = false, canSwitchToCloze: Bool = false) {
        guard key != loadedKey else { return }
        loadedKey = key
        nonce = UUID().uuidString
        let payload: [String: Any] = [
            "names": names,
            "values": values,
            "cloze": cloze,
            "canCloze": cloze || canSwitchToCloze,
            "ui": [
                "placeholder": L("Text eingeben und ein Wort markieren, um eine Lücke zu erstellen …"),
                "cloze": L("Lücke"),
                "samePrefix": L("Zu Karte"),
                "card": L("Karte"),
                "hint": L("Tipp (optional)"),
                "remove": L("Lücke entfernen"),
                "newCard": L("Neue Karte"),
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
        if body["switchCloze"] as? Bool == true { onRequestCloze?() }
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
      --c0:#2563eb;--c0b:rgba(37,99,235,.12);--c0r:rgba(37,99,235,.28);
      --c1:#059669;--c1b:rgba(5,150,105,.12);--c1r:rgba(5,150,105,.28);
      --c2:#d97706;--c2b:rgba(217,119,6,.14);--c2r:rgba(217,119,6,.3);
      --c3:#7c3aed;--c3b:rgba(124,58,237,.12);--c3r:rgba(124,58,237,.28);
      --c4:#db2777;--c4b:rgba(219,39,119,.12);--c4r:rgba(219,39,119,.28);
      --c5:#0891b2;--c5b:rgba(8,145,178,.12);--c5r:rgba(8,145,178,.28);
    }
    @media (prefers-color-scheme:dark){
      :root{
        --line:#2f2f2f;--face:#252525;--pop:#2d2d2d;--pop-line:rgba(255,255,255,.12);
        --c0:#60a5fa;--c0b:rgba(96,165,250,.18);--c0r:rgba(96,165,250,.38);
        --c1:#34d399;--c1b:rgba(52,211,153,.18);--c1r:rgba(52,211,153,.38);
        --c2:#fbbf24;--c2b:rgba(251,191,36,.18);--c2r:rgba(251,191,36,.38);
        --c3:#a78bfa;--c3b:rgba(167,139,250,.18);--c3r:rgba(167,139,250,.38);
        --c4:#f472b6;--c4b:rgba(244,114,182,.18);--c4r:rgba(244,114,182,.38);
        --c5:#22d3ee;--c5b:rgba(34,211,238,.18);--c5r:rgba(34,211,238,.38);
      }
    }
    body{margin:0;padding:2px 24px 8px;font:15px/1.55 -apple-system;background:transparent;color:CanvasText;cursor:default}
    label{display:block;font-size:12px;font-weight:600;margin:14px 0 6px;opacity:.62}
    label:first-of-type{margin-top:0}
    .f{position:relative;min-height:24px;max-height:280px;overflow:auto;padding:9px 12px;border-radius:9px;border:1px solid var(--line);background:var(--face);outline:none;cursor:text}
    .f:focus{border-color:color-mix(in srgb,CanvasText 32%,transparent)}
    .f[data-ph]:empty::before{content:attr(data-ph);opacity:.38;pointer-events:none}
    img{max-width:100%;max-height:200px;border-radius:4px}

    /* Farbige Lücken-Pille im Editor (reines HTML, Cursor bleibt frei) */
    .clz{
      --fg:var(--c0);--bg:var(--c0b);--br:var(--c0r);
      display:inline;padding:1px 6px 2px 3px;margin:0 1px;border-radius:6px;
      background:var(--bg);box-shadow:inset 0 0 0 1px var(--br);
      -webkit-box-decoration-break:clone;box-decoration-break:clone;
      cursor:pointer;transition:background .12s,box-shadow .12s;
    }
    .clz[data-k="1"]{--fg:var(--c1);--bg:var(--c1b);--br:var(--c1r)}
    .clz[data-k="2"]{--fg:var(--c2);--bg:var(--c2b);--br:var(--c2r)}
    .clz[data-k="3"]{--fg:var(--c3);--bg:var(--c3b);--br:var(--c3r)}
    .clz[data-k="4"]{--fg:var(--c4);--bg:var(--c4b);--br:var(--c4r)}
    .clz[data-k="5"]{--fg:var(--c5);--bg:var(--c5b);--br:var(--c5r)}
    .clz.active{box-shadow:inset 0 0 0 1.5px var(--fg)}
    .clz::before{
      content:attr(data-c);display:inline-flex;align-items:center;justify-content:center;
      min-width:16px;height:16px;padding:0 4px;margin-right:5px;border-radius:4px;
      background:var(--fg);color:#fff;font-size:10.5px;font-weight:700;line-height:1;
      vertical-align:1px;font-variant-numeric:tabular-nums;
    }
    @media (prefers-color-scheme:dark){.clz::before{color:#111}}
    .clz[data-h]:not([data-h=""])::after{
      content:" · " attr(data-h);font-size:.82em;opacity:.62;font-style:italic;
    }

    /* Schwebender Auswahl-Knopf direkt über markiertem Text */
    #selbar{
      position:fixed;z-index:20;display:none;align-items:center;gap:2px;
      padding:3px;border-radius:10px;background:var(--pop);
      border:1px solid var(--pop-line);box-shadow:0 8px 22px rgba(0,0,0,.18);
      transform:translate(-50%,-100%);
    }
    #selbar.show{display:flex}
    #selbar button{
      appearance:none;border:0;background:transparent;color:CanvasText;
      font:500 12.5px/1 -apple-system;padding:6px 10px;border-radius:7px;cursor:pointer;
      display:inline-flex;align-items:center;gap:5px;white-space:nowrap;
    }
    #selbar button:hover{background:color-mix(in srgb,CanvasText 9%,transparent)}
    #selbar .dot{width:7px;height:7px;border-radius:99px;background:var(--c0);display:inline-block}
    #selbar .sep{width:1px;height:16px;background:var(--pop-line);margin:0 1px}

    /* Popover beim Klick auf eine bestehende Lücke */
    #pop{
      position:fixed;z-index:30;display:none;flex-direction:column;gap:10px;
      width:248px;padding:12px;border-radius:13px;background:var(--pop);
      border:1px solid var(--pop-line);box-shadow:0 12px 30px rgba(0,0,0,.22);
      font:13px/1.35 -apple-system;
    }
    #pop.show{display:flex}
    #pop .row-label{font-size:11px;font-weight:600;opacity:.55;margin-bottom:4px}
    #pop .nums{display:flex;flex-wrap:wrap;gap:5px}
    #pop .num{
      appearance:none;border:1px solid var(--pop-line);background:transparent;color:CanvasText;
      min-width:28px;height:26px;padding:0 8px;border-radius:7px;font:600 12px/1 -apple-system;
      cursor:pointer;font-variant-numeric:tabular-nums;display:inline-flex;align-items:center;justify-content:center;gap:4px;
    }
    #pop .num:hover{background:color-mix(in srgb,CanvasText 7%,transparent)}
    #pop .num.on{border-color:transparent;color:#fff}
    @media (prefers-color-scheme:dark){#pop .num.on{color:#111}}
    #pop .num.add{font-weight:500;opacity:.75}
    #pop input{
      width:100%;box-sizing:border-box;padding:6px 9px;border-radius:8px;
      border:1px solid var(--line);background:var(--face);color:CanvasText;
      font:13px/1.3 -apple-system;outline:none;
    }
    #pop input:focus{border-color:color-mix(in srgb,CanvasText 36%,transparent)}
    #pop .foot{display:flex;justify-content:space-between;align-items:center;padding-top:2px}
    #pop .rm{
      appearance:none;border:0;background:transparent;color:#dc2626;
      font:500 12.5px/1 -apple-system;padding:5px 8px;margin-left:-8px;border-radius:7px;cursor:pointer;
    }
    #pop .rm:hover{background:rgba(220,38,38,.12)}
    @media (prefers-color-scheme:dark){#pop .rm{color:#f87171}}
    """
    /// Für die Seite „Neue Karte“: die ersten beiden Felder groß und ruhig.
    private static let largeCSS = """
    body{font-size:17px;line-height:1.55}.f{padding:14px 16px;border-radius:14px;max-height:none}.f:nth-of-type(1),.f:nth-of-type(2){min-height:88px}label{font-weight:500;font-size:12.5px;margin:18px 2px 7px}
    """
    private static let js = """
    let last=null,activeClz=null;
    const post=m=>webkit.messageHandlers.karto.postMessage(m);
    const els=[];
    const ui=data.ui||{};
    const COLORS=['var(--c0)','var(--c1)','var(--c2)','var(--c3)','var(--c4)','var(--c5)'];
    const colorOf=n=>COLORS[(Math.max(1,+n)-1)%6];
    const escAttr=s=>String(s).replace(/&/g,'&amp;').replace(/"/g,'&quot;').replace(/</g,'&lt;');
    const decHTML=s=>{const t=document.createElement('textarea');t.innerHTML=s;return t.value};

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
              out+=`<span class="clz" data-c="${n}" data-k="${(n-1)%6}" data-h="${escAttr(hint)}">${ans}</span>`;
              i=end+2;continue;
            }
          }
        }
        out+=ch;i++;
      }
      return out;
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
          if(activeClz===sp)hidePop();
          sp.remove();
        }
      }
    }

    // Schwebender Auswahl-Knopf + Lücken-Popover anlegen
    const selbar=document.createElement('div');selbar.id='selbar';
    const bNew=document.createElement('button');bNew.type='button';
    const bDot=document.createElement('span');bDot.className='dot';
    const bNewText=document.createElement('span');bNewText.textContent=ui.cloze||'Lücke';
    bNew.append(bDot,bNewText);
    const bSep=document.createElement('span');bSep.className='sep';
    const bSame=document.createElement('button');bSame.type='button';
    selbar.append(bNew,bSep,bSame);
    document.body.appendChild(selbar);

    const pop=document.createElement('div');pop.id='pop';
    const popCardLabel=document.createElement('div');popCardLabel.className='row-label';popCardLabel.textContent=ui.card||'Karte';
    const popNums=document.createElement('div');popNums.className='nums';
    const popHintWrap=document.createElement('div');
    const popHintLabel=document.createElement('div');popHintLabel.className='row-label';popHintLabel.textContent=ui.hint||'Tipp (optional)';
    const popHint=document.createElement('input');popHint.type='text';popHint.placeholder=ui.hint||'Tipp (optional)';
    popHintWrap.append(popHintLabel,popHint);
    const popFoot=document.createElement('div');popFoot.className='foot';
    const popRm=document.createElement('button');popRm.type='button';popRm.className='rm';popRm.textContent=ui.remove||'Lücke entfernen';
    popFoot.append(popRm);
    pop.append(popCardLabel,popNums,popHintWrap,popFoot);
    document.body.appendChild(pop);

    function hideSelbar(){selbar.classList.remove('show')}
    function hidePop(){
      if(activeClz)activeClz.classList.remove('active');
      activeClz=null;pop.classList.remove('show');
    }

    function showPop(sp){
      if(!data.cloze)return;
      hideSelbar();
      if(activeClz&&activeClz!==sp)activeClz.classList.remove('active');
      activeClz=sp;sp.classList.add('active');
      const cur=Math.max(1,+sp.dataset.c||1);
      const used=allUsedNumbers();
      if(!used.includes(cur))used.push(cur);
      used.sort((a,b)=>a-b);
      popNums.innerHTML='';
      for(const n of used){
        const btn=document.createElement('button');btn.type='button';btn.className='num'+(n===cur?' on':'');
        btn.textContent=String(n);
        if(n===cur){btn.style.background=colorOf(n)}
        else{btn.style.color=colorOf(n)}
        btn.addEventListener('mousedown',e=>e.preventDefault());
        btn.addEventListener('click',()=>{
          sp.dataset.c=String(n);sp.dataset.k=String((n-1)%6);
          send();showPop(sp);
        });
        popNums.appendChild(btn);
      }
      const next=used.length?Math.max(...used)+1:1;
      const add=document.createElement('button');add.type='button';add.className='num add';add.textContent=`+ ${next}`;add.title=ui.newCard||'';
      add.addEventListener('mousedown',e=>e.preventDefault());
      add.addEventListener('click',()=>{
        sp.dataset.c=String(next);sp.dataset.k=String((next-1)%6);
        send();showPop(sp);
      });
      popNums.appendChild(add);
      popHint.value=sp.dataset.h||'';
      pop.classList.add('show');
      const r=sp.getBoundingClientRect(),pw=pop.offsetWidth||248,ph=pop.offsetHeight||150;
      const x=Math.max(10,Math.min(window.innerWidth-pw-10,r.left+r.width/2-pw/2));
      const below=r.bottom+8+ph<window.innerHeight-8;
      const y=below?r.bottom+8:Math.max(10,r.top-ph-8);
      pop.style.left=x+'px';pop.style.top=y+'px';
    }

    popHint.addEventListener('input',()=>{
      if(!activeClz)return;
      activeClz.dataset.h=popHint.value;
      send();
    });
    popHint.addEventListener('keydown',e=>{
      if(e.key==='Enter'||e.key==='Escape'){e.preventDefault();const el=activeClz?.closest('.f');hidePop();el?.focus()}
    });
    popRm.addEventListener('mousedown',e=>e.preventDefault());
    popRm.addEventListener('click',()=>{
      if(!activeClz)return;
      const sp=activeClz,field=sp.closest('.f');
      hidePop();
      const p=sp.parentNode;
      if(p){while(sp.firstChild)p.insertBefore(sp.firstChild,sp);sp.remove()}
      send();field?.focus();
    });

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
      // Schon innerhalb einer Lücke: keinen doppelten Auswahl-Knopf zeigen.
      const anc=r.commonAncestorContainer.nodeType===1?r.commonAncestorContainer:r.commonAncestorContainer.parentElement;
      if(anc?.closest?.('span.clz')){hideSelbar();return}
      const rect=r.getBoundingClientRect();
      if(rect.width===0&&rect.height===0){hideSelbar();return}
      const used=allUsedNumbers();
      const next=used.length?Math.max(...used)+1:1;
      bDot.style.background=colorOf(next);
      if(data.cloze&&used.length>0){
        const cur=Math.max(...used);
        bSame.textContent=`+ ${ui.samePrefix||'Zu Karte'} ${cur}`;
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
      if(!pop.contains(e.target)&&!e.target.closest?.('span.clz'))hidePop();
    });
    document.addEventListener('keydown',e=>{
      if(e.key==='Escape'&&pop.classList.contains('show')){e.preventDefault();hidePop()}
    });
    window.addEventListener('scroll',()=>{hideSelbar();hidePop()},true);

    data.names.forEach((n,i)=>{
      const l=document.createElement('label');l.textContent=n;l.id='l'+i;
      const d=document.createElement('div');
      d.className='f';d.contentEditable='true';d.setAttribute('role','textbox');
      d.setAttribute('aria-multiline','true');d.setAttribute('aria-labelledby','l'+i);
      if(data.cloze&&i===0&&ui.placeholder)d.dataset.ph=ui.placeholder;
      d.innerHTML=parseCloze(data.values[i]||'');
      d.addEventListener('input',()=>{cleanEmptyClozes(d);send()});
      d.addEventListener('focus',()=>{last=d});
      d.addEventListener('click',e=>{
        const sp=e.target.closest?.('span.clz');
        if(sp&&d.contains(sp)){
          const sel=getSelection();
          if(!sel||sel.isCollapsed)showPop(sp);
        }
      });
      d.addEventListener('keydown',e=>{
        if(e.key==='Tab'){e.preventDefault();hidePop();els[(i+(e.shiftKey?-1:1)+els.length)%els.length].focus()}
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
      if(inside){showPop(inside);return}
      const sp=document.createElement('span');
      sp.className='clz';sp.dataset.c=String(n);sp.dataset.k=String((n-1)%6);sp.dataset.h='';
      if(r.collapsed){
        const z=document.createTextNode('\\u200B');sp.appendChild(z);
        r.insertNode(sp);
        const nr=document.createRange();nr.setStart(z,1);nr.collapse(true);
        sel.removeAllRanges();sel.addRange(nr);
      }else{
        const frag=r.extractContents();
        for(const old of [...frag.querySelectorAll('span.clz')]){
          const p=old.parentNode;while(old.firstChild)p.insertBefore(old.firstChild,old);old.remove();
        }
        sp.appendChild(frag);
        r.insertNode(sp);
        const after=document.createTextNode('');
        sp.parentNode.insertBefore(after,sp.nextSibling);
        const nr=document.createRange();nr.setStart(after,0);nr.collapse(true);
        sel.removeAllRanges();sel.addRange(nr);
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

struct FieldEditor: NSViewRepresentable {
    let controller: FieldEditorController
    func makeNSView(context: Context) -> WKWebView { controller.web }
    func updateNSView(_ view: WKWebView, context: Context) {}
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
