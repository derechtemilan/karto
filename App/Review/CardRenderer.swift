import AnkiCore
import Foundation

struct RenderedCard: Equatable {
    var question = ""
    var answer = ""
    var css = ""
    var ordinal = 0
    var questionAudio: [Anki_CardRendering_AVTag] = []
    var answerAudio: [Anki_CardRendering_AVTag] = []
    /// Erwartete Antwort, falls die Vorlage eine Eingabe verlangt.
    var expected: String?
}

enum CardRenderer {
    static func render(card id: Int64, library: Library) throws -> RenderedCard { try MainActor.assumeIsolated {
        var request = Anki_CardRendering_RenderExistingCardRequest()
        request.cardID = id
        let response = try library.client.renderExistingCard(request)
        let card = library.card(id)
        let note = card.flatMap { library.note($0.noteID) }
        return try build(response, ordinal: Int(card?.templateIdx ?? 0), note: note, library: library)
    } }

    static func render(note: Anki_Notes_Note, ordinal: Int, type: Anki_Notetypes_Notetype, library: Library) throws -> RenderedCard { try MainActor.assumeIsolated {
        var request = Anki_CardRendering_RenderUncommittedCardRequest()
        request.note = note
        request.cardOrd = UInt32(ordinal)
        let cloze = type.config.kind == .cloze
        guard let template = cloze ? type.templates.first : type.templates[safe: ordinal] else { return RenderedCard() }
        request.template = template
        request.fillEmpty = false
        return try build(library.client.renderUncommittedCard(request), ordinal: ordinal, note: note, library: library)
    } }

    @MainActor
    private static func build(_ response: Anki_CardRendering_RenderCardResponse, ordinal: Int, note: Anki_Notes_Note?, library: Library) throws -> RenderedCard {
        func text(_ nodes: [Anki_CardRendering_RenderedTemplateNode]) -> String {
            nodes.map { node in
                switch node.value {
                case .text(let text): text
                case .replacement(let field): field.currentText
                case nil: ""
                }
            }.joined()
        }
        func audio(_ html: String, question: Bool) throws -> (String, [Anki_CardRendering_AVTag]) {
            var request = Anki_CardRendering_ExtractAvTagsRequest()
            // Dateinamen mit %, # oder ? müssen kodiert sein, sonst findet der Browser sie nicht.
            var raw = Anki_Generic_String()
            raw.val = html.replacing(/(<(?:img|audio|video|source|object)\b[^>]*?\b(?:src|data)\s*=\s*["'])([^"']*%[^"']*)/.ignoresCase()) { match in
                let name = String(match.2)
                return match.1 + (name.contains("://") || name.hasPrefix("data:") ? name : name.replacingOccurrences(of: "%", with: "%25"))
            }
            request.text = try library.client.encodeIriPaths(raw).val; request.questionSide = question
            let result = try library.client.extractAvTags(request)
            return (result.text, result.avTags)
        }
        var card = RenderedCard(css: response.css, ordinal: ordinal)
        (card.question, card.questionAudio) = try audio(text(response.questionNodes), question: true)
        (card.answer, card.answerAudio) = try audio(text(response.answerNodes), question: false)
        if let match = card.question.firstMatch(of: /\[\[type:(.+?)\]\]/), let note {
            card.expected = expected(String(match.1), note: note, ordinal: ordinal, library: library)
        }
        return card
    }

    @MainActor
    private static func expected(_ spec: String, note: Anki_Notes_Note, ordinal: Int, library: Library) -> String? {
        var parts = spec.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        let name = parts.removeLast()
        guard let type = library.noteType(note.notetypeID),
              let index = type.fields.firstIndex(where: { $0.name == name }), let field = note.fields[safe: index] else { return nil }
        guard parts.contains("cloze") else { return field }
        var request = Anki_CardRendering_ExtractClozeForTypingRequest()
        request.text = field; request.ordinal = UInt32(ordinal + 1)
        return try? library.client.extractClozeForTyping(request).val
    }

