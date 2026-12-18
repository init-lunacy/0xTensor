#!/bin/zsh
# Same model domains, devices and objectives at each budget.
set -euo pipefail
cd "${0:A:h:h}"
root=${1:?Select a new output directory}
helper=${2:-.build/OptimizerBench}
[[ -x "$helper" && ! -e "$root" ]] || exit 1
mkdir -p "$root"
for cap in 16 32 64 128; do
    python3 -B Benchmarks/run.py "$root/$cap" --bin "$helper" --split expanded --start 8700 \
        --workers 3 --blocks 12 --pilots "$cap" --finalists 3 --methods 3.3,3.3-guarded
done
