# Xcode development / acceptance

1. Open SwiftView.xcodeproj (not CorePackage/Package.swift) and choose SwiftView → My Mac. Build ⌘B; run ⌘R. No team is required for local ad-hoc signing. If Xcode reports signing problems, select Sign to Run Locally in the app target.
2. Check empty view; open a JPEG through the toolbar; test arrows, zoom, filmstrip, inspector and Settings.
3. Stop debugger. Build with make build. Launch a file using `open -a "$PWD/dist/Blink.app" /absolute/path.jpg`. Repeat with another file; expect one viewer with the new photo.
4. Verify Finder default association using Get Info → Open with → Change All, preferably for an installed copy in /Applications. Do not keep old copies running. Restore previous association if desired.
5. Close the final viewer; default should quit. Repeat with quit option off and reopen from Dock. Minimize then open another file; expect restored viewer. Check lifecycle logs for duplicate windows or missing file events.
6. Run make test and make benchmark-images. For actual cold launch and frame timing use Instruments; Linux tests are not GUI measurements.

## Project layout
- SwiftView.xcodeproj: native macOS application target, shared launch scheme.
- Sources/SwiftView: existing application source and image engine.
- CorePackage: standalone ViewerLogic local package and tests.
- Config/Info.plist: real app bundle document registrations and identity.

Debug and Release use Swift 5 language mode for the app as in 2.1.7; the core package remains Swift 6. Signing is ad-hoc locally. Distribution signing and sandbox are separate tasks.
