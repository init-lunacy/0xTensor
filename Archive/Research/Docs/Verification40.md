# 0xTensor 4.0 local verification

This record covers 4.0.0 builds 21 and 22 on a 32 GB Apple M4 and the preceding installer checks. Public release, Apple notarization and upgrades using production keys are separate checks.

## Results

| Check | Evidence |
| --- | --- |
| Swift suite | Build 22 passed 122 checks in the main run, including the focused editor shortcut, Hub, Wikipedia and the isolated candidate audit. Three tests require exclusive runs. The four-provider test passed on build 21. The native and online tool tests passed after both cold starts. |
| Python tests | 18 installer, four llama.cpp and six MLX-LM tests passed. |
| Installer | Verified the mounted image, Applications link, Retina artwork, icon positions, visible items, app signature, component manifests and SHA-256. Loaded the signed llama.cpp binary and its libraries. |
| Starter profiles | Mounted image reconstructed Max Plus using cached pinned input files. 125 service/runtime entries and all 24 Max Plus files matched the reference digests. |
| Lightweight runtime | Fresh temporary home downloaded 156,467,894 bytes of browser components. Both small models imported through the packaged helper. No starter weights needed. |
| Recovery | Tested core component repair and rollback in a disposable installation. Prior model files, later imports and newer state survived the swap. |
| Chat | Both small models returned streamed answers through the packaged router on isolated ports, including after long history compaction. The GGUF route returned 42 for the calculator probe. The text-only MLX-LM route rejected web access. |
| Installed runtime | Full repair restored the pinned sensitivity table. All 125 manifest entries and all 24 Max Plus files matched reference copies. |
| Provider handoff | Launched MLX-LM, llama.cpp, stock Imprint and tuned Max Plus via the installed guardian. All four confirmed the requested Studio policy and shut down between trials. |
| Weight and draft editing | The installed helper built a separate 22/44 mixed-precision candidate at 85% strength with a 50% selector adjustment. Swift verified the new files. No model was promoted. |
| Native transport | Calculator, Python, SymPy, PNG and PDF requests passed through ChatClient with synthetic data. Public browser, Web and Deep Research returned one, five and five sources respectively. |
| Web UI | A disposable browser selected local mode with reasoning off, sent a question and rendered 21978 from a complete stream. |
| Interruption and access | Disconnecting an active stream returned the engine to idle in 0.23 seconds. The next stream completed. Foreign origins, unexpected hostnames and unknown paths were refused. |
| Optimizer | The packaged helper ran the 96 paired simulation cases. No new claim about model accuracy or speed follows from those cases. |
| Notifications | Activity transitions, privacy gates and duplicate prevention passed automated checks. System delivery, notch placement on different displays and physical sleep/wake were not exercised end to end. |
| Updates | Updater-enabled Swift build linked against Sparkle. A disposable Ed25519 key signed a test feed. Sparkle accepted it and rejected a modified download URL. The distributed local build uses manual updates. |

