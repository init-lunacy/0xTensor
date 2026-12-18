#!/bin/zsh
# Use a completed sweep with the same locked binary.
set -euo pipefail
cd "${0:A:h:h}"
d=${1:?Provide the directory produced by sweep.zsh}
exe=${2:-.build/OptimizerBench}
[[ -x "$exe" && -f "$d/Curve.json" && ! -e "$d/Pressure" ]] || exit 1
mkdir "$d/Pressure"
for n in 32 64 128; do
  for split in stress conflict; do
    python3 Benchmarks/run.py "$d/$split$n" --start 1000 --split "$split" --blocks 64 --pilots "$n" --methods 3.0,random,3.1 --workers 3 --bin "$exe"
  done
done
zsh Benchmarks/pressure.zsh
for i in Blind Stress Conflict Curve64 Curve128 stress64 conflict64; do
  .build/Pressure < "$d/$i/traces.jsonl" > "$d/Pressure/$i.jsonl"
done
python3 -B Benchmarks/continue.py "$d"
python3 -B Benchmarks/pressure_report.py "$d" > "$d/Pressure.json"
for s in stress128 conflict128 Curve128; do
  .build/Pressure --signals < "$d/$s/traces.jsonl" > "$d/Pressure/$s-signals.jsonl"
done
python3 -B Benchmarks/stop_report.py "$d" > "$d/Continuation.json"
for part in stress conflict blind; do
  python3 Benchmarks/run.py "$d/Guard/$part" --bin "$exe" --split "$part" --start 2000 --blocks 32 --pilots 128 --methods 3.1,3.0,3.1-guarded --workers 5
done
