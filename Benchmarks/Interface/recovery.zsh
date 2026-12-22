#!/bin/zsh
# Supply a dedicated, shut-down simulator. No graphical Simulator launch.
set -eu
cd "${0:A:h:h:h}"
sim=${1:?Supply the test simulator UDID}
mkdir -p .build/continuity
xcrun --sdk iphonesimulator swiftc -swift-version 6 -parse-as-library -D DEBUG -target arm64-apple-ios26.0-simulator -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
  Benchmarks/Interface/PhoneRecovery.swift \
  iPhone/{PhoneEntry,Companion,PhoneStyle,PhoneNano,ScanText,Dictation,PhoneRecorder,VoiceComposer,Activity/VoiceNotice}.swift \
  Sources/MaxPlus/Continuity/{DeviceCredential,LocalRoute,PhoneDrafts,PhoneLink}.swift \
  Sources/MaxPlus/Voice/{LiveWire,SpeechPCM,TurnDetector,VoicePlacement,VoiceLevel,VoicePresence}.swift \
  Sources/MaxPlus/Components/{MatrixPattern,ThinkingMatrix,BloomPlate}.swift -o .build/continuity/recovery-sim
swiftc -swift-version 6 -parse-as-library Benchmarks/Interface/PhoneRecovery.swift \
  Sources/MaxPlus/Continuity/{LocalRoute,PhoneLink}.swift Sources/MaxPlus/Voice/{LiveWire,SpeechPCM}.swift \
  -o .build/continuity/recovery-mac
xcrun simctl boot "$sim"
trap 'xcrun simctl shutdown "$sim"' EXIT
xcrun simctl bootstatus "$sim"
.build/continuity/recovery-mac "$sim" "$PWD/.build/continuity/recovery-sim" "${2:-}"
