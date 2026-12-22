# Engine support

This guide describes the unreleased working tree. The downloadable 4.0 Beta 1 is an older build. Model choice and engine eligibility remain in the app; Model Studio and tuning workflows are retired. Historical provider research is in the [research archive](../Archive/Research/README.md).

| Provider | Inputs | Scope |
| --- | --- | --- |
| Splash, stock or tuned | Starter pair, or a verified compatible model with a matching DFlash2 draft | Local chat and tools; vision on the starter profiles |
| [llama.cpp](PortableLlama.md) | A supported single-file GGUF import | Text chat; tool support depends on the model and route |
| [MLX-LM](MLXProvider.md) | Compatible text-only MLX weights, configuration and tokenizer | Local text chat through the optional verified provider pack |
| MLX-VLM | No generic provider pack ships | Unavailable in this working tree |

## Eligibility and selection

The model Library shows compatible engines for the immutable local import. [Compatibility](../Sources/MaxPlus/Models/Compatibility.swift) explains the choices; [Backends](../Sources/MaxPlus/Engine/Backends.swift) validates launch settings. An extension, Hub tag or checksum alone cannot establish compatibility, tool behavior or vision support.

**Test and use** verifies the selected local files and a short reply before committing a choice. It establishes that a reply completed, not accuracy or performance. The operation rechecks authority and restores the prior selection on failure. A downloaded model is never promoted merely because the transfer finished.

## Runtime ownership

Splash uses its pinned native engine rather than MLX-LM. Its supported model families and drafts remain constrained by that runtime. The optional MLX-LM pack is a separate provider, implemented in `Build/Distribution/MLX.py` with wheel pins in `MLXLock.json` and the adapter in `Build/MLXHost.py`. It is installed outside the pinned Splash runtime. Replacing packages inside the existing runtime would invalidate its manifests.

Portable builds include the verified llama.cpp runtime. Configured builds can use a pinned local binary when supported by the build. The app pairs its router with the client and preserves the older runtime; admission still requires compatible files and process ownership.

## Verification limits

Provider fixture and smoke checks cover specific versions, models and controls. A successful fixture does not establish arbitrary Hub-model support, model quality or current throughput. Vision needs a compatible provider and image-path verification; an upstream MLX-VLM wheel is not a packaged, verified provider.

See [model downloads](Hub.md), [installation](GettingStarted.md) and the [implementation plan](ImplementationPlan.md) for current boundaries and remaining proof.
