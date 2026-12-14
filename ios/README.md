# Integrame for iPad

Native iPad wrapper around https://mihaistancu.github.io/integrame/ that reads the Apple Pencil
natively (UIKit gesture recognizer for pencil touches only) and hands the strokes to the page via
`window.nativePen(phase, points)`. The page reports where strokes belong with
`window.webkit.messageHandlers.integrame.postMessage({area, holes})`.
Puzzles and solver updates come from the website; the app itself rarely needs rebuilding.

## Build and install (Mac with Xcode)
1. `brew install xcodegen` (once), then in this folder: `xcodegen generate`
2. `open Integrame.xcodeproj`
3. Target Integrame > Signing & Capabilities: tick "Automatically manage signing", Team = your Apple ID (Personal Team).
4. Connect the iPad with a cable (first time), pick it as run destination, press Run (⌘R).
5. On the iPad: Settings > General > VPN & Device Management > trust your developer certificate.
   Developer Mode must be on: Settings > Privacy & Security > Developer Mode.

With a free Apple ID the app stops opening after 7 days: just press Run in Xcode again.