The Hub fixtures were [SmolLM2 MLX](https://huggingface.co/mlx-community/SmolLM2-135M-Instruct-8bit/tree/0f0d9b8218915bc34d401e1a340b8c049d300d5e) and [SmolLM2 GGUF](https://huggingface.co/lmstudio-community/SmolLM2-135M-Instruct-GGUF/tree/bc0c9750aafd6018c0bf14262d2e6a58017bf500). These checks establish that the integration works on those fixtures. Other repositories may require a different architecture, tokenizer, license or engine.

The first installed pass exposed two gaps that direct adapter tests missed. The MLX-LM argument list was rejected before the engine started. The portable installation also lacked the sensitivity table required by discovery. Build 21 includes both fixes. The installed Max Plus service reached readiness in about 13 seconds from a stopped headless launch. This is a single observation, not a performance benchmark.

## Installed app cold start

After the initial Keychain approval, build 21 loaded the existing library. The app quit while idle, and both ports closed. Launch Services reopened the installed app without another approval. The router and engine became ready in 20.39 seconds, both descended from the new app process, with Max Plus, 65,536 tokens of context and INT8 KV. This measures one application and engine restart on an already running Mac. It excludes installation, downloads and first-time authorization.

The native window showed Ready. A temporary chat ran 137 × 29 through Calculator and displayed 3973. A follow-up used that result and returned 4000 after adding 27. The Stop button cancelled a long reply and the next message completed. Discarding the temporary chat left the encrypted archive byte-identical to the backup. The model browser showed both starter models, and Model Studio reported the M4 profile and weight editor ready. The native live suite, web UI and public tools passed against the app-owned services.

With the text editor focused, Escape failed to stop generation twice in build 21. Build 22 routes plain Escape from the editor to the existing stop action while a response is running. Modified keys and active input-method composition stay with AppKit. The locally signed replacement triggered a fresh Keychain prompt. The bundled runtime installer, routing scripts and backend manifests match build 21 byte for byte.

After approval, build 22 loaded Max Plus. A second normal quit released both ports and a Launch Services restart reached readiness in **20.29 seconds** without another Keychain prompt. Both listening processes belonged to the new app process. The native window showed Max Plus ready. While a long response streamed, a new draft was entered. Escape stopped the response, exposed Retry and left the draft intact. Sending it ran Calculator and returned the expected 3973. The test chat was discarded. The native, web UI and online tool suites passed against the newly started services. All 125 installed service and runtime manifest entries were checked again against build 22. The encrypted archive and Studio 3.5 executable still matched their pre-install copies.

The previous chart symptom after sleep was covered by streaming and recovery tests without reproducing that hardware event.

## Reproduce

From the checkout on Apple silicon, run the [contributor checks](../../../CONTRIBUTING.md) and [image verification](../../../Docs/Distribution.md). To exercise the packaged routes with a separate, idle core installation and local fixtures, set the paths below to your own assets.

```sh
MAXPLUS_HUB_LIVE_TEST=1 swift test --disable-automatic-resolution -j 5
python3 -B Build/test_mlx_router.py \
  --packaged "/Applications/0xTensor.app/Contents/Resources" \
  --core "$HOME/Library/Application Support/0xTensor/Core-v1/outputs/Heretic Max Plus" \
  --mlx-home "$HOME/Library/Application Support/0xTensor/Providers" \
  --mlx-model "$MLX_FIXTURE" --gguf-model "$GGUF_FIXTURE"
```

The script requires the pinned instruct GGUF fixture. It uses temporary loopback ports, synthetic requests and checks the supplied runtime inventory after shutdown. See [MLX-LM verification](../../../Docs/MLXProvider.md) and [llama.cpp checks](../../../Docs/PortableLlama.md).

### Installed backend contracts

Run the launcher test separately with both ports free. Set `FIXTURES` to a disposable directory. Give it a `Service` directory with links to the verified installation's `runtime`, `app` and `tools`. Copy the two small fixtures above to `model/` and `model.gguf`. Copy the verified MLX pack tree under `Library/Application Support/0xTensor/Providers` inside the fixture directory. Preserve private permissions on that tree. The optional starter check needs the full installation and uses its normal per-profile caches.

```sh
APP="$HOME/Applications/0xTensor.app"
export TENSOR_RESOURCES="$APP/Contents/Resources"
export MAXPLUS_SERVICE="$HOME/Library/Application Support/0xTensor/Local-v1/outputs/Heretic Max Plus"
TENSOR_TEST_STARTERS=1 TENSOR_LAUNCH_FIXTURES="$FIXTURES" \
  swift test --filter packagedProviderLaunch
```

For the weight editor, set `SCRATCH` to a new private APFS directory. The following writes an independent mixed-precision candidate and draft selector into that directory. It can take several minutes. The Swift verifier should read the new output, even if the same recipe already exists in your library.

```sh
HOME="$SCRATCH" "$MAXPLUS_SERVICE/runtime/python/bin/python3" -I -B \
  "$TENSOR_RESOURCES/Discovery.py" "${MAXPLUS_SERVICE%/*}" 22 85 all 50
MAXPLUS_DISCOVERY_ROOT="$MAXPLUS_SERVICE" \
  TENSOR_CANDIDATE_STORAGE="$SCRATCH/Library/Application Support/Heretic Max Plus/Models" \
  swift test --filter verifyInstalledDiscoveryInputs
```

Open the installed app with Max Plus selected. Run these checks one at a time. The first two use synthetic local requests. The last one contacts public search providers and example.org.

```sh
MAXPLUS_LIVE=1 swift test --filter liveService
"$MAXPLUS_SERVICE/tools/playwright/driver/node" Build/test_web_chat.cjs
MAXPLUS_PUBLIC_TOOLS=1 swift test --filter publicToolRoundTrips
```
