# Privacy and security

## What stays on the Mac

The native client connects to the Max Plus router at `127.0.0.1:8863`. The engine listens on `127.0.0.1:8864`. The client checks the listener addresses, process owners and expected executables. Both ports lack per-client authentication. Keep them on loopback. Other processes on the Mac may be able to reach them.

Saved chats and attachments use AES-GCM encryption. The key is stored in macOS Keychain under `local.heretic.MaxPlus.Studio35.archive`. The native library lives under `~/Library/Application Support/Heretic Max Plus/Studio35/`. Protect the Keychain and library together. A locally signed rebuild may ask for access again.

- **Temporary chat** excludes the thread from the saved library and skips saved memory. The shared engine can still cache prompts, including temporary ones.
- **Delete all chats** leaves saved notes, browser history and the engine’s prompt cache intact.
- **App lock** stops generation and covers the interface. The process can retain decrypted data in memory.
- **Experiments and exports** use separate storage. They may include model identifiers, device details, prompts by ID, timings, scores and proposal text. Review them before sharing.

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
| Voice | Dictation requires on-device recognition. An optional loopback speech server receives text to speak and controls its own network access. |
| Agents | The MCP helper communicates over standard input and output. An external client may share tool responses with its provider. **Stop sharing** removes the current summary. It cannot recall copies that clients already read. |

Agent submissions are data. Content hashes identify proposals and do not authenticate authors. Same-account processes can access the research inbox. Imported models and local speech services must come from trusted sources. Review [agent boundaries](Docs/AgentGuide.md#evidence-and-authority) and [service lifetime](Docs/Engineering.md#service-lifetime-and-trust) before extending those features.

## Installation trust

The public disk image uses ad hoc signing. Its checksums help detect damaged files. Get it from the [project releases](https://github.com/init-lunacy/0xTensor/releases). Setup stages files in your account’s Application Support directory and publishes a complete installation in one rename. Treat that directory as executable code. Only select an existing runtime you trust. The engine and browser run with your account’s permissions.

## Reporting a concern

Use a private maintainer channel or a private vulnerability report if the repository offers one. Include the build number, affected component, observed behavior and a minimal reproduction using fictional data. Keep credentials, Keychain items, private conversations, machine paths and live exploit details out of public issues.
