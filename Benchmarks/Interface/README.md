# Native visual checks

This Mac-only check links the debug app's components, runs the AppKit editor keyboard checks and renders seven fixture views. It does not launch the inference service. The encrypted workspace and selection record are temporary. The local-model specimens read synthetic metadata and sparse weight files.

The renderer needs a logged-in Mac, the project toolchain and the resolved dependencies. Pillow is only used by the comparison script. The reference set was captured on a Retina display with English system formatting. Keep the same display scale, macOS version, keyboard preferences and locale when interpreting pixel changes.

## Run

```sh
swift build --disable-automatic-resolution -j 5
output=$(mktemp -d "$PWD/.build/interface.XXXXXXXX")
python3 -B Benchmarks/Interface/check.py "$output" --window --against Benchmarks/Interface/Reference
```

The optional window check opens a real SwiftUI scene pair with a throwaway workspace. It verifies model sheet reuse, window resizing, repeated settings navigation, diagnostics, dismissal on lock and rejection of model presentation while locked. The comparison checks dimensions and names. A pixel counts as changed if any RGB channel differs by at least 25 of 255 levels. More than 0.1% changed pixels on one screen fails the check and writes a difference image. Inspect isolated changes too. A small missing icon can be below the threshold.

## Pairing and first run

Run `python3 -B Benchmarks/Interface/check.py .build/pairing-review --continuity` with a fresh output directory after the debug build. Five captures cover the narrow sidebar, onboarding, sharing off, QR and digit comparison. Snapshot panels are transparent and nonactivating. Skip `--window` for background work. Each invitation is disposable with no listener. Vision checks that the QR decodes on the scan page and disappears on the verification page. Never publish a real pairing code.

The dedicated iPhone debug simulator accepts `--pair-preview` and `--pair-preview --verify` for the instructions and synthetic number check. The [recovery check](../../Docs/Continuity.md#background-recovery-test) separately exercises the transport.

## Review

- **Library** shows local inspection, an active model and a second checkpoint. The numbers are examples.
- **Reading, Search and RTL** show a table, display equation, code, source, long titles, Arabic and Japanese sample text, search snippets and an empty search. RTL changes layout direction, without claiming a full translation.
- **Recovery, Settings and Locked** check the failed-download capsule, appearance controls and the locked chat boundary.
- Reduced motion keeps phases reproducible. Contrast examples use increased-contrast theme tokens. Keyboard checks use a local first responder and verify Shift-Return, Return and Escape without sending events to other applications.

To review an intentional design change, run the same command without the final `--against` argument. Inspect the captures, repeat against the new folder, then update only the approved references. These checks complement manual VoiceOver, trackpad drag, real window resizing and system-wide accessibility testing. Use the [motion harness](../Motion/README.md) for timed generation measurements.

The retained ordinary capture set is Library, Reading, Search, RTL, Recovery, Settings and Locked. The reference folder holds exactly these seven.

## Background continuity checks

Use a dedicated, disposable simulator. `zsh Benchmarks/Interface/recovery.zsh "$SIMULATOR_UDID"` starts from a shut-down device. It drops the acknowledgment after one accepted message, checks the receipt after reconnect, opens the editor through the shortcut route and verifies the protected draft after lock. It does not test Face ID or dispatch through SpringBoard.

The separate `phone_smoke.py --live` check needs a booted test simulator, both debug targets, a verified idle Max Plus test service and a voice pack. Point `TENSOR_MOTION_INSTALLATION` at the test installation, `LIVE_BUNDLE` at the packaged Mac app and `TENSOR_TEST_VOICES` at the voice pack directory. Supply the simulator UDID and a new output directory. It uses a generated speech file and checks the returned audio bytes. It never opens the microphone or plays audio.

For the local browser, `node Build/test_web_chat.cjs` checks recovery and layout using synthetic responses. Set `WEB_CHAT_CAPTURE` to an existing output folder to save compact and desktop captures. Only use `--live` against a disposable service on the expected loopback port.
