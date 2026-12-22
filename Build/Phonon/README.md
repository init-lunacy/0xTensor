# Phonon streaming

[LiveHost](../../Sources/MaxPlus/Voice/LiveHost.swift) owns turn routing. [NativePhonon](../../Sources/MaxPlus/Voice/NativePhonon.swift) owns one blocking iterator per call. The Mac isolates the renderer in a helper. The iPhone links the same library into the companion. Neither path opens a network listener.

## Build from the repository root

Use an Apple silicon Mac with Xcode, stable Rust and the matching Voice Lab assets already in `.build/voice2/assets`. The native dependencies are pinned in Cargo.lock. Only tokenizer support, CPU acceleration and the local checkpoint are required. The checkpoint license ships with the phone data. Keep the optional build local until distribution notices have been reviewed.

```sh
zsh Build/Phonon/build.zsh mac
rustup target add aarch64-apple-ios
zsh Build/Phonon/build.zsh phone
```

Pass `TENSOR_PHONON=1` to the normal Mac bundle command to include the helper. The existing Voices-v1 pack remains required. For a device build of the companion, append the following Xcode build settings. Use a separate derived data directory for the voice build. Sign both Tensor and its embedded VoiceActivity extension with the same development team. Only Tensor needs the native voice library and checkpoint.

```sh
TENSOR_PHONON=1 \
'SWIFT_INCLUDE_PATHS="$(SRCROOT)/../Build/Phonon/include"' \
'LIBRARY_SEARCH_PATHS="$(SRCROOT)/../.build/duplex/target/aarch64-apple-ios/release"'
```

## Check each boundary

- Run `swift test` for protocol compatibility, resource checks and sentence handling.
- Run `python3 Benchmarks/Voice/streaming.py` for frame timing, gaps, duration and PCM agreement against the WAV worker.
- Build `Benchmarks/Voice/Probe.xcodeproj` on a physical phone using a development team. Its only workload renders 16 synthetic lines without activating an audio session. Read `Documents/timing.json` from the probe container. Remove the probe after testing. The results cover computation and exclude speaker scheduling and Wi-Fi.
- Run `python3 Benchmarks/Voice/native_crossover.py serial.json` on a warm idle Max Plus engine. Repeat with a separate output and `--overlap` for early synthesis. Keep incomplete runs separate. The crossover compares native and WAV workers on matched two- and six-sentence responses. It reports when each buffer was ready, the position of the first sample over 1% amplitude, PCM differences and text throughput.

To check cancellation and reuse on a Mac, run

```sh
swiftc -swift-version 6 -O -I Build/Phonon/include -L .build/duplex/target/release \
  Sources/MaxPlus/Voice/NativePhonon.swift Benchmarks/Voice/StreamCheck.swift \
  -o .build/duplex/stream-check
.build/duplex/stream-check "$PWD/.build/voice2/assets/phonon-31m-en"
```
