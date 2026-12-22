# Dependencies and attribution

The native app pins its Swift dependencies in [Package.resolved](Package.resolved). The [release builder](Build/bundle.zsh) collects their license texts and the runtime notices into `Contents/Resources/Notices.txt`.

| Dependency | Revision | Purpose |
| --- | --- | --- |
| [MarkdownUI](https://github.com/gonzalezreal/swift-markdown-ui/blob/5f613358148239d0292c0cef674a3c2314737f9e/LICENSE) | 2.4.1 | SwiftUI Markdown rendering |
| [swift-cmark](https://github.com/swiftlang/swift-cmark/blob/08ddb528923cc1a6527e02b7a1aee9e516ca749a/COPYING) | 0.9.0 | Markdown parsing |
| [NetworkImage](https://github.com/gonzalezreal/NetworkImage/blob/2849f5323265386e200484b0d0f896e73c3411b9/LICENSE) | 6.0.1 | Transitive dependency of MarkdownUI |
| [SwiftMath](https://github.com/mgriebling/SwiftMath/blob/404bdc709e43d0940e27969db0d98adc6ff39c4b/LICENSE) | 1.8.1 | Offline typesetting inside the FormulaRenderer helper |

Builds with the speech pack also include weights converted from [Smart Turn v3.2](https://huggingface.co/pipecat-ai/smart-turn-v3) ([BSD 2-Clause](Build/SmartTurn/LICENSE)). The builder adds that license to `Notices.txt`. The public disk image leaves the speech pack out.

SwiftMath ships with the licenses for its math fonts in the helper’s adjacent `SwiftMath_SwiftMath.bundle/mathFonts.bundle` directory.

## Bundled runtime

The [MIT license](LICENSE) covers original 0xTensor code. Each upstream component keeps its own license. [Splash 1.8.2](https://github.com/incoai/splash/releases/tag/1.8.2) provides the Metal engine, Python runtime, web assets and Highlight.js. The [adapted chat page](Service/app/chat.html) retains the [Apache 2.0 license](Service/LICENSE) and [upstream notices](Service/THIRD_PARTY_NOTICES).

The [versioned support files](https://github.com/init-lunacy/0xTensor/releases/tag/components-1) supply the tuned Metal library, adapter host, [SymPy](https://github.com/sympy/sympy) and [mpmath](https://github.com/mpmath/mpmath) with their licenses. The [change notice](Build/Distribution/NOTICE.txt) identifies upstream revisions and modifications. The build verifies both [runtime hashes](Build/Distribution/Runtime.sha256).

## Downloaded during setup

| Component | Source and purpose |
| --- | --- |
| Model | [Imprint Labs Swift Qwen4 35B-A3B](https://huggingface.co/imprintlabs/Swift-Qwen4-35B-A3B-MLX-Imprint) is shared by both profiles. [DFlash2](https://huggingface.co/incoai/Qwen4-35B-A3B-DFlash2) supplies draft tokens. Setup keeps their model cards and licenses. |
| Max Plus | The projection pack contains edits derived from [Heretic](https://huggingface.co/OS-Software/Swift-Qwen4-35B-A3B-Uncensored-Heretic), [Heretic GGUF](https://huggingface.co/OS-Software/Swift-Qwen4-35B-A3B-Uncensored-Heretic-GGUF) and [Unsloth Qwen4](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF). Setup reconstructs the tuned profile locally and preserves the original checkpoint. |
| Browser | [Playwright 1.66.0](https://pypi.org/project/playwright/1.66.0/) provides its driver and Node executable. [Chrome for Testing](https://googlechromelabs.github.io/chrome-for-testing/) supplies Chrome Headless Shell 160.0.8195.19 directly from Google. |

The [download catalog](Build/Distribution/Catalog.json) pins file locations, sizes and SHA-256 digests. See the [setup guide](Docs/GettingStarted.md) for storage paths. In 4.0, the portable build ships the [llama.cpp b13526](https://github.com/ggml-org/llama.cpp/releases/tag/b13526) arm64 runtime and license. Configured builds retain their original external binary. The optional [MLX-LM pack](Docs/MLXProvider.md) preserves the five [locked wheels](Build/Distribution/MLXLock.json) and their licenses. Signed update builds bundle [Sparkle 2.11.0](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.0) with its notices. [dmgbuild](https://github.com/dmgbuild/dmgbuild) is used at packaging time only.

The native app artwork comes from [Artwork.swift](Build/Artwork.swift). The [gallery](Docs/Media/README.md) describes the sources for the marketing screenshots.
