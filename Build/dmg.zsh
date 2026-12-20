#!/bin/zsh
# Headless Finder layout. Build artifacts only; never package a configured installation.
set -euo pipefail
cd "${0:A:h:h}"
app="$PWD/.build/release-portable/0xTensor.app"
output="$PWD/.build/dist"
build=1
while (( $# )); do
  case "$1" in
    --app) app=${2:?Missing app path}; build=0; shift 2 ;;
    --output-dir) output=${2:?Missing output directory}; shift 2 ;;
    --skip-build) build=0; shift ;;
    *) echo 'Usage: Build/dmg.zsh [--app portable.app | --skip-build] [--output-dir directory]' >&2; exit 2 ;;
  esac
done
[[ "$(uname -m)" == arm64 ]] || { echo 'Build on Apple silicon.' >&2; exit 1; }
python=${DMG_PYTHON:-$PWD/.build/dmg-venv/bin/python3}
[[ -x "$python" ]] || { echo 'Prepare dmgbuild with the commands in Docs/Distribution.md.' >&2; exit 1; }
"$python" -c 'import importlib.metadata as m; assert all(m.version(n)==v for n,v in [s.strip().split("==") for s in open("Build/DMG/requirements.txt") if s.strip() and not s.startswith("#")]), "Install pinned DMG requirements"'
if [[ -n ${NOTARY_PROFILE:-} && -z ${SIGNING_IDENTITY:-} ]]; then
  echo 'NOTARY_PROFILE requires SIGNING_IDENTITY (Developer ID Application).' >&2; exit 2
fi
if (( build )); then
  zsh Build/bundle.zsh release portable
fi
[[ -d "$app" ]] || { echo "Missing app: $app" >&2; exit 1; }
[[ "$(plutil -extract MaxPlusPortable raw "$app/Contents/Info.plist")" == true ]] || { echo 'Only portable apps may be distributed.' >&2; exit 1; }
mkdir -p "$output"
output=${output:A}
work=$(mktemp -d "$output/.dmg-work.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
# Signing/stapling touches only this disposable copy, never the supplied app.
ditto "$app" "$work/0xTensor.app"
app="$work/0xTensor.app"
resources="$app/Contents/Resources"
[[ -s "$resources/ManagedBackend.json" && -x "$resources/Distribution/Service/app/engine" ]]
(cd "$resources/Distribution" && /usr/bin/shasum -a 256 -c Runtime.sha256)
"$app/Contents/Helpers/OptimizerBench" research check < Docs/Auto/Studio35/Proposal.json |
  python3 -c 'import json,sys; assert json.load(sys.stdin)["comparison"]["cases"] == 96'
python3 Build/DMG/sign.py "$app"
notarize() {
  local target=$1 label=$2
  local submit_status=0
  local -a keychain_args=()
  if [[ -n ${NOTARY_KEYCHAIN:-} ]]; then keychain_args=(--keychain "$NOTARY_KEYCHAIN"); fi
  xcrun notarytool submit "$target" --keychain-profile "$NOTARY_PROFILE" "${keychain_args[@]}" --wait --output-format json > "$work/$label-notary.json" || submit_status=$?
  cp "$work/$label-notary.json" "$output/$label-notary.json"
  (( submit_status == 0 )) || return "$submit_status"
  python3 - "$work/$label-notary.json" <<'PY'
import json, sys
result = json.load(open(sys.argv[1]))
if result.get("status") != "Accepted":
    raise SystemExit("Notarization failed: " + str(result))
PY
}
if [[ -n ${NOTARY_PROFILE:-} ]]; then
  ditto -c -k --keepParent "$app" "$work/app.zip"
  notarize "$work/app.zip" app
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
  spctl --assess --type execute --verbose=4 "$app"
fi
artwork="$work/artwork"
CLANG_MODULE_CACHE_PATH="$PWD/.build/dmg-module-cache" SWIFT_MODULECACHE_PATH="$PWD/.build/dmg-module-cache" \
  swift Build/DMG/Artwork.swift "$PWD" "$artwork"
tiffutil -cathidpicheck "$artwork/background.png" "$artwork/background@2x.png" -out "$artwork/background.tiff"
DMG_APP="$app" DMG_ARTWORK="$artwork" "$python" -m dmgbuild -s Build/DMG/settings.py 0xTensor "$work/0xTensor.dmg"
hdiutil verify "$work/0xTensor.dmg"
"$python" Build/DMG/verify.py "$work/0xTensor.dmg" > "$work/layout.json"
if [[ -n ${SIGNING_IDENTITY:-} ]]; then
  codesign --force --timestamp --sign "$SIGNING_IDENTITY" "$work/0xTensor.dmg"
  codesign --verify --strict "$work/0xTensor.dmg"
fi
if [[ -n ${NOTARY_PROFILE:-} ]]; then
  notarize "$work/0xTensor.dmg" dmg
  xcrun stapler staple "$work/0xTensor.dmg"
  xcrun stapler validate "$work/0xTensor.dmg"
  spctl --assess --type open --context context:primary-signature --verbose=4 "$work/0xTensor.dmg"
fi
# Publish outputs only after every selected gate passed. Checksum covers stapling.
cp "$work/0xTensor.dmg" "$output/0xTensor.dmg"
cp "$work/layout.json" "$output/0xTensor.layout.json"
cp "$artwork/layout-preview@2x.png" "$output/0xTensor-layout@2x.png"
if [[ -n ${NOTARY_PROFILE:-} ]]; then
  cp "$work/app-notary.json" "$work/dmg-notary.json" "$output/"
  echo 'Developer ID signed, notarized and stapled. Gatekeeper accepted app and image.' > "$output/0xTensor-signing.txt"
elif [[ -n ${SIGNING_IDENTITY:-} ]]; then
  echo 'Developer ID signed. NOT NOTARIZED; Gatekeeper acceptance has not been established.' > "$output/0xTensor-signing.txt"
else
  echo 'AD HOC SIGNED. NOT NOTARIZED. macOS may block this local/test build.' > "$output/0xTensor-signing.txt"
fi
(cd "$output" && shasum -a 256 0xTensor.dmg > 0xTensor.dmg.sha256 && shasum -a 256 -c 0xTensor.dmg.sha256)
cat "$output/0xTensor-signing.txt"
echo "$output/0xTensor.dmg"
