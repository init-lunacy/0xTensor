#!/bin/zsh
# GitHub-hosted release runner only. Never modify a developer's login keychain.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]]
if [[ -z "${SIGNING_IDENTITY:-}" ]]; then
  [[ -z "${SPARKLE_PUBLIC_KEY:-}" ]] || { print -u2 'Configure Developer ID before enabling Sparkle.'; exit 1; }
  exec zsh Build/dmg.zsh
fi
: "${DEVELOPER_ID_P12:?Missing Developer ID}" "${P12_PASSWORD:?Missing certificate password}"
: "${NOTARY_KEY_P8:?Missing notary key}" "${NOTARY_KEY_ID:?Missing key ID}" "${NOTARY_ISSUER:?Missing issuer}"
umask 077
tmp=$(mktemp -d "$RUNNER_TEMP/tensor.XXXXXXXX")
keychain="$tmp/signing.keychain-db"
trap 'security delete-keychain "$keychain" >/dev/null 2>&1 || true; rm -rf "$tmp"' EXIT
password=$(openssl rand -hex 32)
print -rn -- "$DEVELOPER_ID_P12" | base64 -D > "$tmp/identity.p12"
print -r -- "$NOTARY_KEY_P8" > "$tmp/notary.p8"
security create-keychain -p "$password" "$keychain"
security unlock-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security import "$tmp/identity.p12" -k "$keychain" -P "$P12_PASSWORD" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain"
export NOTARY_PROFILE=tensor-release
xcrun notarytool store-credentials "$NOTARY_PROFILE" --key "$tmp/notary.p8" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER" --keychain "$keychain"
export NOTARY_KEYCHAIN="$keychain"
unset DEVELOPER_ID_P12 P12_PASSWORD NOTARY_KEY_P8 NOTARY_KEY_ID NOTARY_ISSUER
zsh Build/dmg.zsh
