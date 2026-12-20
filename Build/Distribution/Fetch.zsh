#!/bin/zsh
# Build-time inputs only. The installed app can unpack both engines offline.
set -euo pipefail
dest=$1
mkdir -p "$dest"
cp Build/Distribution/{Bootstrap.zsh,Install.py,Downloads.py,Components.py,MLX.py,MLXLock.json,im4-error.json,Catalog.json,Runtime.sha256} "$dest/"
mkdir -p "$dest/Service/app"
cp Service/*.command "$dest/Service/"
cp Service/app/{*.py,*.cjs,*.css,*.html,*.js,engine} "$dest/Service/app/"
cache="$PWD/.build/components"
mkdir -p "$cache"
cd "$dest"
fetch_archive() {
  if [[ ! -f "$cache/$1" ]]; then
    curl --proto '=https' --proto-redir '=https' --fail --silent --show-error --location --retry 3 "$2" -o "$cache/$1.part"
    mv "$cache/$1.part" "$cache/$1"
  fi
  cp "$cache/$1" "$1"
}
fetch_archive Splash.tar.gz https://github.com/incoai/splash/releases/download/1.8.2/splash-1.8.2-arm64-macos26.tar.gz
fetch_archive Tools.tar.gz https://github.com/init-lunacy/0xTensor/releases/download/components-1/Tools.tar.gz
shasum -a 256 -c Runtime.sha256
tar -xOzf Splash.tar.gz splash-1.8.2-arm64-macos26/server/chat-assets/highlight-11.12.0.min.js > ../highlight.js
tar -xOzf Splash.tar.gz splash-1.8.2-arm64-macos26/LICENSE splash-1.8.2-arm64-macos26/THIRD_PARTY_NOTICES >> ../Notices.txt
