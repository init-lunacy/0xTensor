# Engine support in 0xTensor 4.0

| Provider | Inputs | Confirmed capabilities |
| --- | --- | --- |
| Splash, stock or tuned | Starter pair or locally verified compatible model and DFlash2 draft | Chat, tools, vision on the starter profiles, supported tuning controls |
| [llama.cpp](PortableLlama.md) | Single GGUF file | Text, calculator route and hardware-specific controls. Additional tools depend on the model. |
| [MLX-LM](MLXProvider.md) | Text-only MLX weights, configuration and tokenizer | Local text chat, sampling, usage metrics and routing comparisons |
| MLX-VLM | Under evaluation | No generic vision provider pack ships in this build |

## Current build

The pinned Splash 1.8.2 archive includes a self-contained CPython 3.13 runtime and its own native engine. Inspection of `.build/distribution/splash/python/lib/python3.13/site-packages` found transformers 5.15.1, NumPy, Pillow, tokenizers, safetensors, Hugging Face Hub, Jinja2 and PyYAML. It does **not** include `mlx`, `mlx_lm`, `mlx_vlm`, sentencepiece, protobuf, FastAPI, uvicorn, datasets, OpenCV, miniaudio or mlx-audio.

Splash's `install/families.py` declares specific supported families and drafts; an MLX-format checkpoint is not by itself evidence of Splash compatibility. The existing app's tuned and stock adapters use that native Splash engine, not MLX-LM. Adding an MLX Python package would therefore create a distinct provider, rather than expand Splash through a flag.

## MLX-LM: implemented optional text provider

[MLX-LM 0.32.2](https://pypi.org/project/mlx-lm/0.32.2/) publishes a platform-independent 546 kB wheel, requires Python 3.11+, and declares MLX >=0.32.2, NumPy, transformers >=5.7.0, sentencepiece, protobuf, PyYAML and Jinja2. The existing CPython and common dependencies were subsequently import-tested and used for real text generation through the separate verified pack.

Native compatibility is plausible: [MLX 0.33.0](https://pypi.org/project/mlx/0.33.0/) publishes a CPython 3.13/macOS 26 arm64 wheel, and declares the matching `mlx-metal==0.33.0` dependency. The corresponding [Metal wheel](https://pypi.org/project/mlx-metal/0.33.0/) is 82.4 MB compressed. The small MLX-LM wheel is not the entire download size. The implemented five-wheel pack totals 85,540,434 download bytes.

The separate verified text-provider pack is now implemented in `Build/Distribution/MLX.py` and `MLXLock.json`, with `Build/MLXHost.py` supplying the private adapter. Its real smoke covers inference, exact token counts, streaming metrics, seeded replay, cancellation/reuse and memory-limit termination. The pack stays outside the pinned Splash installation. Signed bundled lock metadata pins every wheel and every extracted byte is checked before import. Replacing packages inside the existing Splash runtime would break its manifests and blur ownership.

## MLX-VLM: feasible separate provider, broader packaging work

[MLX-VLM 0.8.5](https://pypi.org/project/mlx-vlm/0.8.5/) publishes a 4.1 MB wheel and requires Python 3.10+. Its declared dependencies additionally include datasets, miniaudio, mlx-audio, OpenCV, FastAPI, multipart, Starlette, uvicorn and websockets. Several are absent from Splash's runtime. These are base dependencies, not all optional training extras. The full transitive native footprint was not resolved here.

The [upstream project](https://github.com/Neywa-Labs/mlx-vlm) exposes an OpenAI-compatible server, local model paths, streaming, health checks and optional API-key authentication. It also has broad audio/video features and model-specific handling. A packaged and tested VLM provider is achievable, but is a larger independent integration than text-only MLX-LM. Image preprocessing, attachment limits, per-model capabilities, cancellation and checkpoint loading need actual tests. A filename or Hub tag cannot establish those capabilities.

## Support level for this release

The verified portable GGUF provider is executable now. Existing fixed Splash profiles retain their current support. The optional MLX-LM pack and bridge have real inference evidence for the pinned SmolLM2 fixture, and can be offered after the user selects and installs the pack. This is a distinct backend; an arbitrary MLX Hub download is not evidence of model compatibility. MLX-VLM should remain explicitly unavailable until its own verified dependency pack and image smoke exist. Its v0.8.5 package initializer eagerly imports conversion, decision, export and audio/image/video generation modules, so a small image-only dependency subset has not been established. Neither upstream wheel alone is a self-contained engine replacement.
