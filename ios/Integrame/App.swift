// Integrame for iPad: the solver web app in a full-screen web view.
// The Apple Pencil is read natively and passed to the page (window.nativePen), because
// Safari/WebKit drops pencil strokes while a palm rests on the screen.
import UIKit
import WebKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let w = PencilWindow(frame: UIScreen.main.bounds)
        let vc = WebViewController()
        w.rootViewController = vc
        w.onPencil = { [weak vc] phase, touch, event in vc?.pencil(phase, touch, event) }
        w.makeKeyAndVisible()
        window = w
        return true
    }
}

/// Sees every touch before any view or gesture recognizer does, so WebKit cannot swallow the pencil.
/// Everything is still passed on unchanged; the page ignores WebKit's own pen events inside the app.
final class PencilWindow: UIWindow {
    var onPencil: (UITouch.Phase, UITouch, UIEvent) -> Void = { _, _, _ in }

    override func sendEvent(_ event: UIEvent) {
        if event.type == .touches, let touches = event.allTouches {
            for t in touches where t.phase == .began { plog("touch began type=\(t.type.rawValue)") }
            for t in touches where t.type == .pencil {
                switch t.phase {
                case .began, .moved, .ended, .cancelled: onPencil(t.phase, t, event)
                default: break
                }
            }
        }
        super.sendEvent(event)
    }
}

final class WebViewController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate {
    private static let home = URL(string: "https://mihaistancu.github.io/integrame/")!
    private var web: WKWebView!
    private var tracked: UITouch?

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let config = WKWebViewConfiguration()
        config.userContentController.add(WeakHandler(self), name: "integrame")
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsBackForwardNavigationGestures = false
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            web.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            web.topAnchor.constraint(equalTo: safe.topAnchor),
            web.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
        ])

        plog("app started")

        web.load(URLRequest(url: Self.home, cachePolicy: .reloadRevalidatingCacheData))
    }

    // the "integrame" handler only tells the page it runs inside this app; it sends nothing
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {}

    // app -> page: one call per touch event, all coalesced points included, in CSS pixels.
    // Every pencil touch is passed on; the page decides whether it is a stroke on the grid.
    private func send(_ phase: String, _ points: [CGPoint]) {
        let z = web.scrollView.zoomScale
        let pts = points.map { String(format: "[%.2f,%.2f]", $0.x / z, $0.y / z) }.joined(separator: ",")
        if phase == "move" {
            web.evaluateJavaScript("window.nativePen && window.nativePen('move', [\(pts)])", completionHandler: nil)
            return
        }
        // down/up/cancel: also report what the page saw (shown in the Mac console while testing)
        let probe = "(function(){var p=[\(pts)][0],e=document.elementFromPoint(p[0],p[1]);" +
            "var r=typeof window.nativePen;if(window.nativePen)window.nativePen('\(phase)',[\(pts)]);" +
            "return JSON.stringify({fn:r,x:p[0],y:p[1],w:innerWidth,el:e?(e.id||e.className||e.tagName):null," +
            "mode:(document.getElementById('mode')||{}).value,inked:document.querySelectorAll('.c.l.inked').length});})()"
        web.evaluateJavaScript(probe) { result, error in
            plog("\(phase) -> \(result ?? "nil") \(error.map { "error: \($0)" } ?? "")")
        }
    }

    // one Apple Pencil touch at a time, in web view coordinates, coalesced points included
    func pencil(_ phase: UITouch.Phase, _ t: UITouch, _ event: UIEvent) {
        switch phase {
        case .began:
            plog("pencil began")
            guard tracked == nil else { return }
            tracked = t
            send("down", [t.preciseLocation(in: web)])
        case .moved:
            guard t === tracked else { return }
            send("move", (event.coalescedTouches(for: t) ?? [t]).map { $0.preciseLocation(in: web) })
        case .ended, .cancelled:
            guard t === tracked else { return }
            tracked = nil
            send(phase == .ended ? "up" : "cancel", [t.preciseLocation(in: web)])
        default: break
        }
    }

    // reload if the page could not load (no network on launch)
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.web.load(URLRequest(url: Self.home, cachePolicy: .returnCacheDataElseLoad))
        }
    }
}

/// temporary diagnostics: shows up in the Mac console while testing
func plog(_ s: String) { NSLog("[pencil] %@", s) }

/// WKUserContentController keeps its handlers alive; this avoids a retain cycle with the controller.
final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        target?.userContentController(c, didReceive: m)
    }
}
