# Continue a chat on iPhone

**Development build** · One Mac, one paired iPhone, same local network. The iPhone app is not in the public download. Build it with Xcode.

The Mac keeps the encrypted conversation library and runs the model. The iPhone fetches recent text over an authenticated local connection. No relay, account or cloud history is required. Keep the Mac awake, unlocked and running 0xTensor.

## Pair

1. Open [Tensor.xcodeproj](../iPhone/Tensor.xcodeproj) in Xcode. Choose the Tensor target, select your Apple development team in Signing & Capabilities and run it on a passcode-protected iPhone with iOS 18 or later. This checkout does not include a distribution profile or a TestFlight build.
2. Connect both devices to the same trusted local network. In the Mac sidebar, choose **Connect iPhone → Enable sharing**. The same control is available from the optional menu bar panel or **0xTensor → Settings → iPhone**. Allow Local Network access on both devices. Keep the QR code private.
3. Tap **Unlock to continue → Scan Mac code** on the iPhone. Allow Camera access. Keep the Mac settings page open and scan before the 90-second countdown ends. Under **Check both screens**, compare the two groups of three digits. Click **Codes match** on the Mac only if both groups agree.
4. When the Mac sidebar reads **iPhone connected**, choose **Open on Mac** on the phone, a recent chat or **New chat**. Local text replies run on the Mac. Stop is available for your own active phone request. The Mac keeps its own selection and draft.

<p align="center">
  <img src="Media/pair-mac.png" width="63%" alt="Mac settings display the comparison digits and Codes match button">
  <img src="Media/pair-phone.png" width="23%" alt="An iPhone displays the same two groups of three digits">
</p>

*These are sample digits. Use the ones on your own devices.* [See the iPhone setup screen](Media/pair-start.png).

The QR code can include a private IPv4 address and high port. The phone tries the address only on a matching local subnet. Bonjour remains available if the address changes. Both paths use the same authenticated handshake. After approval, the Mac rotates the key and creates a separate listener. No messages are automatically replayed during connection recovery.

If the phone shows **Scan again** before any digits appear, enable **Settings → Privacy & Security → Local Network → 0xTensor** on iPhone. Check **System Settings → Privacy & Security → Local Network** on the Mac as well. Choose **Cancel pairing**, then **Enable sharing** to get a fresh code. Check that both devices are on the same Wi-Fi and that the network allows communication between clients. Never share the invitation or the comparison code.

If pairing is interrupted after approval, check **Settings → iPhone** and try reconnecting first. Before resetting a pairing, copy any unsent text you need. **Forget Mac** on iPhone deletes its protected drafts. If only the Mac saved the key, **Forget iPhone** there and start again. If no device appears, check Local Network permission, Wi-Fi and client isolation. The app never needs a forwarded port. Do not expose the model server or web app to the LAN.

## Quick actions on iPhone

In the development build, add the **0xTensor → Quick actions** widget to your Home Screen. Tap **Draft** to open an editor or **Continue** to return to a chat. In Shortcuts, look for **Open dictation draft** and **Continue chat**. On an iPhone with an Action button, assign the shortcut you use most under **Settings → Action Button → Shortcut**.

Unlock the phone and let it reconnect to your Mac. If you are already editing text, finish that edit first. Starting a recording and sending a message both require a separate tap. The widget shows no conversation titles, messages or connection details. It does no inference in the background.

## Use both devices

| To do this | On the Mac | On the iPhone |
| --- | --- | --- |
| Pick up an unsent thought | Review the incoming banner, then **Append to draft** | Open **… → Offer draft to Mac**. The original stays on the phone. |
| Use the phone as a microphone | Click the iPhone beside the mic in a regular chat | Tap **Dictate into Mac draft** and finish recording. Each request expires in two minutes. |
| Bring in a document | Enable **Accept document scans** under **Settings → iPhone** | Choose **… → Scan document**, check the recognized text, then insert it or offer it to the Mac. |
| Ask about an object | Enable **Accept camera images** with a vision-capable engine | Choose **… → Look with camera**. Crop, review, then explicitly include the photo. |
| Remember a name | Allow local edit suggestions | In **Settings → Personal vocabulary**, add the heard phrase and preferred spelling. Use **… → Local edits** to review. |

