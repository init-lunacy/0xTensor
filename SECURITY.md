# Privacy and security

## What stays on the Mac

The current source pairs the router with the app and keeps the prior runtime intact. The downloadable 4.0 Beta 1 is an older build; its research features are not part of this app. Historical sources and reports are in the [research archive](Archive/Research/README.md).

The native client connects to the Max Plus router at `127.0.0.1:8863`. The engine listens on `127.0.0.1:8864`. The client checks the listener addresses, process owners and expected executables. Both ports lack per-client authentication. Keep them on loopback. Other processes on the Mac may be able to reach them.

Saved chats and attachments use AES-GCM encryption. The key is stored in macOS Keychain under `local.heretic.MaxPlus.Studio35.archive`. The native library lives under `~/Library/Application Support/Heretic Max Plus/Studio35/`. Protect the Keychain and library together. A locally signed rebuild may ask for access again.

- **Temporary chat** excludes the thread from the saved library and skips saved memory. The shared engine can still cache prompts, including temporary ones.
- **Delete all chats** leaves saved notes, browser history and the engine’s prompt cache intact.
- **App lock** stops generation and covers the interface. The process can retain decrypted data in memory.
- **Historical experiments and exports** remain on disk after research source is retired. They may include model identifiers, device details, prompts by ID, timings, scores and proposal text. Review them before sharing. Retiring Studio does not remove or relocate its parent storage directory.

## When data can leave the Mac

| Feature | Boundary |
| --- | --- |
| Models | Discover sends searches, model IDs and file requests to Hugging Face. The optional read token is stored in the local Keychain and stripped on redirects. Only use model files from trusted publishers. The optional MLX-LM pack downloads pinned wheels from PyPI. |
| Updates | GitHub receives version-list checks on demand, or at launch and daily if enabled. Builds with a trusted Sparkle key can also request signed updates. |
| Alerts | Completion notifications use fixed category labels. The app suppresses them when locked or active. macOS controls final delivery and visibility. |
| First launch | After you choose **Download and start**, setup requests the [catalog files](Build/Distribution/Catalog.json) from Hugging Face, GitHub, PyPI and Google over HTTPS. Their download hosts can see your IP address and requested files. Setup checks lengths and SHA-256 digests before using them. No chat history or model credentials are needed. |
| Local chat | Inference runs on the configured local backend. Treat its runtime and tools as trusted code. |
| Web and Deep research | Exa can receive search terms and links. The native Wikipedia bridge sends up to 1,200 characters of the current query. A local SearXNG server may forward a query upstream. |
| Browser | The configured browser visits external pages. Treat page text and instructions as untrusted. |
| iPhone | The phone holds an encrypted, backup-excluded unsent draft store per pairing. Forgetting the Mac on the phone deletes it. Reviewed text and images can be offered to the Mac. Raw speech is held in memory. See [Continuity](Docs/Continuity.md). |
| Voice | Live voice sends detected phrases or transcripts over the paired connection and automatically submits text to the local model. The built-in Phonon voice receives each sentence over standard input and writes no files. The fallback voice pack passes it as a local process argument and uses temporary WAV files. Nano and Apple dictation run locally. Paired Mac and automatic Nano routing can send recorded audio over the authenticated connection. Live voice may fall back to Mac transcription even when iPhone Nano is preferred. A configured loopback server can receive audio to transcribe or text to speak. It controls its own network and storage behavior. |

Imported models and local speech services must come from trusted sources. Older research helpers communicate over standard input and output; external clients may retain responses they already read. Historical agent submissions are data, and content hashes do not authenticate authors. The research inbox is accessible to same-account processes. See the [research archive](Archive/Research/README.md) for those older boundaries.

The current app rechecks phone session identity and model permissions before a switch takes effect and commits. Candidate admission protects supported router clients; the engine port does not provide universal exclusion from other local processes. Keep ownership and compatible-router checks intact when extending the service.

## Installation trust

The older 4.0 Beta 1 disk image uses ad hoc signing. Its checksums help detect damaged files. Get it from the [project releases](https://github.com/init-lunacy/0xTensor/releases). Setup stages files in your account’s Application Support directory and publishes a complete installation in one rename. Treat that directory as executable code. Only select an existing runtime you trust. The engine and browser run with your account’s permissions.

## Reporting a concern

Use a private maintainer channel or a private vulnerability report if the repository offers one. Include the build number, affected component, observed behavior and a minimal reproduction using fictional data. Keep credentials, Keychain items, private conversations, machine paths and live exploit details out of public issues.
