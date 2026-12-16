import Foundation

enum CardRenderer {
    @MainActor static func render(card id: Int64, library: Library) throws -> RenderedCard { try library.core.render(card: id) }

    // MARK: HTML

    private static let typePattern = /\[\[type:.+?\]\]/

    static func bodyHTML(_ card: RenderedCard, answer: Bool, typed: String?, library: Library) -> String { MainActor.assumeIsolated {
        var html = answer ? card.answer : card.question
        if answer {
            var comparison = ""
            if let expected = card.expected { comparison = (try? library.core.compare(expected: expected, typed: typed ?? "")) ?? "" }
            html = html.replacing(typePattern, with: { _ in comparison })
        } else {
            html = html.replacing(typePattern, with: { _ in
                card.expected == nil ? "" : #"<input id="typeans" autofocus autocomplete="off" spellcheck="false">"#
            })
        }
        return html.replacing(/\[anki:play:(q|a):(\d+)\]/, with: {
            #"<a class="karto-play" href="karto-play://\#($0.1)/\#($0.2)" aria-label="Abspielen"></a>"#
        })
    } }

    static func page(_ card: RenderedCard, answer: Bool, typed: String?, library: Library, compact: Bool = false) -> String { MainActor.assumeIsolated {
        let html = bodyHTML(card, answer: answer, typed: typed, library: library)
        let stock = card.css.contains("font-family: arial") && card.css.count < 900
        // Mit Formeln bleibt die Karte unsichtbar, bis sie gesetzt sind. Sonst springt der Text beim Ersetzen.
        let waits = typesets(html)
        return """
        <!doctype html><html\(waits ? #" class="karto-wait""# : "")><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <meta http-equiv="Content-Security-Policy" content="default-src 'self' data: blob:; img-src * data: blob:; media-src * data: blob:; font-src * data:; style-src * 'unsafe-inline'; script-src 'self' 'unsafe-inline' 'unsafe-eval' https:; connect-src 'none'; form-action 'none'; frame-src https:">
        <style>\(baseCSS)</style><style>\(card.css)</style>\(stock ? "<style>\(stockCSS)</style>" : "")\(phoneCSS)\(compact ? "<style>\(compactCSS)</style>" : "")
        <script>\(bootJS)</script>\(compact ? "<script>\(compactJS)</script>" : "")</head>
        <body class="card card\(card.ordinal + 1) \(platform)"><div id="qa">\(html)</div>
        \(formulas(html + card.css) ? #"<script src="/__karto/mathjax.js" async></script>"# : "")
        \(compact ? "" : """
        <script>document.getElementById('typeans')?.focus();
        \(answer ? "document.getElementById('answer')?.scrollIntoView({block:'nearest'});" : "")</script>
        """)
        </body></html>
        """
    } }

    private static func typesets(_ html: String) -> Bool { html.contains("\\(") || html.contains("\\[") }

