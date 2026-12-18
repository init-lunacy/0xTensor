# Local voice

[Documentation](README.md) · [Privacy and security](../SECURITY.md)

![Voice settings and dictation](Media/voice.jpg)

Read aloud defaults to installed macOS voices using AVSpeechSynthesizer. Choose a voice and playback rate in Settings → Voice. Stop works while preparing, speaking or dictating. Locking and quitting also stop voice activity. Voice preferences persist. Audio and transcripts are never written to files by the voice module. Dictated text becomes part of the normal editable draft and is saved only if sent as a chat message.

## Local speech server

Optional local speech uses an existing OpenAI-compatible `POST /v1/audio/speech` server. Enter the full endpoint, model ID and voice ID. The request asks for WAV and supplies speed. Max Plus does not launch servers, download models, or use API keys. Only literal HTTP 127.0.0.1 and IPv6 ::1 destinations are accepted; hostname resolution, redirects, cookies, caches and proxy settings are excluded. A local server can itself access the network: configure it for offline operation. Responses are limited to 24 MB, input to 32 KB, and request/resource timeouts to 45/90 seconds. A live macOS memory-pressure source cancels local speech and dictation at warning/critical pressure and clears admission when pressure returns to normal. Local synthesis is also blocked under reported engine memory warning/critical or serious/critical thermal conditions; installed system voices remain available. The app does not load additional voice weights into the chat engine's unified-memory budget.

## Dictation

The microphone button explicitly requests Speech Recognition and Microphone access, then uses SFSpeechRecognizer with `requiresOnDeviceRecognition = true`. Unsupported locales fail before permission prompts; there is no remote recognition fallback. Language resources must already be present. Dictation ends after at most 60 seconds, on error, when stopped, when editing/sending the draft, or when switching conversation. Partial text is inserted into the draft; stopping retains that text. Permission requests already displayed by macOS cannot be dismissed programmatically, but canceled attempts cannot subsequently start capture.

The packaged app needs `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` strings. Running an unpackaged binary without these descriptions disables dictation gracefully. Merely opening the app/settings does not request permissions or activate microphone/playback. No automated test activates audio or requests authorization.

Verification covers loopback destination validation, pressure refusal, idle/canceled state and preference persistence. Live microphone, actual system audio, permission prompts, unavailable-language behavior and a running local TTS server require user testing; they have not been exercised by automation.
