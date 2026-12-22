#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mode=${1:-release}
[[ "$mode" == release || "$mode" == debug ]] || exit 2
case "${2:-configured}" in
  portable)
    backend=--portable
    app="$PWD/.build/$mode-portable/0xTensor.app"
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
plate=Sources/MaxPlus/Components/BloomPlate.swift
if [[ ! -e Resources/Max.icns || ! -e Resources/Bloom.png || "$plate" -nt Resources/Max.icns || Build/Artwork.swift -nt Resources/Max.icns ]]; then
  swiftc -parse-as-library Build/Artwork.swift "$plate" -o .build/BloomArtwork
  .build/BloomArtwork
  iconutil -c icns .build/Max.iconset -o Resources/Max.icns
fi
# Assemble in an empty directory. A failed build leaves the previous app usable.
destination="$app"
stage=$(mktemp -d "$PWD/.build/bundle.XXXXXXXX")
app="$stage/0xTensor.app"
assets="$app/Contents/Resources"
mkdir -p "$assets" "$app/Contents/MacOS"
cp ".build/$mode/MaxPlus" "$app/Contents/MacOS/MaxPlus"
cp Resources/{Adapter.py,Bloom.png,Max.icns} "$assets/"
cp Build/{StudioImport,LlamaHost,MLXHost,MLXPrefix}.py "$assets/"
cat LICENSE .build/checkouts/{swift-markdown-ui/LICENSE,swift-cmark/COPYING,NetworkImage/LICENSE} > "$assets/Notices.txt"
if [[ "$backend" == --portable ]]; then
  zsh Build/Distribution/Fetch.zsh "$assets/Distribution"
else
  cp "$backend/runtime/server/chat-assets/highlight-11.12.0.min.js" "$assets/highlight.js"
  cat "$backend/runtime/THIRD_PARTY_NOTICES" >> "$assets/Notices.txt"
fi
python3 Build/metadata.py "$app" "$backend"
mkdir -p "$app/Contents/Helpers"
cp ".build/$mode/FormulaRenderer" "$app/Contents/Helpers/"
ditto ".build/$mode/SwiftMath_SwiftMath.bundle" "$app/Contents/Helpers/SwiftMath_SwiftMath.bundle"
cat .build/checkouts/SwiftMath/LICENSE >> "$assets/Notices.txt"
if [[ "$mode" == release ]]; then strip -S "$app/Contents/Helpers/FormulaRenderer"; fi
if [[ "$backend" == --portable ]]; then
  strip -S "$app/Contents/MacOS/MaxPlus"
fi
if [[ "$backend" == --portable ]]; then
  zsh Build/Updates/embed.zsh "$app"
fi
if [[ "${TENSOR_NANO:-1}" == 1 ]]; then
  python3 Build/Transcription/prepare.py "$app"
fi
cp Build/Live/voice.py "$app/Contents/Resources/LiveSpeech.py"
if [[ "${TENSOR_PHONON:-0}" == 1 ]]; then
  zsh Build/Phonon/build.zsh mac
  cp .build/duplex/probe "$app/Contents/Helpers/Phonon"
  cp .build/duplex/SmartTurn.bin "$app/Contents/Resources/"
  cat Build/SmartTurn/LICENSE >> "$assets/Notices.txt"
fi
python3 Build/DMG/sign.py "$app"
mkdir -p "${destination:h}"
if [[ -e "$destination" ]]; then
  mv "$destination" "$(mktemp -d "$PWD/.build/previous.XXXXXXXX")/"
fi
mv "$app" "$destination"
rmdir "$stage"
echo "$destination"
