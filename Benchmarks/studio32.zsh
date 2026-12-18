#!/bin/zsh
# Hold the two previous versions, validation rules and world seeds fixed.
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
    python3 Benchmarks/run.py "$root/$label" --bin "$helper" --split "$partition" --start 4000 --workers 5 --blocks "$blocks" --pilots "$pilots" --finalists "$slots" --methods "$methods" "$@"
}
"$helper" archive < Docs/Auto/Adaptive/RoundTwoCheckpoint.json > "$root/Archive.json"
python3 -B Benchmarks/archive_shift.py > "$root/Shift.json"
"$helper" bounds 3.2 > "$root/Bounds.json"
export STUDIO_AUDIT_ALL=1
compare Standard blind 96 16 2 3.1,3.0,3.2
for s in recipes transfer conflict stress; do
    compare "$s" "$s" 64 16 2 3.1,3.0,3.2
done
unset STUDIO_AUDIT_ALL
compare Warm blind 32 16 2 3.1,3.2 --warm
compare Timed blind 48 32 2 3.1,3.2 --minutes 8
compare Large expanse 8 16 2 3.1,3.2
for n in 4 8 32 64 128; do
    compare "Cap$n" blind 48 "$n" 2 3.1,3.2
done
compare Deep blind 48 64 3 3.1,3.2
compare Extended blind 48 128 3 3.1,3.2
for s in recipes transfer conflict stress; do
    compare "$s-64" "$s" 32 64 3 3.1,3.2,3.2-guarded
done
for s in stress transfer conflict recipes; do
    compare "$s-128" "$s" 32 128 3 3.1,3.2,3.2-guarded
done
for s in transfer conflict stress recipes; do
    python3 Benchmarks/run.py "$root/Repeat-$s" --bin "$helper" --split "$s" --start 5200 --workers 4 --blocks 384 --pilots 16 --finalists 2 --methods 3.1,3.2
done
for cap in 16 64 128; do
    slots=3
    if [[ "$cap" == 16 ]];then slots=2;fi
    python3 Benchmarks/run.py "$root/Full-$cap" --bin "$helper" --split expanse --start 6200 --workers 5 --blocks 48 --pilots "$cap" --finalists "$slots" --methods 3.1,3.2
done
python3 -B Benchmarks/verify32.py "$root" > "$root/Analysis.json"
