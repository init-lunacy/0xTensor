#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h:h}"
mkdir -p .build/mobile-voice
cache="$PWD/.build/mobile-voice"
fetch() {
    local url="$1" file="$2" digest="$3"
    if [[ ! -e "$file" ]]; then curl -fsSL --retry 2 "$url" -o "$file.partial"; mv "$file.partial" "$file"; fi
    printf '%s  %s\n' "$digest" "$file" | shasum -a 256 -c -
}
fetch https://github.com/ggml-org/whisper.cpp/releases/download/v1.9.2/whisper-v1.9.2-xcframework.zip "$cache/framework.zip" af74fed13ea7f2d5ca2a39d9f58ec177713fafd7cab63aef4e27b79f3ceca80b
fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-base.bin "$cache/ggml-base.bin" 60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe
unzip -qo "$cache/framework.zip" -d "$cache/apple"
