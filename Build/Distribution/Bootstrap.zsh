#!/bin/zsh
# Only bundled archives and the signed app's own installer may bootstrap Python.
set -euo pipefail
umask 077
cd "${0:A:h}"
home=$1
mkdir -p "$home"
[[ -d "$home" && ! -L "$home" && -O "$home" ]] || exit 1
echo '{"message":"Checking the included runtime…"}'
/usr/bin/shasum -a 256 -c Runtime.sha256 >/dev/null
scratch=$(/usr/bin/mktemp -d "$home/.bootstrap.XXXXXXXX")
trap '/bin/rm -rf "$scratch"' EXIT
/usr/bin/tar -xzf Splash.tar.gz -C "$scratch" --strip-components=1
"$scratch/python/bin/python3" -I -B Install.py "$home" "$scratch" &
child=$!
trap 'kill -TERM "$child" 2>/dev/null || true; wait "$child" || true; exit 130' TERM INT
wait "$child"