    #if os(macOS)
    private static let platform = "mac", phoneCSS = ""
    private static let pictureClicks = """
    document.addEventListener('click',e=>{if(!e.defaultPrevented&&!e.button)kartoOpen(e.target)});
    document.addEventListener('mouseover',e=>document.documentElement.classList.toggle('karto-lupe',!!kartoPicture(e.target)));
    """
    private static func formulas(_ text: String) -> Bool { true }
    #else
    /// Dieselben Klassen wie in AnkiMobile, damit angepasste Vorlagen greifen.
    private static let platform = "mobile ios iphone"
    /// Auf dem iPhone entscheidet `tapped`, wem ein Tippen gilt.
    private static let pictureClicks = ""
    /// Das Formelskript ist groß. Auf dem iPhone kommt es nur mit, wenn es etwas zu setzen gibt oder die Vorlage es selbst benutzt.
    private static func formulas(_ text: String) -> Bool { ["\\(", "\\[", "MathJax", "<script"].contains { text.contains($0) } }
    private static let phoneCSS = """
    <style>html{box-sizing:border-box;padding:var(--top,0px) 0 var(--bottom,0px);scroll-padding:var(--top,0px) 0 var(--bottom,0px);-webkit-text-size-adjust:100%}
    body{padding:20px 22px;margin:0}body.card{min-height:calc(100vh - var(--top,0px) - var(--bottom,0px))}
    html,body{-webkit-tap-highlight-color:transparent}table{max-width:100%}pre{white-space:pre-wrap}#typeans{font-size:max(16px,1em)}</style>
    """
    #endif
    private static let baseCSS = """
    html{color-scheme:light dark;background:transparent}
    body{margin:0;padding:40px 32px;box-sizing:border-box;overflow-wrap:break-word;-webkit-font-smoothing:antialiased}
    #qa{max-width:860px;margin:0 auto;transition:opacity .14s ease-out} .karto-wait #qa{opacity:0}
    img{max-width:100%;height:auto} hr#answer{border:0;border-top:1px solid rgba(128,128,128,.28);margin:28px 0}
    #typeans{font:inherit;text-align:center;width:min(420px,90%);padding:10px 14px;border-radius:10px;border:1px solid rgba(128,128,128,.4);background:rgba(128,128,128,.06);color:inherit;outline:none}
    #typeans:focus{border-color:#009a57} code#typeans{display:inline-block;border:0}
    .typeGood{background:#009a5733}.typeBad{background:#c8403a40}.typeMissed{background:#8883}
    .cloze{font-weight:600;color:#009a57}
    .karto-play{display:inline-flex;width:36px;height:36px;border-radius:50%;background:rgba(128,128,128,.16);vertical-align:middle;margin:4px;align-items:center;justify-content:center}
    .karto-play:after{content:"";border-left:11px solid currentColor;border-top:7px solid transparent;border-bottom:7px solid transparent;margin-left:3px;opacity:.75}
    #image-occlusion-container{position:relative;display:inline-block;max-width:100%}
    #image-occlusion-container canvas{display:none} #image-occlusion-container svg{position:absolute;inset:0;width:100%;height:100%}
    button#toggle{font:13px -apple-system;padding:6px 14px;margin-top:14px;border:0;border-radius:8px;background:rgba(128,128,128,.16);color:inherit}
    .karto-lupe img,.karto-lupe #image-occlusion-container svg{cursor:zoom-in}
    @media (prefers-color-scheme:dark){.cloze{color:#00b36b}}
    """

    /// Ankis Standardstil bekommt Kartos Typografie. Eigene Stile bleiben unangetastet.
    private static let stockCSS = """
    body.card{font-family:-apple-system,system-ui;font-size:24px;line-height:1.45;background:transparent;color:CanvasText}
    body.card{box-sizing:border-box;min-height:100vh;display:grid;align-content:safe center}body.card #qa{width:100%;max-width:680px;margin:0 auto}.card .cloze{color:#009a57}
    @media (prefers-color-scheme:dark){.card .cloze{color:#00b36b}}
    """

    /// Für Karten im Chat: nur so hoch wie der Inhalt, ohne Scrollen oder abgeschnittene Ränder.
    private static let compactCSS = "html{height:auto!important;min-height:0!important;overflow:hidden!important}body.card{height:auto!important;min-height:0!important;margin:0!important;padding:18px 20px!important;display:flow-root!important}body.card #qa{max-width:none!important}"

    private static let compactJS = """
    window.kartoMeasure=()=>{const b=document.body;if(!b)return;window.scrollTo(0,0);const r=b.getBoundingClientRect();let y=r.bottom;
      const q=document.getElementById('qa');if(q)y=Math.max(y,q.getBoundingClientRect().bottom+parseFloat(getComputedStyle(b).paddingBottom||'0'));
      const h=Math.ceil(y-r.top);if(h>0)window.webkit?.messageHandlers?.kartoHeight?.postMessage(h)};
    document.addEventListener('DOMContentLoaded',()=>{window.kartoMeasure();if(window.ResizeObserver){const ro=new ResizeObserver(window.kartoMeasure);
      if(document.body)ro.observe(document.body);const q=document.getElementById('qa');if(q)ro.observe(q)}});
    """

