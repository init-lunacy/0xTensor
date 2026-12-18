#!/bin/zsh
# Run with the default local Max Plus service online and idle.
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p .build
source Build/optimizer-sources.zsh
swiftc -O -parse-as-library Benchmarks/Compare.swift "${optimizer_sources[@]}" Sources/MaxPlus/{Conversations/Vault,Engine/Listener,Engine/Transport,Engine/PrivateHTTP}.swift -o .build/compare
case "${1:-regression}" in
  regression) .build/compare 2 > .build/comparison.jsonl && python3 Benchmarks/report.py .build/comparison.jsonl ;;
  sustained) .build/compare 2 --sustained > .build/sustained.jsonl && python3 Benchmarks/sustained.py ;;
  *) exit 2 ;;
esac
