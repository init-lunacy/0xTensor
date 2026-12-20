# Portable llama.cpp provider

The portable app embeds the official [ggml-org/llama.cpp b13526 arm64 release](https://github.com/ggml-org/llama.cpp/releases/tag/b13526), rather than requiring Docker. The original configured Docker variant is retained for development bundles without `StudioLlamaBundled`.

## Build contract

`Build/Distribution/Llama.zsh APP_PATH` consumes `.build/components/llama.tar.gz`. The archive must match SHA256 `4e5908c1dcbea76e7465485be630e2799a56dab5015f1fbed447546a7f7c40d5`, downloaded from:

https://github.com/ggml-org/llama.cpp/releases/download/b13526/llama-b13526-bin-macos-arm64.tar.gz

The script validates the archive, resolves only flat upstream library aliases, and stages regular copies of `llama-server` and required dylibs under `Contents/Frameworks/llama`. The upstream license is retained under `Contents/Resources/llama-LICENSE`. It neither installs system software nor downloads models. The server loads libraries through its upstream relative rpaths. The runtime was inspected and exercised after relocation.

Portable metadata sets `StudioLlamaBundled=true`. `Build/DMG/sign.py` signs inner Mach-O components, generates `Contents/Resources/Llama.json` containing the exact flat inventory and post-sign SHA256 of every component, then seals the manifest in the outer application signature. Generate hashes after inner signing: signing changes Mach-O bytes. Repackaging must preserve this order.

Developer ID builds use hardened runtime and the same team for all libraries. The ad hoc build keeps the upstream non-hardened mode for the llama-server executable only, since ad hoc identities have no matching Team ID for library validation. The outer app remains hardened. Packaging executes the final signed server with `--version` to catch linkage problems.

Swift verifies exact inventory, regular files, executable server and every hash before deployment. `Build/LlamaHost.py` independently selects and verifies the same bundle. A missing, modified or incomplete bundled runtime fails closed; it cannot silently fall back to Docker. Development bundles retain the original Docker executable and `StudioLlamaSHA` verification.

## Runtime boundary

The bridge preserves the application's text-only OpenAI-compatible API. Native llama.cpp listens on a Unix socket in a private temporary directory. The bridge checks the socket type and owner before use, strips inherited DYLD/GGML/LLAMA override variables, and exposes only its existing guarded loopback adapter. It rejects browser Origins, enforces the single-operation gate and model/memory limits, and tears down the native child and socket directory on graceful termination. No model or template code is executed from a downloaded repository.

The bridge's default port remains 8864. The Python `main(..., port=..., resources=...)` keyword arguments exist for isolated smoke tests; production launch arguments remain unchanged. No environment variable can redirect production binary selection.

## Evidence

On 2026-12-19, the relocated runtime reported build 13526, commit `d2413cefa`. The isolated real inference smoke used the official [ggml-org stories15M Q8 GGUF](https://huggingface.co/ggml-org/models-moved/blob/4cd12190a40543c61bad59a1b8d982dfc48de020/tinyllamas/stories15M-q8_0.gguf), 26,671,328 bytes, SHA256 `2eda49203f2f044f3dddf29a7dd7cc861ef5a0340f518a19613d73ba6d9c06b6` checked before loading. On an OS-assigned unused scratch port it returned eight generated tokens (“One day, a little girl named Lucy”), measured 217,235,456 native resident/footprint bytes, rejected a browser Origin and exited with both the native child and adapter listener gone. Ports 8863/8864 and existing engines were untouched. This verifies plumbing and native execution, not model quality or speed.

```sh
PYTHONDONTWRITEBYTECODE=1 python3 Build/test_llama_portable.py
swift test --filter PortableLlama
PYTHONDONTWRITEBYTECODE=1 python3 Build/test_llama_portable.py --smoke /tmp/stories15M-q8_0.gguf
```

Four Python tests cover bundle selection and modified/extra/symlink/missing component rejection. Two Swift tests cover exact inventory, changed and extra libraries, symlinks, malformed paths and missing runtime. The smoke requires loopback binding permission and the pinned tiny fixture. The older Docker fixture script lacks app metadata; use this bundle-aware smoke for the portable provider.
