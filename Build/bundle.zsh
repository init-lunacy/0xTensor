#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mode=${1:-release}
[[ "$mode" == release || "$mode" == debug ]] || exit 2
case "${2:-configured}" in
  portable)
    backend=--portable
    # Start clean so old resources or local configuration cannot enter a disk image.
    app="$PWD/.build/$mode-portable/0xTensor.app"
    if [[ -e "$app" ]]; then
      mv "$app" "$(mktemp -d "$PWD/.build/previous.XXXXXXXX")/"
    fi
    ;;
  configured)
    backend="${MAX_PLUS_HOME:-${PWD:h}/Heretic Max Plus}"
    [[ -x "$backend/Start Heretic Max Plus.command" ]] || { echo 'Select the Max Plus folder with MAX_PLUS_HOME'; exit 1; }
    app="$PWD/.build/$mode-bundle/0xTensor.app"
    ;;
  *) echo "Expected configured or portable" >&2; exit 2 ;;
esac
flags=()
if [[ "$backend" == --portable && -n "${SPARKLE_PUBLIC_KEY:-}" ]]; then
  zsh Build/Updates/prepare.zsh
  flags=(-Xswiftc -F -Xswiftc "$PWD/.build/Sparkle" -Xlinker -F -Xlinker "$PWD/.build/Sparkle"
    -Xlinker -rpath -Xlinker '@executable_path/../Frameworks')
fi
swift build -c "$mode" --disable-automatic-resolution -j 5 "${flags[@]}"
if [[ ! -e Resources/Max.icns || ! -e Resources/Bloom.png ]]; then
  swift Build/Artwork.swift
  iconutil -c icns .build/Max.iconset -o Resources/Max.icns
fi
assets="$app/Contents/Resources"
mkdir -p "$assets" "$app/Contents/MacOS"
cp ".build/$mode/MaxPlus" "$app/Contents/MacOS/MaxPlus"
cp Resources/{Guardian.zsh,Managed.zsh,Adapter.py,Bloom.png,Max.icns} Resources/Lab/*.json "$assets/"
mkdir -p "$assets/Routing"
cp Resources/Routing/*.py "$assets/Routing/"
cp Build/{Calibrate,Discovery,StudioImport,LlamaHost,MLXHost}.py Docs/AgentGuide.md "$assets/"
cat LICENSE .build/checkouts/{swift-markdown-ui/LICENSE,swift-cmark/COPYING,NetworkImage/LICENSE} > "$assets/Notices.txt"
if [[ "$backend" == --portable ]]; then
  zsh Build/Distribution/Fetch.zsh "$assets/Distribution"
else
  cp "$backend/runtime/server/chat-assets/highlight-11.12.0.min.js" "$assets/highlight.js"
  cat "$backend/runtime/THIRD_PARTY_NOTICES" >> "$assets/Notices.txt"
fi
python3 Build/metadata.py "$app" "$backend"
helper="$app/Contents/Helpers/MaxPlusLab"
mkdir -p "$app/Contents/Helpers"
source Build/optimizer-sources.zsh
swiftc -swift-version 6 -parse-as-library -O Build/MaxPlusLab.swift "${optimizer_sources[@]}" -o "$helper"
if [[ "$backend" == --portable ]]; then
  strip -S "$helper" "$app/Contents/MacOS/MaxPlus"
fi
zsh Benchmarks/build.zsh "$app/Contents/Helpers/OptimizerBench"
if [[ "$backend" == --portable ]]; then
  zsh Build/Updates/embed.zsh "$app"
fi
python3 Build/DMG/sign.py "$app"
echo "$app"
