#!/bin/zsh
# Only release builds with a configured public update key link Sparkle.
set -euo pipefail
archive="$PWD/.build/components/Sparkle.tar.xz"
mkdir -p .build/components
if [[ ! -f "$archive" ]]; then
  curl -qfsSL --proto '=https' --retry 3 'https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-2.11.0.tar.xz' -o "$archive.part"
  mv "$archive.part" "$archive"
fi
echo "34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e  $archive" | shasum -a 256 -c -
mkdir -p .build/Sparkle
tar -xJf "$archive" -C .build/Sparkle ./Sparkle.framework ./bin ./LICENSE
