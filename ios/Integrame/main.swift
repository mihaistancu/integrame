import UIKit

/// Diagnostics: logs every kind of event iPadOS hands the app (first few of each kind),
/// to see whether Apple Pencil input reaches the app at all.
final class IntegrameApplication: UIApplication {
    private var seen: [String: Int] = [:]

    override func sendEvent(_ event: UIEvent) {
        var key = "type=\(event.type.rawValue) subtype=\(event.subtype.rawValue)"
        if let ts = event.allTouches, !ts.isEmpty {
            key += " touches=" + ts.map { "t\($0.type.rawValue)p\($0.phase.rawValue)" }.sorted().joined(separator: ",")
        } else if event.type == .touches {
            key += " touches=none"
        }
        let n = (seen[key] ?? 0) + 1
        seen[key] = n
        if n <= 3 || n % 100 == 0 { plog("app event \(key) #\(n)") }
        super.sendEvent(event)
    }
}

UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv,
                  NSStringFromClass(IntegrameApplication.self), NSStringFromClass(AppDelegate.self))
