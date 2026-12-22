# Isolated Studio 5 provider screens

For fast, diagnostic-only policy pairs see [grouped exploration](explore.md).
For real Max Plus measurements see the [Splash screen](splash.md). The steps below cover imported fixture models.

Run after a debug Swift package build, from the project root. No GUI, install,
active engine switch or weight edits. The existing `.build/proof` v4 harness is
preserved. These are tiny-fixture plumbing checks, never model-quality or
conversation-performance certification.

```sh
python3 -B Benchmarks/Providers/link.py .
python3 -B Benchmarks/Providers/screen.py --backend llama --python '../Heretic Max Plus/runtime/python/bin/python3' --core '../Heretic Max Plus' --model .build/mlx-provider/SmolLM2-135M-Instruct-Q4_K_M.gguf --resources .build/debug-portable/0xTensor.app/Contents/Resources --evidence '../0xTensor Research/Studio 5/Providers'
python3 -B Benchmarks/Providers/screen.py --backend mlx --python '../Heretic Max Plus/runtime/python/bin/python3' --core '../Heretic Max Plus' --model .build/mlx-provider/model --pack .build/mlx-provider/packs/mlx-lm-0.32.2-metal-0.33.0-cp313-9e9ef97830b607b9 --resources .build/debug-portable/0xTensor.app/Contents/Resources --evidence '../0xTensor Research/Studio 5/Providers'
```

Resources must contain verified pinned provider helpers, Routing/apex.py and the
GGUF component manifest with its sibling Frameworks/llama. To measure the source
helpers, stage copies into an isolated app fixture first; record those identities.
The Swift module comes from the current debug build. Provider settings, model and
provider identities, production request encoding, policy traces, answer grader,
v5 scheduler, per-reply host headroom, local sealing and replay are exercised.
Three launches execute eight probes plus warm-up each. GGUF uses 4/6/4 threads;
MLX uses 256/512/256 prefill. Confirmation is never executed. A successful screen
that requires confirmation remains partial and grants no approval. Completed
screens replay in temporary SQLite. `--evidence` preserves campaign rows before
temporary data is removed. Keep provider runs serial and coordinate builds before
timings. Sandbox loopback binding may require escalation.

The separate `Build/test_studio5_sessions.py` accepts the same backend/core/model/
pack options. It compares fixed synthetic histories in fresh cold and normal
policy launches, exercises actual generated history separately, and verifies MLX
saved-chat scope, edited-prefix misses, new-thread isolation and reset. It records
matched hashes, exact template/output token counts, cache hits and response times.
No user cache participates. The normal policy stays identical to the host policy.
Cancellation uses the existing `Build/test_mlx_smoke.py` fixture. Time numbers
are diagnostic single-session observations; no performance recommendation follows.
