#!/bin/zsh
# Matched reference space plus a separate enlarged domain and question calibration study.
set -euo pipefail
cd "${0:A:h:h}"
root=${1:?Use a new output directory}
helper=${2:-.build/OptimizerBench}
[[ -x "$helper" && ! -e "$root" ]] || exit 1
mkdir -p "$root"
compare() {
    local label=$1 partition=$2 blocks=$3 pilots=$4 slots=$5 methods=$6
    shift 6
    echo "$label"
    python3 Benchmarks/run.py "$root/$label" --bin "$helper" --split "$partition" --start 8000 --workers 5 --blocks "$blocks" --pilots "$pilots" --finalists "$slots" --methods "$methods" "$@"
}
"$helper" information > "$root/Information.json"
"$helper" bounds 3.3 > "$root/Bounds.json"
export STUDIO_AUDIT_ALL=1
compare Standard blind 64 16 2 3.2,3.3
for s in recipes transfer conflict stress; do
    compare "$s" "$s" 64 16 2 3.2,3.3
done
unset STUDIO_AUDIT_ALL
compare Warm blind 24 16 2 3.2,3.3 --warm
compare Timed blind 32 32 2 3.2,3.3 --minutes 8
compare Large expanse 8 16 2 3.2,3.3
compare Expanded expanded 8 16 2 3.3,3.3-guarded
for n in 64 128; do
    compare "Cap$n" blind 24 "$n" 3 3.2,3.3
    for s in transfer stress conflict recipes; do
        compare "$s-$n" "$s" 16 "$n" 3 3.2,3.3,3.3-guarded
    done
done
for n in 16 64 128; do
    slots=3
    if [[ "$n" == 16 ]]; then slots=2; fi
    python3 Benchmarks/run.py "$root/timing-$n" --bin "$helper" --split transfer --start 8200 \
        --workers 4 --blocks 96 --pilots "$n" --finalists "$slots" --methods 3.2,3.3
done
