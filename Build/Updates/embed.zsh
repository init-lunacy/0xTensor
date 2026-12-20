#!/bin/zsh
set -euo pipefail
app=$1
archive=.build/components/llama.tar.gz
if [[ ! -f "$archive" ]]; then
  curl -qfsSL --proto '=https' --retry 3 https://github.com/ggml-org/llama.cpp/releases/download/b13526/llama-b13526-bin-macos-arm64.tar.gz -o "$archive.part"
  mv "$archive.part" "$archive"
fi
zsh Build/Distribution/Llama.zsh "$app"
cat "$app/Contents/Resources/llama-LICENSE" >> "$app/Contents/Resources/Notices.txt"
if [[ -n "${SPARKLE_PUBLIC_KEY:-}" ]]; then
  mkdir -p "$app/Contents/Frameworks"
  ditto .build/Sparkle/Sparkle.framework "$app/Contents/Frameworks/Sparkle.framework"
  cat .build/Sparkle/LICENSE >> "$app/Contents/Resources/Notices.txt"
fi