No offer submits a question. A microphone ticket appends only to the same selected Mac draft. Moving to a different chat can invalidate it. A photo offer is a single recompressed image up to 512 KiB. Document scans accept up to eight pages and offer recognized text only. Review OCR before sending. Editing that text does not redact an attached image.

On supported phones the local editor can also propose punctuation, extracted facts, a search query or a title using the on-device language model. It has no tools and cannot send. The earlier text stays available through **Append original draft** until the corresponding message is confirmed or a newer suggestion takes its place.

## Sharing and permissions

**Existing pairing.** Leave **Resume sharing on launch and unlock** on. Once the Mac and 0xTensor are unlocked, the app can reconnect the saved iPhone on the local Wi-Fi link. A missing or unreadable credential leaves sharing off. Restarting never creates a pairing invitation. A deliberate **Pause sharing** persists until you enable sharing again. Forgetting a phone removes the pairing key and resets the access settings.

**Mac → Settings → iPhone** controls sending, thinking overrides, interactive answer requests, dictation, handoff and the approved local models. New installs allow Max Plus by default. To try Swift Imprint, check it under **Model access → Selected models** first. Turning off sending leaves saved text readable. Use Pause or Forget to block the entire connection.

**Model & thinking.** Tap the model pill on the phone. Confirming a model change affects both devices. The Mac resolves only allowed, installed model IDs, checks for an idle managed engine and verifies a local reply before saving the switch. A failed test attempts to restore the prior model. The composer also provides a separate thinking menu. No model downloads or tool settings can be requested by the phone.

### Live voice

Use the waveform in the iPhone chat toolbar or beside the Mac microphone. Choose **Phonon 31M** and tap **Start voice**. Each spoken turn is automatically submitted to the local model and saved like a typed turn. Use the **Patient** pause setting if you often stop to find a word. You can speak over a reply or press **Interrupt**. Tap **End** to close the call. For editable text, use ordinary dictation instead.

