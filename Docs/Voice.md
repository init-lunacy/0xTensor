# Local voice

[Documentation](README.md) · [Privacy and security](../SECURITY.md)

This guide describes voice on the `main` branch. The downloadable 4.0 Beta 1 has read aloud and Apple dictation, with no live calls or iPhone companion. Calls need a source build with the [speech pack](../Build/Phonon/README.md). Automated checks do not cover a real microphone or speaker.

![Voice settings and dictation](Media/voice.jpg)

Read aloud defaults to installed macOS voices using AVSpeechSynthesizer. Choose a voice and playback rate in Settings → Voice. Stop works while preparing, speaking or dictating. Locking and quitting also stop voice activity. Voice preferences persist. Dictation input stays in memory. For fallback WAV playback, the Phonon command receives a reply clause as a local process argument and writes the synthesized WAV in a private temporary directory, removed after reading. Other local processes with sufficient access could inspect arguments. Microphone audio is never passed on the command line. Mac dictation inserts editable text. The iPhone separately protects unsent text for recovery as described in [Continuity](Continuity.md).

## Starting and ending a call

If 0xTensor reports a denied microphone permission, use **Open Settings** on iPhone or **Open Microphone Settings** on Mac. Allow access for 0xTensor, then return and try again. If the message mentions the audio route, voice processing or the connection, check that specific step first. A connected phone can still have an unavailable input or speaker.

On both devices, wait until the Mac finishes loading the model. The phone can connect and show history before Live voice becomes available. If another call is still active, end it on the device named in the warning.

Wait for **Ending call…** to clear before starting again. The call view clears the previous transcript on the next start. Saved messages remain in the conversation.

## Placement and turns

Under **Settings → Voice → Live voice on iPhone**, choose Automatic, Faster responses, Save iPhone power or Mac only. The iPhone live panel must also enable the appropriate engine. Low Power Mode, temperature and memory checks can decline offloading. The shared policy estimates cold-load capacity and considers recent successful transcription time per second of audio once both devices have at least three observations. It does not force exploratory uploads. The saved work-distribution preference remains independent of the Mac grants that permit phone speech processing.

