#!/bin/zsh
# Package only the public build. Never copy the configured installation to a release.
set -euo pipefail
cd "${0:A:h:h}"
[[ "$(uname -m)" == arm64 ]] || { echo 'Build on Apple silicon.' >&2; exit 1; }
zsh Build/bundle.zsh release portable
app=".build/release-portable/0xTensor.app"
codesign --verify --deep --strict "$app"
[[ "$(plutil -extract MaxPlusPortable raw "$app/Contents/Info.plist")" == true ]]
resources="$app/Contents/Resources"
[[ -s "$resources/ManagedBackend.json" && -x "$resources/Distribution/Service/app/engine" ]]
(cd "$resources/Distribution" && /usr/bin/shasum -a 256 -c Runtime.sha256)
"$app/Contents/Helpers/OptimizerBench" research check < Docs/Auto/Studio35/Proposal.json |
  python3 -c 'import json,sys; assert json.load(sys.stdin)["comparison"]["cases"] == 96'

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/0xTensor.app"
ln -s /Applications "$stage/Applications"
mkdir -p .build/dist
cd .build/dist
# Allow room for filesystem metadata in the staging image. UDZO compresses unused blocks.
size_kb=$(du -skA "$stage" | awk '{print $1}')
hdiutil create -ov -fs HFS+ -size "$((size_kb + 65536))k" -volname 0xTensor -srcfolder "$stage" -format UDZO 0xTensor.dmg
hdiutil verify 0xTensor.dmg
shasum -a 256 0xTensor.dmg > 0xTensor.dmg.sha256
shasum -a 256 -c 0xTensor.dmg.sha256
