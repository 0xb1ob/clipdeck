# Security and privacy

## Report a vulnerability

Use **Report a vulnerability** on the [Security Advisories page](https://github.com/0xb1ob/clipdeck/security/advisories) when that option is available. If it is missing, open an issue titled **Private security contact requested** and ask for a private channel. Keep technical details out of the public issue.

In a private report, include the affected commit, macOS version, expected behavior and the steps needed to reproduce the problem with invented data. Explain which clips or apps could be affected.

**Never attach a real clipboard database, credentials, private screenshots or unredacted logs.** With a large enough screenshot, even a card in the background can expose a secret.

## What Clipdeck stores

Clipdeck saves history in a local SQLite database under `~/Library/Application Support/Clipdeck/`. It restricts file permissions to the current user and requests exclusion from backups. The database is unencrypted. Apps running as the same user may be able to read it.

The app skips known sensitive markers and common password managers. Other apps and browsers can copy unmarked secrets. Pause recording before copying sensitive material and add exclusions under **Settings → Privacy**.

Clearing unpinned history keeps your pins and the system clipboard. To remove a sensitive clip, delete it from History, then replace the system clipboard by copying something harmless. Deleting a clip does not remove copies already pasted into other apps.

## Direct dictation imports

Mikrofon can send a completed dictation, its time, and a turn identifier through a local pipe to the Clipdeck executable. No transcript travels in a URL, command argument, or distributed notification. The input is limited to a 1 MiB binary property list. The importer accepts text records only and leaves the system clipboard alone.

Clipdeck rejects imports before initial setup, while recording is paused, or when Mikrofon is excluded. Direct imports are pinned in **Microphone** and follow normal pin retention. They can include sensitive speech. Delete individual pins to remove them.

## AI Commands

Clipdeck runs commands locally on request. Generative actions use a fresh on-device Apple Intelligence session with the selected clips and instruction. They have no external tools or cloud fallback. Similarity search compares local card summaries or image features without sending history to the language model. Translation may require downloading language files from Apple.

Starred instructions are stored unencrypted in local app preferences, separately from history. Click the filled star to remove one. Avoid saving sensitive details in an instruction. Review results before pasting, especially when the original content came from someone else.