The paired Mac needs Nano, the installed voice pack, the current model enabled for the iPhone, messaging and both microphone permissions. By default the phone sends detected phrases to the paired Mac. **Prefer iPhone Nano** allows local recognition and a text-only upload when eligible. This live mode falls back to Mac audio processing. See [Voice placement](Voice.md#placement-and-turns). If your phone loses the connection, check the conversation before trying again.

### Dictation

The first time you use the microphone with a compatible paired Mac, choose where speech is processed. You can change this under **iPhone Settings → Dictation** inside 0xTensor.

- **Paired Mac** sends the finished recording to the unlocked Mac over the encrypted paired connection. Press **✓** to finish early. The time limit is about two minutes. Wait for the transcript, edit it and send when ready. The Mac must accept the selected provider and the recording length before the phone transfers audio.
- **iPhone · Apple** keeps audio on the phone. Apple SpeechTranscriber can revise words live and may download a language asset on first use.
- **iPhone · Nano** keeps the recording local and transcribes after you finish. If Nano cannot run, retry in the foreground. This English path requires the optional speech build.
- **Automatic · Nano** lets either paired device process the take. The choice is made before recording. A pinned Mac provider stays pinned. Changing to another Mac provider requires a new choice.

Use **×** to stop the take. Interrupted Apple previews are available for insertion or explicit discard. Locking or leaving the app stops recording. Audio is held in memory only, so speech without a transcript can be lost. Cancellation cannot recall audio already passed to a local API. Dictation never sends a chat automatically.

**Mac Settings → iPhone → Allow transcription on this Mac** starts enabled. Turn it off to keep the phone’s own recognition available. The microphone and messaging switches take precedence. These settings cannot disable keyboard dictation or pasting. Select **Cohere Transcribe 2 Nano** or a trusted offline **Local API** under **Mac Settings → Voice → Dictation** to offer Mac processing. Choosing Apple on Mac provides live Mac dictation only. Nano works during a memory warning. If the Mac is busy, too hot or critically low on memory, choose iPhone processing or try again later.

**Preview.** In the debug simulator, launch with both `--showcase` and `--controls` to see the model picker with synthetic data. Those changes do not touch the connected Mac.

## Mac model controls

The header shows the current model and engine, or the model being checked during a switch. Library switches test a local reply before confirming the new model. During recovery the header follows the model being restored. The effort button in chat changes your next message immediately. Use the arrow keys to navigate the options and Escape to dismiss.

## Chats and reading

- **Chat previews.** In iPhone Settings → Reading, turn on **Chat previews** for larger rows. Each shows up to two lines from your latest sent question, including the open Mac chat. This requires the updated Mac. Compact mode is the default and requests no snippets. Search still matches titles. Previews can reveal message text to someone looking at the screen.
- **Model selection.** The moving petal light means the Mac is verifying a switch. Check the active name after it settles. Reduce Motion keeps the controls static. The effort marker follows your selection for the next message.

- **Continue on either screen.** Choose the highlighted open Mac chat on iPhone. In the other direction, choose **… → Continue on Mac** in a conversation. Accept the banner in the Mac chat window. The phone never replaces a Mac draft or selects a chat without your action.
- **Reconnect.** If the network drops while the app is active, it retries the authenticated connection for up to two minutes and reads fresh history. A send that might already have reached the Mac is never repeated. If a receipt was lost, the phone checks the immutable message ID after reconnecting. A matching receipt only clears the submitted revision. An unknown receipt leaves the draft for review. Returning to Wi-Fi can trigger a fresh attempt while the phone app remains unlocked. If you paused sharing intentionally, enable it again on the Mac.
- **Read and interact.** The phone uses MarkdownUI, the same guarded widget schema as the Mac and native Charts. Tap or drag on a chart, select its value menu or expand it. Code can wrap or scroll horizontally. Copy actions use the local clipboard with a two-minute expiry. External images are blocked and web links ask before opening. Turn off Markdown to inspect plain source.
- **Customize.** Tap the sliders in Chats or **… → Settings**. Choose an appearance, accent, spacing, corners, typeface and text size. Settings also control activity motion, haptics, following, code wrapping, generation speed, recovery and resume. In the composer, choose the thinking level and use the bar-chart control to toggle interactive answers. Interactive answers add the Mac’s widget guide to a request, which can increase prompt size or generation time. The model decides when to provide a card.

## Privacy and limits

- Enabling sharing grants access to saved chat text, including sensitive text already present in previous replies. Only pair a device you control. The recent list shows up to 500 titles and, when enabled, a 120-character excerpt per chat. Opening a chat fetches up to 100 recent turns within a 512 KiB text budget. The reply stream transfers incremental text. Mac files, temporary chats, private reasoning, Mac drafts, stored notes and the Mac vault key are excluded from history responses. Explicit offers can send a phone draft or reviewed photo to the Mac. Chats with attachments are read-only on the phone.
- Phone requests use local text mode and skip note recall and note creation. Interactive cards are local controls and cannot execute model-supplied code or send selections back to the model. There is no offline library, background generation on iPhone, or internet relay. Backgrounding clears visible chat state. Unsent text, interrupted previews, vocabulary and outstanding delivery IDs use a separate encrypted snapshot per pairing. The phone writes it atomically with complete file protection, excludes it from backups and stores its key in a passcode-bound device-only Keychain item. Unlock the phone app to recover it. A save failure is surfaced. Keep the app open and retry before quitting. Forgetting the pairing on the phone deletes this store.
- The Mac accepts one peer at a time and keeps the existing model ports on loopback. Lock, sleep and logout suspend sharing. **Pause sharing** keeps it off until manually enabled. To revoke the credential, choose **Forget iPhone** on the Mac, then **Settings → Forget Mac** on the phone. Forgetting only on the phone cannot revoke a copied credential. A reply already accepted by the Mac may finish after the phone disconnects.
- The [Mac vault](../Sources/MaxPlus/Conversations/Vault.swift) uses AES-GCM and a separate login Keychain item. Existing chat encryption and the engine's prompt-cache behavior are unchanged. On the phone, the pairing item requires a passcode and is device-only. Neither pairing item requests Keychain synchronization. See [Apple Keychain data protection](https://support.apple.com/en-ca/guide/security/secb0694df1a/web).
- [PhoneLink](../Sources/MaxPlus/Continuity/PhoneLink.swift) pins the negotiated TLS 1.2 ECDHE-PSK ChaCha20-Poly1305 suite, disables resumption and rejects certificate fallback. The QR carries a random 256-bit bootstrap credential. The six comparison digits come from the TLS exporter. After approval the Mac issues a new random device credential and replaces the bootstrap listener. Bonjour advertises an opaque ID. Network observers may still see discovery and traffic timing.
- This is an experimental pairing protocol. A compromised endpoint, screenshots, third-party keyboards and physical access can expose displayed text. The phone requests no local history file. This does not guarantee forensic erasure of device memory. Validate on real hardware and obtain an independent security review before public distribution.

## Diagnostics

The sidebar and menu bar share one connection state. **Waiting for Wi-Fi** means the Mac listener is starting or needs network access. **Scan with iPhone** means an invitation is open. **Securing connection** means the Mac has accepted the comparison and is saving the key. **Waiting for iPhone** means sharing is on with a saved pairing. **iPhone connected** requires an authenticated connection. None of these states guarantees a model is loaded.


In the Mac **debug build**, use **Window → Diagnostics → Live** before sending a message. Pin a completed reply to compare with the next one. **Rehearse** opens the synthetic transition gallery. Switching out of Live, closing the window or locking clears the trace. Timing samples stay in memory. The optimized build excludes this instrumentation.

The timeline separates request encoding, process verification, HTTP headers, first decoded text, chat publication, first nonzero layout and completion. It cannot separate network time from engine queueing and prefill. Display-link gaps show scheduling delays. Layout does not establish GPU presentation. Markdown counts cover preparation, and highlighting includes asynchronous work. For cross-build comparisons use the [paired benchmark](../Benchmarks/Motion/README.md). Its panels stay hidden by default.

## Background recovery test

Run `zsh Benchmarks/Interface/recovery.zsh SIMULATOR_UDID` on a dedicated, shut-down iOS 26 simulator. Two command-line processes run the encrypted test peers on the Mac and in the simulator. The Mac disconnects after accepting a message. The phone edits the draft while disconnected, checks the receipt on reconnect and verifies the encrypted snapshot after locking. The test uses a disposable key. Append `--scan` to measure three passes over a synthetic image through the same Vision text reader used by the camera. Production Face ID, Keychain and real Wi-Fi require a separate physical check.

## Headless smoke test

Build both debug targets and boot a dedicated simulator with `xcrun simctl boot`. Keep the Mac engine idle. Run `python3 Benchmarks/Interface/phone_smoke.py DEVICE_ID .build/phone-run` with a fresh output directory. The runner installs the simulator build on that test device, generates a one-use test grant and connects to a loopback-only fixture with a random vault and synthetic chat. The simulator checks draft isolation, drops the authenticated connection after a send, resumes the same thread and offers the chat back to the Mac. The simulator-only path skips the QR scanner, Bonjour and device authentication. It cannot validate camera focus, real network permission prompts, passcode protection or physical lock and resume. No fixture connection is compiled into the iPhone device build.
