import SwiftUI
import WebKit

/// Ein Bild von einer Karte, groß gezeigt.
struct Picture: Identifiable, Equatable {
    let id = UUID()
    /// Webansicht, aus der es stammt. Auf dem iPhone zeigt nur sie es an.
    let owner: ObjectIdentifier
    let media: URL
    let source: String
    var name = ""
    /// Abdeckungen einer Bildverdeckung. Ohne sie verriete das große Bild die Antwort.
    var masks = ""
    /// Grund und Farbfilter der Karte, sonst wäre ein durchsichtiges Bild auf Schwarz nicht zu lesen.
    var ground = "#fff", filter = "none"
    var width = 0.0, height = 0.0
}

/// Zeigt immer nur ein Bild. Die Seite dafür lädt einmal und bleibt dann liegen.
@MainActor @Observable
final class PictureStage: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    static let shared = PictureStage()
    private(set) var picture: Picture?
    @ObservationIgnored private(set) var web: WKWebView?
    @ObservationIgnored private var scheme: MediaScheme?
    @ObservationIgnored private var loaded = false

    func show(_ new: Picture) {
        prepare(new.media)
        picture = new
        fill()
    }
    func close() {
        guard picture != nil else { return }
        picture = nil
        // Bewegte Bilder laufen sonst unsichtbar weiter.
        web?.evaluateJavaScript("window.leeren?.()")
    }
    func zoom(by factor: Double) { web?.evaluateJavaScript("zoom(\(factor),innerWidth/2,innerHeight/2,true)") }
    func fit() { web?.evaluateJavaScript("passend()") }

    private func prepare(_ media: URL) {
        guard scheme?.media != media || web == nil else { return }
        let scheme = MediaScheme(media: media), config = WKWebViewConfiguration()
        config.setURLSchemeHandler(scheme, forURLScheme: "karto-card")
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(self, name: "bild")
        #if os(macOS)
        let web = PictureWeb(frame: .zero, configuration: config)
        web.setValue(false, forKey: "drawsBackground")
        #else
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false; web.backgroundColor = .clear; web.scrollView.backgroundColor = .clear
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.showsVerticalScrollIndicator = false; web.scrollView.showsHorizontalScrollIndicator = false
        web.allowsLinkPreview = false
        #endif
        web.navigationDelegate = self
        scheme.page = Self.page
        loaded = false
        self.scheme = scheme; self.web = web
        web.load(URLRequest(url: URL(string: "karto-card://card/?bild")!))
    }
    private func fill() {
        guard loaded, let picture else { return }
        #if os(iOS)
        web?.scrollView.setZoomScale(1, animated: false)
        #endif
        let values: [String: Any] = ["src": picture.source, "name": picture.name, "masks": picture.masks, "ground": picture.ground, "filter": picture.filter, "w": picture.width, "h": picture.height]
        guard let data = try? JSONSerialization.data(withJSONObject: values) else { return }
        web?.evaluateJavaScript("zeigen(\(String(decoding: data, as: UTF8.self)))")
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded = true; fill() }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { close() }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        action.request.url?.absoluteString == "karto-card://card/?bild" ? .allow : .cancel
    }

    #if os(macOS)
    private static let touch = "false"
    #else
    /// Auf dem iPhone zoomt und schiebt die Scrollansicht selbst.
    private static let touch = "true"
    #endif
    /// Nur das eigene Skript darf laufen. Abdeckungen kommen aus der Karte und werden als Markup eingesetzt.
    private static let page = """
    <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, minimum-scale=1, maximum-scale=8">
    <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src * data:; style-src 'unsafe-inline'; script-src 'nonce-karto'">
    <style>
    html,body{margin:0;height:100%;overflow:hidden;background:transparent;-webkit-user-select:none;-webkit-tap-highlight-color:transparent;cursor:\(touch == "true" ? "pointer" : "default")}
    #b{position:absolute;border-radius:4px;overflow:hidden;visibility:hidden;cursor:zoom-in} #b.da{visibility:visible} #b.gross{cursor:grab} #b.zieht{cursor:grabbing}
    #b.weich{transition:left .2s cubic-bezier(.2,.8,.2,1),top .2s cubic-bezier(.2,.8,.2,1),width .2s cubic-bezier(.2,.8,.2,1),height .2s cubic-bezier(.2,.8,.2,1)}
    @media (prefers-reduced-motion:reduce){#b.weich{transition:none}}
    #b img{display:block;width:100%;height:100%;-webkit-user-drag:none;pointer-events:none} #b svg{position:absolute;inset:0;width:100%;height:100%;pointer-events:none}
    </style></head><body><div id="b"></div><script nonce="karto">
    const b=document.getElementById('b'),touch=\(touch);let w=1,h=1,max=3,z=1,x=0,y=0,img=null;
    const setzen=weich=>{
      const rand=touch?0:56,f=Math.min((innerWidth-2*rand)/w,(innerHeight-2*rand)/h,max),W=w*f*z,H=h*f*z;
      const mx=Math.max(0,(W-innerWidth)/2+(z>1?rand:0)),my=Math.max(0,(H-innerHeight)/2+(z>1?rand:0));
      x=Math.min(mx,Math.max(-mx,x));y=Math.min(my,Math.max(-my,y));
      b.classList.toggle('weich',!!weich);b.classList.toggle('gross',z>1);
      Object.assign(b.style,{width:W+'px',height:H+'px',left:(innerWidth-W)/2+x+'px',top:(innerHeight-H)/2+y+'px'})};
    // Der Punkt unter dem Zeiger bleibt, wo er ist.
    window.zoom=(f,cx,cy,weich)=>{const n=Math.min(8,Math.max(1,z*f)),k=n/z,px=cx-innerWidth/2,py=cy-innerHeight/2;x=px-(px-x)*k;y=py-(py-y)*k;z=n;setzen(weich)};
    window.passend=()=>{z=1;x=y=0;setzen(true)};
    window.umschalten=(cx,cy)=>z>1?passend():zoom(2.5,cx,cy,true);
    window.leeren=()=>{b.className='';b.replaceChildren();img=null};
    window.zeigen=p=>{leeren();z=1;x=y=0;w=p.w||1;h=p.h||1;const neu=img=new Image();
      neu.onload=()=>{if(img!==neu)return;
        // Vektorbilder ohne eigene Größe behalten das Verhältnis von der Karte.
        if(neu.naturalWidth&&neu.naturalHeight&&!/\\.svg($|\\?)/i.test(p.src)){w=neu.naturalWidth;h=neu.naturalHeight}
        max=Math.max(3,p.w*3/w);b.innerHTML=p.masks||'';b.prepend(neu);b.style.background=p.ground;neu.style.filter=p.filter;b.classList.add('da');setzen()};
      neu.alt=p.name;neu.src=p.src};
    addEventListener('resize',()=>setzen());
    const zu=()=>webkit.messageHandlers.bild.postMessage(1);
    if(touch)addEventListener('click',e=>{if(!e.target.closest('#b'))zu()});
    else{let start=null;
      addEventListener('mousedown',e=>{if(e.button)return;e.preventDefault();start={x:e.clientX,y:e.clientY,ox:x,oy:y,drauf:!!e.target.closest('#b'),weit:false}});
      addEventListener('mousemove',e=>{if(!start)return;const dx=e.clientX-start.x,dy=e.clientY-start.y;if(!start.weit&&Math.hypot(dx,dy)<4)return;start.weit=true;
        if(z>1){b.classList.add('zieht');x=start.ox+dx;y=start.oy+dy;setzen()}});
      addEventListener('mouseup',e=>{const s=start;start=null;b.classList.remove('zieht');if(!s||s.weit)return;s.drauf?umschalten(e.clientX,e.clientY):zu()});
      addEventListener('wheel',e=>{e.preventDefault();if(e.metaKey||e.ctrlKey)zoom(Math.exp(-e.deltaY/200),e.clientX,e.clientY);else if(z>1){x-=e.deltaX;y-=e.deltaY;setzen()}},{passive:false})}
    </script></body></html>
    """
}

