# Optional MLX-LM text provider

This provider is separate from Splash. It uses the trusted bundled CPython 3.13 and the existing verified NumPy/transformers/tokenizer dependencies, adding a private pack of five fixed upstream wheels. It neither runs pip nor changes the Splash runtime.

## Install and launch

Bundle `Build/MLXHost.py` as `Resources/MLXHost.py`, and keep `Build/Distribution/MLX.py` adjacent to `MLXLock.json` under `Resources/Distribution`. Those files belong in the signed app's resource inventory. Include both helpers and the lock digest in optimizer dependency fingerprints.

```sh
python3 -I -B Resources/Distribution/MLX.py install \
  --home "$HOME/Library/Application Support/0xTensor/Providers" \
  --cache "$HOME/Library/Application Support/0xTensor/ProviderDownloads" \
  --download

python3 -I -B Resources/MLXHost.py \
  --model /absolute/verified/local/model \
  --home "$HOME/Library/Application Support/0xTensor/Providers" \
  --port 8864 --context 8192 --memory-limit 23622320128
```

Use the verified core Python executable's absolute path in production. Omit `--download` for an offline installation from already verified cached wheels. Installation emits JSON progress and a final `{"ready":true,"pack":"…"}`. The host resolves the versioned pack name from the bundled lock. `--pack` allows a concrete pack path for tests. An absent pack fails; it does not download during inference. Provider and download folders must be private, user-owned directories, without symlink ancestors.

`MLXLock.json` pins MLX-LM 0.32.2, MLX 0.33.0, the matching macOS 26 arm64 Metal wheel, sentencepiece 0.2.3 and protobuf 7.37.1. Total download is 85,540,434 bytes. The pack retains its original wheels. Every launch rechecks their pinned sizes and SHA256, derives the exact extracted inventory from the wheels, and compares every installed file byte-for-byte. Extra/missing files, symbolic links, archive traversal, startup `.pth` hooks and package install scripts are rejected. Publication/signing and base-runtime verification remain the app's responsibility.

## Adapter contract

The server binds only `127.0.0.1`. It requires the exact Host header and rejects requests with an Origin. Endpoints:

- `GET /ready`, `/v1/models`, `/status` use the existing app schema.
- `POST /v1/chat/completions/count_tokens` counts the actual model chat template tokens.
- `POST /v1/chat/completions` supports text messages, JSON and SSE. Terminal SSE includes usage and measured decode rate, then `[DONE]`.
- `POST /cancel` cooperatively cancels current generation; closing the client connection does the same.

MLX loads and generates on the main thread. HTTP/control handlers remain responsive. One inference/count operation owns the gate until GPU work is synchronized. Successful cancellation permits reuse without reloading. Cancellation is checked at generation boundaries; native prefill must return to Python. Process termination remains the app's hard-stop mechanism.

Requests are limited to 2 MiB, 256 text messages, 4,096 output tokens and the smaller of the model's actual context or the configured maximum (up to 8,192). The host accepts temperature, top-p, min-p, top-k, seed, repetition/presence/frequency penalties. Seeded trials reset the MLX RNG before each request. Optimizer admission should expose only provider-supported dimensions. Tool calls, media, model Python, pickle weights and architectures requesting remote code are refused. Hugging Face/transformers offline flags and explicit local-only tokenizer loading prevent inference-time downloads. The app must verify model identity before launch; the host does not turn arbitrary folders into trusted checkpoints.

Memory uses native Darwin resident/footprint measurement, with a 100 ms watchdog covering load and inference. MLX allocator/cache limits are also set. Exceeding the sampled native ceiling terminates the provider with exit 71; inability to measure terminates with exit 70. This is a process safeguard, not a promise that a kernel cannot transiently allocate above the ceiling. Status reports measured current/peak memory and last decode metrics. Hardware thermal/pressure values remain explicitly unreported.

## Reuse a saved chat’s prompt

