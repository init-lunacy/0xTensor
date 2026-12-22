# Voice Lab 2

[Conversation benchmarks and automatic tuning](Runbook.md) · [Standalone Xcode project](VoiceLab.xcodeproj)

Start with **Tune** for the seven conversation studies or **Voices** for blind listening. The original transcription comparison is under **Record**.

## Original transcription benchmark

An independent, local iPhone comparison of Apple SpeechAnalyzer with SpeechTranscriber and standard multilingual Whisper Base. Only the test app includes whisper.cpp and its weights. It has no 0xTensor pairing, chat library or network client.

## Run a session

1. Open Voice Lab on the phone. Allow microphone access when you tap **Record**. Wait for **Stop**, then speak naturally in English. Recordings end at 20 seconds.
2. Tap **Stop** and correct the reference text to exactly what you said. Use **Retake** for mistakes. **Next** advances to the next line. Number six accepts a personal prompt.
3. Tap **Compare**. Keep the app in front. Apple's English speech assets may need a one-time download. Each engine processes the same in-memory 16 kHz mono samples.
4. Expand each row to inspect both passes. Use **Copy scores only** before leaving. The summary contains no recordings or transcripts and expires from this device's clipboard after five minutes. Moving the app into the background clears the session.
5. Repeat with new prompts, including everyday phrasing, proper names and a little background noise. Let the phone cool between runs. The repeated passes measure variability on the same words, not additional independent speech.

## Read the numbers

- **WER** is total word insertions, deletions and substitutions divided by total reference words over both passes. Lower is better. Case and punctuation are ignored. Formatting like 64 versus sixty-four may count as an error. Short clips have high variance.
- **Latency** measures the time from submitting a completed recording through final text, with both engines warmed. A fresh SpeechTranscriber is required for each finished Apple sequence. Whisper reuses its loaded context within a block, with previous context disabled. These are batch timings. Streaming partials and end-of-speech delay need a separate live test.
- **Setup** averages two initializations. Apple asset downloads and the first unscored warm-up per block are excluded. Expect variation from caches and first-use Metal compilation.
- **Memory** samples physical footprint every 10 ms including initialization. The largest absolute peak and largest increase over a block's starting footprint are reported independently. System services, shared memory, caches and transient spikes make this an estimate of app impact only.
- **Schedule** runs Apple, Whisper, Whisper, Apple. The second pass reverses clip order. English is fixed to en-US for Apple and en for Whisper. Whisper uses greedy decoding, four CPU threads and Metal on device, with temperature fallback and timestamps off.

## Rebuild

Follow the [runbook](Runbook.md) to collect the replay and prepare the pinned framework and model. Open `Benchmarks/Voice/VoiceLab.xcodeproj`, choose an Apple development team and run on an iPhone with iOS 26 or later. The project shares the Apple transcription implementation with the companion. The normal companion builds independently.

[Whisper model](https://huggingface.co/ggerganov/whisper.cpp/blob/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-base.bin) · [whisper.cpp v1.9.2](https://github.com/ggml-org/whisper.cpp/releases/tag/v1.9.2) · [Licenses](VoiceNotices.txt)
