#!/bin/zsh
# Opt-in local release build. Requires the pinned Phonon assets and Rust target.
set -eu
cd "${0:A:h:h:h}"
zsh Build/Phonon/build.zsh phone
python3 -B Build/Transcription/prepare.py --ios .build/asr/ios
xcodebuild -project iPhone/Tensor.xcodeproj -scheme Tensor -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath .build/iphone-speech \
  -disableAutomaticPackageResolution -jobs 2 TENSOR_PHONON=1 TENSOR_NANO=1 \
  'SWIFT_INCLUDE_PATHS="$(SRCROOT)/../Build/Phonon/include" "$(SRCROOT)/../.build/asr/ios"' \
  'LIBRARY_SEARCH_PATHS="$(SRCROOT)/../.build/duplex/target/aarch64-apple-ios/release" "$(SRCROOT)/../.build/asr/ios"' \
  'OTHER_LDFLAGS=$(inherited) -lTensorNano' "$@"