    private static let bootJS = """
    if(matchMedia('(prefers-color-scheme:dark)').matches)document.addEventListener('DOMContentLoaded',()=>document.body.classList.add('nightMode','night_mode'));
    window.kartoReady=()=>{if(window.kartoShown)return;window.kartoShown=1;window.kartoMeasure?.();document.documentElement.classList.remove('karto-wait');
      let sent=0;const post=()=>{if(!sent){sent=1;window.webkit?.messageHandlers?.kartoReady?.postMessage(1)}};requestAnimationFrame(post);setTimeout(post,60)};
    if(document.documentElement.classList.contains('karto-wait'))setTimeout(window.kartoReady,1500);else document.addEventListener('DOMContentLoaded',window.kartoReady);
    window.MathJax={tex:{inlineMath:[['\\\\(','\\\\)']],displayMath:[['\\\\[','\\\\]']],processEscapes:false},svg:{fontCache:'local'},options:{enableMenu:false},
      startup:{pageReady:()=>MathJax.startup.defaultPageReady().then(window.kartoReady,window.kartoReady)}};
    window.pycmd=window.bridgeCommand=()=>{};window.onUpdateHook=[];window.onShownHook=[];
    window.anki={imageOcclusion:{setup(){const run=()=>{
      const box=document.getElementById('image-occlusion-container');if(!box)return;box.querySelector('svg')?.remove();
      const ns='http://www.w3.org/2000/svg',svg=document.createElementNS(ns,'svg');svg.setAttribute('viewBox','0 0 1 1');svg.setAttribute('preserveAspectRatio','none');
      const back=!!document.getElementById('toggle');
      document.querySelectorAll('.cloze[data-shape],.cloze-inactive[data-shape],.cloze-highlight[data-shape]').forEach(e=>{
        const d=e.dataset,active=e.classList.contains('cloze'),lit=e.classList.contains('cloze-highlight');
        if(e.classList.contains('cloze-inactive')&&(d.occludeinactive!=='1'))return;
        let s;const n=k=>parseFloat(d[k]||0);
        if(d.shape==='rect'){s=document.createElementNS(ns,'rect');s.setAttribute('x',n('left'));s.setAttribute('y',n('top'));s.setAttribute('width',n('width'));s.setAttribute('height',n('height'))}
        else if(d.shape==='ellipse'){s=document.createElementNS(ns,'ellipse');s.setAttribute('cx',n('left')+n('rx'));s.setAttribute('cy',n('top')+n('ry'));s.setAttribute('rx',n('rx'));s.setAttribute('ry',n('ry'))}
        else if(d.shape==='polygon'){s=document.createElementNS(ns,'polygon');s.setAttribute('points',d.points)}
        else return;
        s.setAttribute('fill',lit?'none':active?'#009a57':'#9aa5a3');s.setAttribute('stroke',lit?'#009a57':'#fff');s.setAttribute('stroke-width',lit?2.5:1);s.setAttribute('vector-effect','non-scaling-stroke');
        if(!lit)s.classList.add('mask');svg.append(s)});
      box.append(svg);document.getElementById('toggle')?.addEventListener('click',()=>svg.querySelectorAll('.mask').forEach(m=>m.style.display=m.style.display?'':'none'))};
      document.readyState==='loading'?document.addEventListener('DOMContentLoaded',run):run()}}};
    // Ein Bild, das sich groß zeigen lässt. Kleine Symbole und Bilder mit eigener Aufgabe bleiben, wie sie sind.
    window.kartoPicture=e=>{const img=e?.closest?.('img')??(e?.closest?.('button')?null:e?.closest?.('#image-occlusion-container')?.querySelector('img'));
      if(!img||img.closest('a,button,label,summary,[onclick],[role=button]')||!img.complete||!img.naturalWidth||/^blob:/.test(img.currentSrc))return null;
      const r=img.getBoundingClientRect();return Math.max(r.width,r.height)>=48?img:null};
    window.kartoOpen=e=>{const img=kartoPicture(e);if(!img)return false;const clear=c=>/, 0\\)$|transparent/.test(c);let p=img;
      while(p&&clear(getComputedStyle(p).backgroundColor))p=p.parentElement;
      window.webkit?.messageHandlers?.kartoPicture?.postMessage({src:img.currentSrc||img.src,name:img.alt,w:img.offsetWidth,h:img.offsetHeight,filter:getComputedStyle(img).filter,
        ground:p?getComputedStyle(p).backgroundColor:matchMedia('(prefers-color-scheme:dark)').matches?'#1e1e1e':'#fff',
        masks:img.closest('#image-occlusion-container')?.querySelector('svg')?.outerHTML??''});return true};
    \(pictureClicks)
    window.kartoSwap=(html)=>{const qa=document.getElementById('qa');if(!qa)return false;
      // Bilder, die gleich bleiben, ziehen mit um. Neu geladen würden sie flackern.
      const t=document.createElement('template');t.innerHTML=html;t.content.querySelectorAll('script').forEach(s=>s.remove());
      const old=[...qa.querySelectorAll('img')];
      for(const img of t.content.querySelectorAll('img')){const i=old.findIndex(o=>o.isEqualNode(img));if(i>=0)img.replaceWith(old.splice(i,1)[0])}
      qa.replaceChildren(t.content);
      if(document.getElementById('image-occlusion-container'))window.anki?.imageOcclusion?.setup();
      if(window.MathJax?.typesetPromise&&(html.includes('\\\\(')||html.includes('\\\\[')))MathJax.typesetPromise([qa]);
      return true};
    """
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