**Adapt to my pauses** extends the selected pause when the current phrase contains a long hesitation. This runs on the sample clock and resets after each phrase. In builds with the speech pack, Smart Turn also listens to how each phrase ends (see [Where the time goes](#where-the-time-goes)).

For a local iPhone build with both engines, prepare the [Phonon assets and Rust target](../Build/Phonon/README.md), then run `zsh Build/Transcription/iphone.zsh CODE_SIGNING_ALLOWED=NO` for an unsigned build. For a development-signed build use `DEVELOPMENT_TEAM=YOUR_TEAM` instead. The script verifies the pinned Nano assets and compiles the same decoder used by the Mac. Both models together add substantial app size. Regular builds can omit them.

## Live voice

Open a text chat and click the waveform in the Mac composer or tap the waveform in the iPhone toolbar. Select **Phonon 31M** for the voice identified in the listening test. Choose **Quick** (440 ms), **Natural** (640 ms) or **Patient** (1,050 ms) to set the pause after speaking. Press **Start voice** to allow automatic submission in this chat. The ordinary dictation button still inserts an editable draft.

- The call listens while the reply plays. After echo processing, sustained input lowers playback volume at 60 ms and pauses it mid-word at 240 ms. The reply is not cancelled yet. The words decide: a repeat of the reply is its own echo, and a short "yeah" or "okay" means keep going, so playback resumes where it stopped. Anything else, or 1.2 seconds of continuous speech, takes the turn. If the device has no transcript, sounds under half a second are ignored, and the Mac discards a longer one that only repeats the reply. Each echo raises that call's sensitivity threshold, up to a limit below ordinary speech.
- When you take the turn, the Mac records how much of the reply was played. The next request tells the model what you heard and what went unheard. If all you said was "stop" or "hold on", it goes quiet and listens instead of replying. The word position is approximate for speech rendered on the iPhone.
- **Finish speaking** sends the current phrase early. **Mute** discards the unfinished phrase and ignores microphone input until unmuted. **Interrupt** clears playback and cancels the owned generation. **End** closes the audio graph. Already accepted turns remain in the conversation. A long phrase is split after about 59 seconds.
- The microphone stays on during a call, including while muted, with the input discarded while muted. Apple voice processing supplies echo cancellation. Use headphones if a speaker or room causes false interruptions. The endpoint detector uses energy and time, so it can mistake steady background speech for an interruption.
- Calls require Nano selected under **Mac Settings → Voice**, the local voice pack and a running local model. The iPhone also requires the paired Mac, permission for messaging and Mac transcription, access to the active model and an unlocked session. The iPhone sends bounded speech segments or a locally produced transcript over the authenticated connection. Locking, disconnecting or leaving the phone app ends the call. Reconnection never resubmits a turn.
- Voice uses local text mode. One set of [spoken-style instructions](../Sources/MaxPlus/Voice/SpokenReply.swift) goes with the first turn of the call: open with a short complete sentence, use contractions, match the mood, no lists or filler. Spoken turns never request hidden reasoning. Speech starts with the first stable sentence when the voice, memory and temperature allow it, on the Mac or a capable iPhone. The queue wakes on reply updates and playback requests. After the first sentence, following sentences are voiced together, up to about 240 characters, so tone carries across them. Pauses and resumes fade over 60 ms. Silence is trimmed to about 200 ms between lines. Phonon uses the English default voice, CPU, one thread, temperature zero and seed 42.

### Where the time goes

- **The pause depends on how you sound.** After 160 ms of quiet, [Smart Turn](../Sources/MaxPlus/Voice/SmartTurn.swift) (Whisper-tiny encoder, 8.6 MB, about 18 ms on the CPU, on the device that hears you) scores whether the phrase sounded finished. At 0.9 or more, the turn ends after 3/8 of your pause setting (240 ms on Natural). Below 0.5 it looks again at 320 ms, then waits up to twice the setting. In between, or without the model, the setting applies. On 240 human recordings, this ended the turn early for 112 of 120 finished phrases and cut into 3 of 120 mid-thought pauses.
- **Transcription overlaps the pause.** If the phrase may be finished, the device that will transcribe starts on it at once. If you keep talking, that result is discarded. Nothing enters the chat until the full pause ends. Phrases over 20 seconds wait for the pause. A phone never uploads unfinished speech.
- **Loading never holds up a sentence.** The iPhone loads Nano in the background when a call starts and keeps it for the call. Until it is ready, finished phrases go to the Mac, which already has permission to transcribe the call. Memory warnings, locking and leaving the app release it. The Mac keeps one recognizer process loaded for the length of a call (about 130 MB) and falls back to one process per phrase.
- **Opening a call wakes the model.** A tiny request restores weights released while idle and has the engine read the call instructions. They stay at the start of the conversation, so later turns reuse the engine's prompt cache.
- **The voice loads while the model thinks**, so the first sentence does not wait for a new speech process.

How a turn is wired:

```text
DuplexAudio ─ TurnDetector ─ .settled ─ SmartTurn ─ expect(p) ─ .phrase ─ transcript
                                 └ early transcript ────────────────────────┘ │
player ─ NativePhonon ─ SpokenClauses.opening / .passage ─ LiveHost ─ engine ─┘
```

Where to look, in the order a turn passes through:

| File | Answers |
| --- | --- |
| [LiveSession](../Sources/MaxPlus/Voice/LiveSession.swift) | What does this device do during a call? Capture, interruptions and playback. |
| [DuplexAudio](../Sources/MaxPlus/Voice/DuplexAudio.swift) | How do the microphone and speaker share one echo-cancelled graph? |
| [TurnDetector](../Sources/MaxPlus/Voice/TurnDetector.swift), [SmartTurn](../Sources/MaxPlus/Voice/SmartTurn.swift) | When did somebody start, pause or finish? |
| [Interruption](../Sources/MaxPlus/Voice/Interruption.swift) | Was that sound echo, a "yeah" or a new turn? |
| [NanoProvider](../Sources/MaxPlus/Voice/NanoProvider.swift), [NanoResident](../Sources/MaxPlus/Voice/NanoResident.swift) | What did they say? |
| [LiveHost](../Sources/MaxPlus/Voice/LiveHost.swift) | May this turn run, and what gets voiced next? Always on the Mac. |
| [SpokenReply](../Sources/MaxPlus/Voice/SpokenReply.swift) | How should replies sound, how are they split, and how much was heard? |
| [LiveSpeech](../Sources/MaxPlus/Voice/LiveSpeech.swift), [NativePhonon](../Sources/MaxPlus/Voice/NativePhonon.swift) | How does text become sound? |

### Implementation and testing

Debug builds can hold a whole call without a microphone or speaker. `MaxPlus --rehearse-call script.txt` plays recordings into the real session, engine, recognizer and voice, prints each stage, and saves both sides as a stereo WAV. See [Rehearsal](../Sources/MaxPlus/Voice/Rehearsal.swift) for the script lines and options. It simulates echo, so it does not replace a call on real devices.

The [shared session](../Sources/MaxPlus/Voice/LiveSession.swift) owns device capture, interruption and playback. [LiveTransport](../Sources/MaxPlus/Voice/LiveWire.swift) supports direct Mac calls and the paired link. [LiveHost](../Sources/MaxPlus/Voice/LiveHost.swift) checks permissions, the bound model and history before allowing a turn. [LiveSpeech](../Sources/MaxPlus/Voice/LiveSpeech.swift) accepts short clauses and returns bounded mono 24 kHz PCM16. Only registered voices are selectable. The worker accepts text on stdin and writes length-prefixed PCM to stdout.

[DuplexAudio](../Sources/MaxPlus/Voice/DuplexAudio.swift) requests a processed mono microphone stream and matches the speaker mixer to the input sample rate when necessary. This avoids an audio unit startup failure when the microphone and speaker clients initially report different rates. The model still receives 16 kHz speech, and the player still accepts 24 kHz audio. A configuration notification is ignored only when the engine is running and the route and both formats are unchanged.

The optional WAV fallback pack is separate from the app and uses a private interpreter and verified local voice assets. Keep those files private. `python3 Build/Live/prepare.py` stages it from the verified local `.build/voice2` cache and the metadata under `Benchmarks/Voice`; it does not prepare that cache. Inspect those prerequisites before staging. No internet connection is needed during use.

Run the ordinary fixture suite as described in [Contributing](../CONTRIBUTING.md#run-the-checks). Before release, schedule a real second turn, interruption, route change and stop on both Mac and paired iPhone. Confirm audible playback and silence after stop. A synthetic handoff does not establish physical audio behavior.

The opt-in voice scripts require the documented local assets and an idle, warm Max Plus. They measure generation and synthesis without microphone capture or speaker playback:

```sh
python3 Benchmarks/Voice/live.py phonon results.json --rounds 2
python3 Benchmarks/Voice/first_audio.py results.json --rounds 2
python3 -B Benchmarks/Voice/compact.py results.json
```

Run them separately. `live.py --overlap` adds competing CPU synthesis during generation; `first_audio.py` measures the first complete PCM buffer; `compact.py` compares the short-lived worker with no speech worker. These results exclude physical audio and do not authorize release.

### First sentence experiment

On the Mac, **Settings → Voice → Start speaking after the first sentence** controls synthesis on the Mac for both call types. It is on by default. With the standard Max Plus profile and Phonon, the Mac can synthesize one short opening sentence while the rest of the answer streams. The first sentence needs trailing whitespace to distinguish a completion from a partial token. A single sentence can still require the final event. The Mac defers ambiguous, long or formatted openings and waits for the final answer before rendering subsequent clauses. Interrupting a call cancels pending work.

The experiment requires nominal thermals and at least 128 MiB above the engine's reserve. CPU speech still competes for unified memory and can slow decoding. Leave the switch off to prioritize Max Plus throughput.

Historical first-audio measurements ended at a complete PCM buffer and excluded microphone capture, recognition, network delivery and the physical speaker. They do not establish current end-to-end voice latency. See the [research archive](../Archive/Research/README.md) for the recorded experiments.

### Streaming and phone rendering

The native build uses the same pinned English Phonon 31M checkpoint on both devices. The shared [frame reader](../Sources/MaxPlus/Voice/NativePhonon.swift) pulls mono 24 kHz PCM16 from the local [Rust library](../Build/Phonon/src/lib.rs). It releases the iterator on completion, interruption and failure. No WAV file or text argument is needed on this path.

In a native phone build, choose **Phonon 31M → Use iPhone for voice** before starting the call. Switch it off for Mac audio. Max Plus runs on the Mac. A compatible phone can also run Nano. A call started on the Mac runs independently and never wakes a paired phone.

| What happens | Where the work goes |
| --- | --- |
| First turn while the phone loads, Low Power Mode, insufficient memory, high temperature or no compatible renderer | The Mac supplies audio. The phone can offer its voice again on a later turn. |
| Phone ready and enabled | The Mac sends a stable opening sentence over the authenticated connection. The phone generates and plays speech while Max Plus can continue answering. |
| Phone renderer fails or loses headroom | The phone returns the number of samples accepted by its player. After text generation finishes, the Mac renders the same sentence, skips that prefix and handles the rest of the turn. This can introduce a pause. |
| Native Mac worker fails | The Mac tries the installed WAV worker once and skips audio already queued. If both fail, the user sees a voice error. |
| Interrupt, speaker loss, access change or disconnect | Interruption cancels the turn. An unavailable speaker, disconnected session or revoked access ends the call. No audio is resubmitted on reconnect. |

The [host](../Sources/MaxPlus/Voice/LiveHost.swift) chooses the route for each turn. The [phone](../iPhone/HandsetSpeech.swift) loads asynchronously and checks headroom before accepting more audio. The [handoff](../Sources/MaxPlus/Voice/SpeechHandoff.swift) accepts one receipt per delivered sentence for up to 35 seconds. The client can send a playback position, never a replacement prompt. A session with no polls expires after 10 seconds. Older clients keep their original negotiation. Only the new protocol supports a mid-sentence handoff.

### iPhone activity

The in-call pill and the [Live Activity](../iPhone/Activity/VoiceWidget.swift) share the same status. Mint indicates iPhone speech, orange indicates a handoff and cyan indicates Mac work or playback. Text and symbols distinguish loading, generation, playback and microphone state. The widget receives only a phase and mute flag. It has no transcript, audio, chat identifiers or model names.

The pill stays available when Live Activities are disabled, dismissed or hidden by iOS. In foreground use, expect to see the pill. Leaving the app ends the call and requests immediate removal of the Live Activity. A stale activity shows “Status unavailable” and the next app launch clears abandoned activities.

### Check a paired handoff

In the native iPhone build, start a **new chat**, open the waveform, select **Phonon 31M**, enable **Use iPhone for voice** and tap **Test handoff**. Keep the app in front. The check saves one synthetic question and answer in that chat and never starts microphone capture or speaker playback.

The [check](../iPhone/HandoffCheck.swift) sends synthetic 16 kHz audio through the paired transport. After the third phone output buffer it forces the same decision used when iPhone resources drop. It measures the simulated playback queue against a monotonic clock and compares the first joined clause against uninterrupted phone synthesis. The protected local file \`Documents/Handoff.json\` contains numeric counts and timings only. A pass requires resumed Mac audio, zero modeled gap and at most one PCM16 step of difference per sample. Listening and real speaker scheduling require a separate live call.

### Resource checks

The Mac loads Phonon for the call only at nominal temperature, normal memory pressure and at least 512 MiB of spare host memory. Once loaded it stays until macOS warns about memory or less than 128 MiB is spare. Otherwise the app uses a single short-lived native worker with a space-efficient allocator. It sends the first available audio immediately, then queues the remaining samples of one bounded clause (up to 24 seconds) so it can release the worker before playback finishes. The WAV worker covers missing or failed native helpers. High or critical pressure and serious heat still stop voice work.

The phone keeps up to five buffers ready and can request a continuation before those buffers finish playing. It checks for a route change while waiting for the speaker. The handoff check still forces a switch after just three buffers. Its report separates the initial switch gap from the largest buffer gap across the entire reply. The first buffer timer includes upload, transcription and generation.

The iPhone requires at least 768 MiB before loading and 256 MiB to continue offering synthesis. The thresholds are headroom policies, not measured allocation limits. Phone rendering is disabled in Low Power Mode.

See the [native build and verification steps](../Build/Phonon/README.md). Native packaging is opt-in while Max Plus contention tests are under evaluation.

## Local speech server

Optional local speech uses an existing OpenAI-compatible `POST /v1/audio/speech` server. Enter the full endpoint, model ID and voice ID. The request asks for WAV and supplies speed. Max Plus does not launch servers, download models, or use API keys. Only literal HTTP 127.0.0.1 and IPv6 ::1 destinations are accepted; hostname resolution, redirects, cookies, caches and proxy settings are excluded. A local server can itself access the network: configure it for offline operation. Responses are limited to 24 MB, input to 32 KB, and request/resource timeouts to 45/90 seconds. Memory warnings pause local synthesis and Mac dictation providers other than Nano. Installed system voices remain available.

## Dictation

Choose a provider under **Settings → Voice → Dictation**. Use the microphone to start recording. With Nano and Local API, press **✓** to transcribe the recording into your draft. Mac capture stops after one minute. The [paired iPhone](Continuity.md) can request transcription separately.

- **Cohere Transcribe 2 Nano** is the default in bundles with the model. English and Verbatim preserve phrasing and hesitations. Clean is optional. A short-lived helper runs the [FP16 Core ML conversion](https://huggingface.co/symphonics/cohere-transcribe-2.0-nano-CoreML) on CPU and Neural Engine. When the Mac owns an idle, ready engine and Nano is selected, it tries to prepare Core ML once per launch within the dictation memory and temperature limits. The preparation helper decodes one second of generated noise so the models are fully compiled, then exits. After an install this can take 25 seconds. It never uses recorded audio. A first request arriving during setup waits for that work. If setup fails, ordinary on-demand loading is still available. The build verifies pinned model and source files and includes the license. The model adds about 950 MB. Set `TENSOR_NANO=0` when bundling to omit it.
- **Apple on this Mac** uses live SFSpeechRecognizer with on-device recognition required. Unsupported locales fail before permission prompts. Install language resources first. Partial text is inserted as you speak.
- **Local API** sends a multipart HTTP POST to a server you run, for example `http://127.0.0.1:8080/v1/audio/transcriptions`. Enter its model name. The fields are `file` (mono PCM16 WAV at 16 kHz), `model`, `response_format=json` and optionally `language`. Return HTTP 200 with a JSON string field named `text`. Responses are limited to 128 KiB and transcripts to 32 KiB. Only numeric loopback URLs with a port are accepted. Redirects are blocked. The server itself must be trusted to operate offline and discard audio.

### Memory and temperature

Nano can transcribe one recording at a time during a memory warning, from either the Mac or the paired iPhone. Both paths check memory and temperature before processing. Critical macOS memory pressure cancels active transcription. High, urgent or critical engine pressure and serious or critical heat prevent new requests. Nano shares the Mac’s physical memory while its helper runs and releases the helper when finished. If the Mac is unavailable, choose **iPhone · Apple** or **iPhone · Nano** in a build that includes Nano. [Compare dictation options](Continuity.md#dictation).

### Provider interface

To add a native provider, implement `TranscriptionProvider.transcript(_:)` in [Voice](../Sources/MaxPlus/Voice/Transcription.swift) and register it in the plan and preferences. Input is a single 0.25–120 second buffer of raw mono 16 kHz PCM16, little-endian. The plan binds consent to provider settings. The Mac rechecks access before processing and before delivering text.

The packaged app needs `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` strings. Running an unpackaged binary without these descriptions disables dictation gracefully. Merely opening the app/settings does not request permissions or activate microphone/playback. The ordinary fixture suite does not activate audio or request authorization. Device and benchmark scripts have separate prerequisites; schedule any audible or microphone check explicitly.

Verification covers loopback destination validation, pressure refusal, idle/canceled state and preference persistence. Live microphone, actual system audio, permission prompts, unavailable-language behavior and a running local TTS server require user testing; they have not been exercised by automation.
