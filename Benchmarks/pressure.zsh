#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p .build
source Build/optimizer-sources.zsh
swiftc -swift-version 6 -parse-as-library -O -whole-module-optimization -num-threads 5 Benchmarks/Optimizer/{Simulator,Landscape}.swift Benchmarks/{StopProbe,Pressure}.swift "${optimizer_sources[@]}" -o "${1:-.build/Pressure}"
