#!/bin/zsh
# Compare the shipped program to the archived benchmark and live audit.
set -euo pipefail
cd "${0:A:h:h}"
bundle=${1:?Provide the signed application}
root=Docs/Auto/Studio33
bench="$bundle/Contents/Helpers/OptimizerBench"
lab="$bundle/Contents/Helpers/MaxPlusLab"
codesign --verify --deep --strict "$bundle"
python3 -B Benchmarks/verify_questions.py "$bench"
python3 -B Benchmarks/observations.py "$root" |cmp - "$root/Live.json"
python3 -B Benchmarks/verify33.py "$root" |cmp - "$root/Analysis.json"
"$bench" bounds 3.3 |cmp - "$root/Matched/Bounds.json"
"$bench" information |cmp - "$root/Matched/Information.json"
"$bench" blind 8000 24 16 0 3.2,3.3 warm 2 |cmp - "$root/Matched/Warm/traces.jsonl"
"$bench" blind 8000 64 16 0 3.2,3.3 cold 2 |cmp - "$root/Matched/Standard/traces.jsonl"
for pair in First Second; do
  "$lab" studio-rank < "$root/Controller$pair.json" |cmp - "$root/Decision$pair.json"
done
echo 'Verified signed helper, live audit, matched benchmarks and protected separation.'
