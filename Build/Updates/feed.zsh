#!/bin/zsh
# Sign only the verified final release artifact. Private material stays on stdin.
set -euo pipefail
cd "${0:A:h:h:h}"
tag=$1
[[ -n "${SPARKLE_PUBLIC_KEY:-}" && -n "${SPARKLE_PRIVATE_KEY:-}" ]]
[[ "$tag" == "v$(plutil -extract CFBundleShortVersionString raw .build/release-portable/0xTensor.app/Contents/Info.plist)" ]]
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp .build/dist/0xTensor.dmg "$work/"
cp Build/Release.md "$work/0xTensor.md"
print -rn -- "$SPARKLE_PRIVATE_KEY" | env -u SPARKLE_PRIVATE_KEY .build/Sparkle/bin/generate_appcast \
  --ed-key-file - --embed-release-notes --download-url-prefix "https://github.com/init-lunacy/0xTensor/releases/download/$tag/" "$work"
python3 - "$work/appcast.xml" "$tag" <<'PY'
import sys, xml.etree.ElementTree as ET
item = ET.parse(sys.argv[1]).find("./channel/item/enclosure")
assert item is not None and item.get("url") == "https://github.com/init-lunacy/0xTensor/releases/download/" + sys.argv[2] + "/0xTensor.dmg"
assert any(k.endswith("}edSignature") and v for k,v in item.attrib.items())
PY
cp "$work/appcast.xml" .build/dist/appcast.xml
