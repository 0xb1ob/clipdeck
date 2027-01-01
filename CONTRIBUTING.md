# Contributing to Clipdeck

Clipdeck is a native macOS menu bar app. Keep its common actions usable from the keyboard and keep clipboard content on the current Mac.

## Local development

Use macOS with a recent Xcode and a macOS 15.4 or newer SDK. Open `Package.swift` in Xcode or run the following from the repository root.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test
CONFIGURATION=debug SIGN_IDENTITY=- ./Scripts/build.sh
open -n dist/Clipdeck.app --args --demo
```

Demo mode uses sample cards, a private pasteboard, in-memory history and separate preferences. It skips the global shortcut, system clipboard monitoring, direct paste and login registration. Use it to inspect the interface without exposing your history.

## Where changes go

| Area | Source files under `Sources/Clipdeck/` |
| --- | --- |
| Capture, exclusions and clipboard formats | `Clipboard.swift`, `Clip.swift` |
| SQLite, retention and pinboards | `History.swift` |
| Search, selection and card actions | `Deck.swift` |
| AI Commands, on-device processing and comparison | `CommandPalette.swift`, `PaletteView.swift`, `ClipCommands.swift`, `SimilarClips.swift` |
| Menu bar, windows, shortcut and delivery | `AppDelegate.swift`, `HotKey.swift`, `DirectPaste.swift` |
| Shelf, previews, settings and dragging | `Shelf.swift`, `Details.swift`, `Style.swift`, `Drag.swift` |
| Demo content | `Examples.swift` |

## Before opening a pull request

- Run `swift test` and `SIGN_IDENTITY=- ./Scripts/build.sh`. Use a unique pasteboard and a temporary or in-memory database for new tests.
- For changes to capture or paste, try a normal build with disposable content in TextEdit. Copy two different strings, paste the older one and verify it lands at the insertion point exactly once. Check that ⌘C only copies. Quit any other Clipdeck instance first.
- Check that pausing, exclusions and pinned retention still behave as expected when changing storage or capture.
- Use synthetic data in screenshots and bug reports. Follow [the security policy](SECURITY.md) for suspected vulnerabilities.

To exercise the local model on a supported Mac, run `CLIPDECK_TEST_MODEL=1 swift test --filter testOnDeviceIntegration`. This optional test uses synthetic text and the demo screenshot.

To regenerate the README images, run `CLIPDECK_PREVIEW="$PWD/Docs/Clipdeck.png" CLIPDECK_PALETTE_PREVIEW="$PWD/Docs/Commands.png" swift test --filter PreviewTests`. The icon in `Docs/Icon.png` comes from `.build/Clipdeck.iconset/icon_128x128@2x.png` after a build.

## Package a beta

Run `./Scripts/package-release.sh` on an Apple silicon Mac to package the current commit, or pass a tag or commit as the first argument. The script builds from a clean Git archive and writes a ZIP and matching SHA-256 file to `dist/`. It verifies the extracted app and leaves your installed copy alone. The beta is ad hoc signed and has no Apple notarization.
