<p align="center">
  <img src="Docs/Icon.png" width="104" height="104" alt="">
</p>
<h1 align="center">Clipdeck</h1>
<p align="center">
  A native macOS clipboard manager with searchable history and pinboards.<br>
  Press <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>V</kbd>, find a clip and press <kbd>Return</kbd> to paste.
</p>
<p align="center">
  <a href="https://github.com/0xb1ob/clipdeck/releases/tag/v1.0.0-beta.1"><strong>Download beta</strong></a> ·
  <a href="#install">Install</a> ·
  <a href="#shortcuts">Shortcuts</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="CONTRIBUTING.md">Contributing</a> ·
  <a href="LICENSE">MIT license</a>
</p>

![Clipdeck’s demo shelf showing a note, an image, a link, code, a color and a file](Docs/Clipdeck.png)

Copy a link, a screenshot and a note in a row. Clipdeck keeps all three on your Mac so you can paste them in any order. It runs in the menu bar and uses SwiftUI, AppKit and SQLite. No account, cloud sync, telemetry or third-party dependencies.

## Install

**Clipdeck 1.0.0 Beta 1** requires **Apple silicon** and **macOS 14 or later**.

1. Download `Clipdeck-1.0.0-macOS-arm64.zip` and its `.sha256` file from the [beta release](https://github.com/0xb1ob/clipdeck/releases/tag/v1.0.0-beta.1). The app is ad hoc signed and **not notarized**. If macOS blocks it, review [Apple’s guidance](https://support.apple.com/en-us/102445) or [build from source](#build-from-source).
2. In the folder containing both files, run `shasum -a 256 -c Clipdeck-1.0.0-macOS-arm64.zip.sha256` in Terminal. Check that it prints `OK`.
3. Quit any running copy of Clipdeck. Unzip the archive, move **Clipdeck.app** to Applications and open it.

Clipboard history is stored locally and **unencrypted**. Review the [privacy settings](#privacy) before you start saving copies.

### First paste

1. Click **Start Saving Copies**. Clipdeck ignores the existing clipboard. Allow clipboard access if macOS asks.
2. Copy two different pieces of text. A short sound confirms each save. Place your cursor in a text field, press **⇧⌘V** and select the older card.
3. Press **Return**. For direct paste, grant Clipdeck access under **System Settings → Privacy & Security → Device Control and Data Access** or **Accessibility**, depending on your macOS version. This is a broad system permission. Without it, the clip is ready to paste manually with **⌘V**.

Click the stacked cards icon in the menu bar to open the shelf. Right-click it to pause recording, change the shortcut, enable launch at login, clear unpinned history or quit.

The default copy sound is **Frog**. Choose a different **Copy sound** in **Settings → General**. Selecting a sound plays it once. Click **Preview** to hear it again. Turn off **Play a sound when a copy is saved** to mute it without losing your choice. Skipped copies and pastes from the shelf stay silent.

### Find and reuse clips

- **Search** by content, app name, file path or type. Type multiple terms to narrow the results. Press Space to preview a card.
- **Pin** a card to keep it. Create a board with **+** and drag cards to its tab. Deleting a board leaves its cards in Pinned.
- **Combine** text clips with Command-click or Shift-click. They paste in shelf order, separated by line breaks. File groups paste together. Paste images individually.
- **Preserve formatting** with Return or use Shift-Return for plain text. Clipdeck retains supplied RTF and HTML when available. Editing a clip saves it as plain text.
- **Reuse files** by reference. Moving or deleting the originals can break their links. Dragging a group of files as one card provides their paths as text.

### Mikrofon dictation

The current source supports direct imports from [Mikrofon](https://github.com/0xb1ob/mikrofon). Build and install both apps with the same signing team or sign both ad hoc. Finish Clipdeck setup, then turn on **Mikrofon → Settings → Delivery → Save to Clipdeck**. This feature needs a newer build than Beta 1.

Each finished dictation goes to the **Microphone** pinboard, even if you move the cursor away. Mikrofon can open the board from its menu. Direct imports leave the system clipboard untouched and make no copy sound. Repeating the same phrase creates a separate card for each turn.

Clipdeck can receive pins with its shelf closed or when the menu bar app is quit. Pause recording or exclude Mikrofon under **Settings → Privacy** to block new imports. To stop saving them at the source, switch off **Save to Clipdeck** in Mikrofon. Pins stay in the local database until removed.

### AI Commands

In a build from the current source, select one or more cards and press **⌘K**. You can also click **Commands** on the shelf, right-click a card, or open commands from a preview.

<img src="Docs/Commands.png" width="604" alt="Clipdeck’s command palette with a text clip selected and Improve writing highlighted">

1. Type a command name or an instruction such as “Turn these notes into a short project update.” Press **↑** or **↓** to choose a row and **Return** to run it. Click the star or press **⌘S** to save or remove a custom instruction.
2. Review the editable result. Check names and numbers carefully. AI can make mistakes even when the result is valid JSON.
3. Press **⌘Return** to paste (or copy when direct paste is off). **⌘C** copies the result when no text is selected. **Esc** cancels a request or goes back. The original cards stay unchanged.

Commands adapt to the selection. Try extracting text from screenshots, comparing similar clips, converting colors to RGB or combining several clips in shelf order. File cards contribute names only. Clipdeck never opens files or follows links for commands.

**Summarize** uses the source language when it can identify one confidently and retries once if the output switches languages. For short or multilingual selections, you can specify a language in a custom instruction. **Extract text from image** uses a fast reading when the higher-accuracy pass is slow. Double-check punctuation, codes and numbers before pasting. Summary and image processing time out after 25 seconds.

Writing, summaries, action items, JSON conversion and custom instructions use the on-device Apple Intelligence model on macOS 26 or later. Describing images requires macOS 27. Older builds with text AI use recognized text for image input. Translation requires macOS 15 or later and may prompt for language downloads. Where supported, you can choose Apple Intelligence instead of downloading language files. Text recognition and similar-clip search work without Apple Intelligence.

Requests run only when you ask. A command accepts up to 32 cards, 64 MiB of input and 64 KiB of text. The model’s own context limit can be smaller. **Find similar clips** compares a single card with local history using text summaries or the 50 most recent other images. Pick a match to select it on the shelf.

## Shortcuts

| Keys | Action |
| --- | --- |
| ⇧⌘V | Show or hide the shelf from any app |
| ← / → | Select the previous or next card |
| ⇧← / ⇧→ | Extend the selection |
| ⌘← / ⌘→ | Switch boards |
| ⌘F / Tab | Focus search / switch between search and cards |
| Space | Preview the selected card |
| ⌘K | Open AI Commands for the selection or preview |
| Return / ⇧Return | Paste / paste as plain text |
| ⌘1 through ⌘9 | Use a numbered card immediately. Add Shift for plain text |
| ⌘C | Copy only |
| ⌘P / ⇧⌘N | Toggle pin / create a pinboard |
| ⌘N / ⌘E / ⌘S | New text clip / edit / save |
| ⌘O | Open a link or reveal files in Finder |
| Delete | Remove the selected clips |
| ⌘T | Pause or resume recording |
| ⌘, | Open Settings |
| Esc | Clear search or filters, then dismiss |

## Privacy

**History stays on this Mac.** Clipdeck stores it in `~/Library/Application Support/Clipdeck/history.sqlite3`, restricts file access to the owner and marks the directory for exclusion from backups. The database is **unencrypted**. Other software with access to your files can read it.

Clipdeck skips known concealed, transient, auto-generated and remote clipboard markers, plus common password managers. Source detection relies on the foreground app and can be imperfect. Unmarked passwords, tokens and private browsing content can be saved. Pause recording before copying sensitive data or exclude source apps in **Settings → Privacy**.

| Default | Behavior |
| --- | --- |
| 500 clips or 512 MiB of payloads | Oldest unpinned clips expire first. Change count and age limits in Settings |
| 32 MiB per encoded clip | Larger clips are skipped |
| Pinned clips | Kept until you remove them, outside automatic retention limits |
| About 350 ms between checks | Very rapid copies may be missed |

Clearing unpinned history leaves pins and the system clipboard alone. See [Security and privacy](SECURITY.md) for reporting guidance.

## Troubleshooting

**The shortcut opens another app.** Choose another shortcut in Clipdeck Settings or select menu-bar-only operation.

**Return copies but doesn't paste.** Check **Clipdeck Settings → General → Direct paste**. Enable **Press Return to paste into the active window**. Use **Open System Settings** if macOS access is missing. When available, Clipdeck sends ⌘V or invokes the destination app’s enabled Paste menu command. Switching apps, reopening the shelf or copying something else cancels a pending paste.

**The permission switch is on but Clipdeck still lacks access.** After replacing an ad hoc build, macOS may retain the old signature. Quit Clipdeck. In the permission list, select only Clipdeck, remove it with **−**, then use **+** to add the installed copy again. Enable the switch and reopen Clipdeck. This preserves your history.

<details>
<summary>Signing repeat builds</summary>

The build script uses `SIGN_IDENTITY` when set, otherwise it looks for a single valid Apple Development identity in the local keychain. With no unique match, it uses ad hoc signing. Set `SIGN_IDENTITY=-` to request ad hoc signing explicitly.

Use the same development identity across builds to keep a stable [code signing requirement](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/). With an ad hoc signature, rebuilding can invalidate previous permission grants.

</details>

## Build from source

Install Xcode with the macOS 15.4 SDK or newer. Use Xcode 26 or later to build with text AI, or Xcode 27 or later for image understanding. The deployment target remains macOS 14.

```sh
git clone https://github.com/0xb1ob/clipdeck.git
cd clipdeck
./Scripts/build.sh
open -R dist/Clipdeck.app
```

Finder selects the built app. Move it to your Applications folder before opening it so macOS permissions refer to a stable location. The build script signs the app locally for your Mac. It does not notarize it for distribution.

<details>
<summary>Try the demo without recording your clipboard</summary>

Before moving the app, run the following from the repository root. Quit any running copy of Clipdeck first.

```sh
open dist/Clipdeck.app --args --demo
```

The demo uses sample clips, an in-memory database, a private pasteboard and separate preferences. Recording, global shortcuts, direct paste and login registration are disabled.

</details>

## Development

Run `swift test` with Xcode’s developer tools. The tests use temporary or in-memory databases and private pasteboards. See [Contributing](CONTRIBUTING.md) for the project layout, test commands and demo screenshot instructions.

## License

[MIT](LICENSE) © 2026 0xb1ob
