#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
app=${1:?Provide the signed application}
d=Docs/Auto/Studio34
helper="$app/Contents/Helpers/OptimizerBench"
lab="$app/Contents/Helpers/MaxPlusLab"
codesign --verify --deep --strict "$app"
python3 -B Benchmarks/verify_questions.py "$helper" --extended
"$lab" studio-rank < "$d/Controller.json" |cmp - "$d/Decision.json"
"$helper" calibration |cmp - "$d/Sweep/Calibration.json"
"$helper" bounds 3.4 |cmp - "$d/Sweep/Bounds.json"
"$helper" blind 9300 64 16 0 3.3,3.4 cold 2 |cmp - "$d/Sweep/blind/traces.jsonl"
python3 -B Benchmarks/verify34.py "$d" |cmp - "$d/Analysis.json"
echo "Signed replay, calibration, generated answers and paired comparisons verified."
