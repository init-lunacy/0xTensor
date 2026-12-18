# Dependencies and attribution

The native app pins its Swift dependencies in [Package.resolved](Package.resolved). The [release builder](Build/bundle.zsh) collects their license texts and the runtime notices into `Contents/Resources/Notices.txt`.

| Dependency | Revision | Purpose |
| --- | --- | --- |
| [MarkdownUI](https://github.com/gonzalezreal/swift-markdown-ui/blob/5f613358148239d0292c0cef674a3c2314737f9e/LICENSE) | 2.4.1 | SwiftUI Markdown rendering |
| [swift-cmark](https://github.com/swiftlang/swift-cmark/blob/08ddb528923cc1a6527e02b7a1aee9e516ca749a/COPYING) | 0.9.0 | Markdown parsing |
| [NetworkImage](https://github.com/gonzalezreal/NetworkImage/blob/2849f5323265386e200484b0d0f896e73c3411b9/LICENSE) | 6.0.1 | Transitive dependency of MarkdownUI |

The full application uses a separately installed Max Plus runtime, stock and tuned engine files, local model assets and a local Highlight.js 11.12.0 asset. The optional GGUF integration uses an existing llama.cpp binary. The [setup guide](Docs/GettingStarted.md) describes their locations. These components and model weights are outside the source package.

The native app artwork comes from [Artwork.swift](Build/Artwork.swift). The [gallery](Docs/Media/README.md) describes the sources for the marketing screenshots.
