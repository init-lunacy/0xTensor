#!/bin/zsh
# Reproduce the published paired comparison in a fresh directory.
set -euo pipefail
cd "${0:A:h:h}"
d=${1:?Provide a new output directory}
exe=${2:-.build/OptimizerBench}
[[ -x "$exe" && ! -e "$d" ]] || { echo 'Build the helper and select a new output directory.'; exit 1; }
mkdir -p "$d"
run_suite() {
  local name=$1
  shift
  python3 Benchmarks/run.py "$d/$name" --bin "$exe" --start 1000 "$@"
}
"$exe" archive <Docs/Auto/Adaptive/RoundTwoCheckpoint.json > "$d/Archive.json"
run_suite Blind --split blind --blocks 96
STUDIO_AUDIT_ALL=1 run_suite Conflict --split conflict --blocks 64 --methods 3.0,coordinate,random,3.1
run_suite Stress --split stress --blocks 64 --methods 3.0,coordinate,random,3.1
run_suite Timed --split blind --blocks 48 --pilots 32 --minutes 8 --methods 3.0,coordinate,3.1
run_suite Warm --split blind --blocks 32 --warm --methods 3.0,coordinate,3.1
run_suite FullSpace --split expanse --blocks 4 --methods 3.0,coordinate,3.1
for n in 4 8 32 64 128; do
  run_suite Curve$n --split blind --blocks 96 --pilots "$n" --methods 3.0,coordinate,3.1
done
python3 Benchmarks/verify_curve.py "$d" > "$d/Curve.json"
