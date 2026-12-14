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
    // where the page wants pencil strokes (web view coordinates); nil = nowhere (keyboard mode, menu open)
    private var area: CGRect?
    private var holes: [CGRect] = []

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
        pencil.accepts = { [weak self] p in
            guard let self, let area = self.area, area.contains(p) else { return false }
            return !self.holes.contains { $0.contains(p) }
        }
        pencil.onStroke = { [weak self] phase, points in self?.send(phase, points) }
        web.addGestureRecognizer(pencil)

        web.load(URLRequest(url: Self.home, cachePolicy: .reloadRevalidatingCacheData))
    }

    // page -> app: {area: {x,y,w,h} | null, holes: [{x,y,w,h}]}
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        func rect(_ any: Any?) -> CGRect? {
            guard let d = any as? [String: Any],
                  let x = d["x"] as? Double, let y = d["y"] as? Double,
                  let w = d["w"] as? Double, let h = d["h"] as? Double else { return nil }
            let z = web.scrollView.zoomScale
            return CGRect(x: x * z, y: y * z, width: w * z, height: h * z)
        }
        area = rect(body["area"])
        holes = (body["holes"] as? [Any] ?? []).compactMap(rect)
    }

    // app -> page: one call per touch event, all coalesced points included, in CSS pixels
    private func send(_ phase: String, _ points: [CGPoint]) {
        let z = web.scrollView.zoomScale
        let pts = points.map { String(format: "[%.2f,%.2f]", $0.x / z, $0.y / z) }.joined(separator: ",")
        web.evaluateJavaScript("window.nativePen && window.nativePen('\(phase)', [\(pts)])", completionHandler: nil)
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

/// Tracks one Apple Pencil touch at a time, only when it starts where the page asked for strokes.
/// Fingers and palms never reach it (allowedTouchTypes = pencil), so a resting palm cannot block it.
final class PencilRecognizer: UIGestureRecognizer {
    var accepts: (CGPoint) -> Bool = { _ in false }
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
        for t in touches {
            if tracked == nil, accepts(t.location(in: view)) {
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
        guard let t = tracked, touches.contains(t) else { return }
        onStroke("cancel", [t.preciseLocation(in: view)])
        tracked = nil
        state = .cancelled
    }

    override func reset() {
        super.reset()
        tracked = nil
    }
}

/// WKUserContentController keeps its handlers alive; this avoids a retain cycle with the controller.
final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        target?.userContentController(c, didReceive: m)
    }
}
