#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mode=${1:-release}
[[ "$mode" == release || "$mode" == debug ]] || exit 2
backend="${MAX_PLUS_HOME:-${PWD:h}/Heretic Max Plus}"
[[ -x "$backend/Start Heretic Max Plus.command" ]] || { echo 'Select the Max Plus folder with MAX_PLUS_HOME'; exit 1; }
swift build -c "$mode" --disable-automatic-resolution -j 5
if [[ ! -e Resources/Max.icns || Build/Artwork.swift -nt Resources/Max.icns ]];then
  swift Build/Artwork.swift
  iconutil -c icns .build/Max.iconset -o Resources/Max.icns
fi
app="$PWD/.build/$mode-bundle/Max Plus Studio 3.5.app"
assets="$app/Contents/Resources"
mkdir -p "$assets" "$app/Contents/MacOS"
cp ".build/$mode/MaxPlus" "$app/Contents/MacOS/MaxPlus"
cp Resources/{Guardian.zsh,Managed.zsh,Adapter.py,Bloom.png,Max.icns} Resources/Lab/*.json "$assets/"
mkdir -p "$assets/Routing"
cp Resources/Routing/*.py "$assets/Routing/"
cp Build/{Calibrate,Discovery,StudioImport,LlamaHost}.py Docs/AgentGuide.md "$assets/"
cp "$backend/runtime/server/chat-assets/highlight-11.12.0.min.js" "$assets/highlight.js"
cat .build/checkouts/{swift-markdown-ui/LICENSE,swift-cmark/COPYING,NetworkImage/LICENSE} "$backend/runtime/THIRD_PARTY_NOTICES" > "$assets/Notices.txt"
python3 Build/metadata.py "$app" "$backend"
helper="$app/Contents/Helpers/MaxPlusLab"
mkdir -p "$app/Contents/Helpers"
source Build/optimizer-sources.zsh
swiftc -swift-version 6 -parse-as-library -O Build/MaxPlusLab.swift "${optimizer_sources[@]}" -o "$helper"
codesign --force --options runtime --sign - "$helper"
zsh Benchmarks/build.zsh "$app/Contents/Helpers/OptimizerBench"
codesign --force --options runtime --sign - "$app/Contents/Helpers/OptimizerBench"
codesign --force --options runtime --entitlements Build/MaxPlus.entitlements --sign - "$app"
codesign --verify --strict "$app"
echo "$app"
