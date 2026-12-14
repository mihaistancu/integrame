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
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = WebViewController()
        window?.makeKeyAndVisible()
        return true
    }
}

final class WebViewController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate, UIGestureRecognizerDelegate {
    private static let home = URL(string: "https://mihaistancu.github.io/integrame/")!
    private var web: WKWebView!
    private let pencil = PencilRecognizer()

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

        pencil.delegate = self
        pencil.onStroke = { [weak self] phase, points in self?.send(phase, points) }
        web.addGestureRecognizer(pencil)
        plog("app started, pencil recognizer attached")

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

    // the pencil recognizer works next to WebKit's own recognizers
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    // reload if the page could not load (no network on launch)
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.web.load(URLRequest(url: Self.home, cachePolicy: .returnCacheDataElseLoad))
        }
    }
}

/// Tracks one Apple Pencil touch at a time. Fingers and palms never reach it
/// (allowedTouchTypes = pencil), and WebKit's own recognizers can neither stop it nor be stopped by it.
final class PencilRecognizer: UIGestureRecognizer {
    var onStroke: (String, [CGPoint]) -> Void = { _, _ in }
    private var tracked: UITouch?

    init() {
        super.init(target: nil, action: nil)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    private func points(_ t: UITouch, _ event: UIEvent) -> [CGPoint] {
        let all = event.coalescedTouches(for: t) ?? [t]
        return all.map { $0.preciseLocation(in: view) }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        plog("touchesBegan types=\(touches.map { $0.type.rawValue }) tracked=\(tracked != nil)")
        for t in touches {
            if tracked == nil {
                tracked = t
                onStroke("down", [t.preciseLocation(in: view)])
                state = .began
            } else {
                ignore(t, for: event)
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let t = tracked, touches.contains(t) else { return }
        onStroke("move", points(t, event))
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let t = tracked, touches.contains(t) else { return }
        onStroke("up", [t.preciseLocation(in: view)])
        tracked = nil
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        plog("touchesCancelled")
        guard let t = tracked, touches.contains(t) else { return }
        onStroke("cancel", [t.preciseLocation(in: view)])
        tracked = nil
        state = .cancelled
    }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func reset() {
        super.reset()
        tracked = nil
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