In the Mac app, open **Settings → Privacy → MLX-LM follow-ups** and enable **Reuse matching prompts**. It starts off. Select an MLX-LM text model and continue a saved local chat with a long first message. With reply statistics visible, hover over the numbers to see the reported reused token count. A short prompt, an unsupported model or a change near the start of the template may leave nothing to reuse. Max Plus runs on Splash and has its own caching policy.

- The native app issues a signed sequence number per active chat using a fresh process key. Only the app-owned MLX-LM engine can participate. Temporary, remote, voice, media, search and Studio turns receive no ticket. Proof processes receive no key. An unscoped request still works with ordinary prefill.
- The worker retains one RAM-only snapshot for at most 90 idle seconds. The 64 MiB cap applies to retained key and value tensors. Inference still requires memory for the model, active cache and generation. The worker skips retention without normal host pressure and at least 512 MiB of additional headroom under its process budget.
- After a user and assistant pair advances the history, the worker compares the actual templated token IDs in whole aligned blocks. It reprocesses the first differing block and all remaining text. This includes directives present on only one turn. Only standard MLX-LM KVCache layers are eligible. Other caches, non-default penalties and seeded requests fall back to full prefill. The previous entry is consumed once. No generated lookahead enters the snapshot.
- Switching chats, retrying, locking, stopping or turning off reuse retires the local scope. A signed clear request invalidates the provider entry and blocks late publication. If delivery fails, the old ticket is retired locally and the worker retains its idle expiry. Ending the worker drops the entire cache. The implementation never writes snapshots to disk.
- The SSE usage event preserves total prompt tokens. The optional `prompt_tokens_details.cached_tokens` count identifies reuse. A zero indicates a measured miss. Absence means unavailable.

The [native session](../Sources/MaxPlus/Engine/MLXPrefix.swift) and [provider slot](../Build/MLXPrefix.py) are the two ownership boundaries. The router forwards the ticket only for ordinary local MLX text generation. A ticket authorizes caching only. It does not provide authentication for the rest of the local API.

## Evidence

On 2026-12-19, the verified pack imported and ran on Apple M4 through the existing Splash CPython, without changes to that runtime. The [public SmolLM2-135M-Instruct-8bit fixture](https://huggingface.co/mlx-community/SmolLM2-135M-Instruct-8bit/tree/0f0d9b8218915bc34d401e1a340b8c049d300d5e) used 143,030,401 bytes of safetensors, LFS SHA256 `ec569c771e56424636be99625aba9031abc525a68a5f4ab16d678eca96fef12c`, checked before loading; tokenizer/config files were verified against the immutable commit metadata.

The real smoke confirmed readiness, exact template count (36 tokens), JSON inference (16 output tokens), SSE, seeded non-greedy replay, terminal token/rate metrics, explicit cancellation, disconnect cancellation, reuse after each cancellation, Origin rejection and graceful listener shutdown. Native footprint was approximately 0.9 GB. A separate fresh process with a 256 MiB ceiling exited with code 71 before readiness. All runs used OS-assigned scratch ports; existing ports 8863/8864 were untouched. This verifies this provider/fixture and the adapter contract, not compatibility or performance of every MLX model.

```sh
PYTHONDONTWRITEBYTECODE=1 python3 Build/test_mlx_provider.py
python3 -B Build/test_mlx_prefix.py
python3 -B Build/test_mlx_prefix_live.py --core /path/to/verified/Service --pack /path/to/verified/pack --model /path/to/pinned/fixture --step 256
PYTHONDONTWRITEBYTECODE=1 python3 Build/test_mlx_smoke.py \
  --python /path/to/trusted/python3 --pack /path/to/verified/pack --model /path/to/pinned/fixture
```

Offline tests cover atomic cached installation/reverification, tampered/extra/linked files, unsafe wheel entries, request/sampling limits and model-code refusal. The smoke requires native Metal and loopback access. No provider is installed system-wide.
