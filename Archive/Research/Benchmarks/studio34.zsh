#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
out=${1:?Use a fresh directory}
helper=${2:-.build/OptimizerBench}
[[ -x "$helper" && ! -e "$out" ]] || exit 1
mkdir -p "$out"
"$helper" calibration > "$out/Calibration.json"
"$helper" bounds 3.4 > "$out/Bounds.json"
python3 -B Benchmarks/verify_questions.py "$helper" --extended
compare() {
    local label=$1 family=$2 blocks=$3 pilots=$4 slots=$5
    shift 5
    echo "$label"
    python3 -B Benchmarks/run.py "$out/$label" --bin "$helper" --split "$family" \
        --start 9300 --blocks "$blocks" --pilots "$pilots" --finalists "$slots" \
        --workers 4 --methods 3.3,3.4 "$@"
}
export STUDIO_AUDIT_ALL=1
for split in blind recipes stress conflict transfer; do
    compare "$split" "$split" 64 16 2
done
compare warm blind 16 16 2 --warm
compare timed blind 16 32 2 --minutes 8
unset STUDIO_AUDIT_ALL
compare expanded expanded 8 16 2
for split in blind recipes stress conflict transfer; do
    compare "$split-64" "$split" 16 64 3
done