    // MARK: HTML

    private static let typePattern = /\[\[type:.+?\]\]/

    static func page(_ card: RenderedCard, answer: Bool, typed: String?, library: Library, compact: Bool = false) -> String { MainActor.assumeIsolated {
        var html = answer ? card.answer : card.question
        if answer {
            var comparison = ""
            if let expected = card.expected {
                var request = Anki_CardRendering_CompareAnswerRequest()
                request.expected = expected; request.provided = typed ?? ""; request.combining = true
                comparison = (try? library.client.compareAnswer(request).val) ?? ""
            }
            html = html.replacing(typePattern, with: { _ in comparison })
        } else {
            html = html.replacing(typePattern, with: { _ in
                card.expected == nil ? "" : #"<input id="typeans" autofocus autocomplete="off" spellcheck="false">"#
            })
        }
        html = html.replacing(/\[anki:play:(q|a):(\d+)\]/, with: {
            #"<a class="karto-play" href="karto-play://\#($0.1)/\#($0.2)" aria-label="Abspielen"></a>"#
        })
        let stock = card.css.contains("font-family: arial") && card.css.count < 900
        // Mit Formeln bleibt die Karte unsichtbar, bis sie gesetzt sind. Sonst springt der Text beim Ersetzen.
        let waits = typesets(html)
        return """
        <!doctype html><html\(waits ? #" class="karto-wait""# : "")><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <meta http-equiv="Content-Security-Policy" content="default-src 'self' data: blob:; img-src * data: blob:; media-src * data: blob:; font-src * data:; style-src * 'unsafe-inline'; script-src 'self' 'unsafe-inline' 'unsafe-eval' https:; connect-src 'none'; form-action 'none'; frame-src https:">
        <style>\(baseCSS)</style><style>\(card.css)</style>\(stock ? "<style>\(stockCSS)</style>" : "")\(phoneCSS)\(compact ? "<style>\(compactCSS)</style>" : "")
        <script>\(bootJS)</script></head>
        <body class="card card\(card.ordinal + 1) \(platform)"><div id="qa">\(html)</div>
        \(formulas(html + card.css) ? #"<script src="/__karto/mathjax.js" async></script>"# : "")
        <script>document.getElementById('typeans')?.focus();
        \(answer ? "document.getElementById('answer')?.scrollIntoView({block:'nearest'});" : "")</script>
        </body></html>
        """
    } }

    private static func typesets(_ html: String) -> Bool { html.contains("\\(") || html.contains("\\[") }

    #if os(macOS)
    private static let platform = "mac", phoneCSS = ""
    private static func formulas(_ text: String) -> Bool { true }
    #else
    /// Dieselben Klassen wie in AnkiMobile, damit angepasste Vorlagen greifen.
    private static let platform = "mobile ios iphone"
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
    @media (prefers-color-scheme:dark){.cloze{color:#00b36b}}
    """

    /// Ankis Standardstil bekommt Kartos Typografie. Eigene Stile bleiben unangetastet.
    private static let stockCSS = """
    body.card{font-family:-apple-system,system-ui;font-size:24px;line-height:1.45;background:transparent;color:CanvasText}
    body.card{box-sizing:border-box;min-height:100vh;display:grid;align-content:safe center}body.card #qa{width:100%;max-width:680px;margin:0 auto}.card .cloze{color:#009a57}
    @media (prefers-color-scheme:dark){.card .cloze{color:#00b36b}}
    """

    /// Für Karten im Chat: nur so hoch wie der Inhalt und etwas kleiner.
    private static let compactCSS = "html{zoom:.82}body.card{min-height:0!important;padding:20px 22px!important;display:block!important}"

    private static let bootJS = """
    if(matchMedia('(prefers-color-scheme:dark)').matches)document.addEventListener('DOMContentLoaded',()=>document.body.classList.add('nightMode','night_mode'));
    window.kartoReady=()=>{if(window.kartoShown)return;window.kartoShown=1;document.documentElement.classList.remove('karto-wait');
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
    """
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