#if os(macOS)
/// Zoomt mit zwei Fingern und nimmt der Karte darunter nicht den Fokus weg.
private final class PictureWeb: WKWebView {
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func magnify(with event: NSEvent) { run("zoom(\(max(0.2, 1 + event.magnification)),", event) }
    override func smartMagnify(with event: NSEvent) { run("umschalten(", event) }
    private func run(_ call: String, _ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        evaluateJavaScript("\(call)\(point.x),\(isFlipped ? point.y : bounds.height - point.y))")
    }
}

private struct PictureWebView: NSViewRepresentable {
    let web: WKWebView
    func makeNSView(context: Context) -> WKWebView { web }
    func updateNSView(_ view: WKWebView, context: Context) {}
}

/// Liegt über dem ganzen Fenster, damit das Bild so groß wie möglich wird.
struct PictureLayer: View {
    private var stage: PictureStage { .shared }
    var body: some View {
        ZStack {
            if stage.picture != nil, let web = stage.web {
                ZStack {
                    Color.black.opacity(0.86)
                    PictureWebView(web: web)
                }
                .overlay(alignment: .topTrailing) { button(.close, L("Schließen"), "Esc") { stage.close() }.padding(12) }
                .overlay(alignment: .bottom) {
                    HStack(spacing: 6) {
                        button(.minus, L("Verkleinern"), "−") { stage.zoom(by: 1 / 1.5) }
                        button(.add, L("Vergrößern"), "+") { stage.zoom(by: 1.5) }
                    }
                    .padding(.bottom, 10)
                }
                .background { keys }
                .environment(\.colorScheme, .dark)
                .accessibilityAddTraits(.isModal)
                // Beim Schließen sofort weg: Die Webansicht gibt es nur einmal, ausblenden und neu öffnen kämen sich in die Quere.
                .transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
        }
        .animation(.easeOut(duration: 0.14), value: stage.picture == nil)
        .onChange(of: stage.picture == nil) { Tips.shared.clear() }
    }
    private func button(_ glyph: Glyph, _ name: String, _ keys: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Icon(glyph, size: 17).foregroundStyle(.white).frame(width: 36, height: 36)
                .background(.black.opacity(0.55), in: .circle).overlay(Circle().strokeBorder(.white.opacity(0.18))).contentShape(.circle)
        }
        .buttonStyle(.plain).accessibilityLabel(name).tip(name, keys)
    }
    /// Esc und die Leertaste schließen wie in der Übersicht des Finders.
    private var keys: some View {
        ZStack {
            Button("") { stage.close() }.keyboardShortcut(.cancelAction)
            Button("") { stage.close() }.keyboardShortcut(.space, modifiers: [])
            Button("") { stage.zoom(by: 1.5) }.keyboardShortcut("+", modifiers: [])
            Button("") { stage.zoom(by: 1 / 1.5) }.keyboardShortcut("-", modifiers: [])
            Button("") { stage.fit() }.keyboardShortcut("0", modifiers: [])
        }
        .opacity(0).accessibilityHidden(true)
    }
}
#else
private struct PictureWebView: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

extension View {
    /// Zeigt Bilder dieser Karte groß an, sobald eines angetippt wird.
    func showsPictures(of controller: CardWebController?) -> some View { modifier(PictureCover(owner: controller.map(ObjectIdentifier.init))) }
}

private struct PictureCover: ViewModifier {
    let owner: ObjectIdentifier?
    private var stage: PictureStage { .shared }
    func body(content: Content) -> some View {
        content.fullScreenCover(item: Binding { stage.picture?.owner == owner ? stage.picture : nil } set: { if $0 == nil { stage.close() } }) { _ in
            ZStack {
                Color.black
                if let web = stage.web { PictureWebView(web: web) }
            }
            .ignoresSafeArea()
            .overlay(alignment: .topTrailing) {
                Button { stage.close() } label: { Icon(.close, size: 22).frame(width: 44, height: 44).contentShape(.circle) }
                    .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).padding(.horizontal, 16).padding(.top, 4)
                    .accessibilityLabel("Schließen")
            }
            .environment(\.colorScheme, .dark)
            .statusBarHidden()
        }
    }
}
#endif
