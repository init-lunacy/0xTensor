#!/bin/zsh
# Optional. Keep ordinary Swift builds independent of the Rust toolchain.
set -eu
cd "${0:A:h:h:h}"
export PATH="/opt/homebrew/opt/rustup/bin:$PATH"
export CARGO_TARGET_DIR="$PWD/.build/duplex/target"
export RUSTFLAGS="-C target-cpu=apple-m1"
export MACOSX_DEPLOYMENT_TARGET=26.0 IPHONEOS_DEPLOYMENT_TARGET=18.0
case "$1" in
  mac)
    cargo build --manifest-path Build/Phonon/Cargo.toml --locked --release -j 3
    swiftc -swift-version 6 -O -I Build/Phonon/include -L "$CARGO_TARGET_DIR/release" \
      Sources/MaxPlus/Voice/NativePhonon.swift Build/Phonon/Worker.swift -o .build/duplex/probe
    ;;
  phone)
    cargo build --manifest-path Build/Phonon/Cargo.toml --locked --release -j 3 --target aarch64-apple-ios
    python3 -B Build/Phonon/assets.py
    ;;
  *) echo 'Use mac or phone'; exit 2 ;;
esac
.build/voice2/env/bin/python3 -B Build/SmartTurn/export.py \
  .build/voice2/assets/smart-turn-v3/smart-turn-v3.2-cpu.onnx .build/duplex/SmartTurn.bin
