#!/bin/zsh
# Only bundled archives and the signed app's own installer may bootstrap Python.
set -euo pipefail
unsetopt BG_NICE
umask 077
cd "${0:A:h}"
install_home=$1
operation=${2:-full}
case "$operation" in full|core|repair|repair-core|rollback|rollback-core) ;; *) echo '{"message":"Unknown setup operation.","failed":true}'; exit 2 ;; esac
mkdir -p "$install_home"
[[ -d "$install_home" && ! -L "$install_home" && -O "$install_home" ]] || exit 1
echo '{"message":"Checking the included runtime…"}'
/usr/bin/shasum -a 256 -c Runtime.sha256 >/dev/null
scratch=$(/usr/bin/mktemp -d "$install_home/.bootstrap.XXXXXXXX")
trap '/bin/rm -rf "$scratch"' EXIT
/usr/bin/tar -xzf Splash.tar.gz -C "$scratch" --strip-components=1
"$scratch/python/bin/python3" -I -B Install.py "$install_home" "$scratch" "$operation" &
child=$!
trap 'kill -TERM "$child" 2>/dev/null || true; wait "$child" || true; exit 130' TERM INT
wait "$child"
