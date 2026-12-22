#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
out=${1:?Supply calibration evidence directory outside repository}
mode=${2:-128}
[[ "$mode" == 128 || "$mode" == panel2 ]] || { print -u2 "Choose 128 or panel2"; exit 1; }
[[ ! -e "$out/Calibration.jsonl" ]] || { print -u2 "Refusing to replace existing calibration evidence"; exit 1; }
source_root=${3:-$PWD}
mkdir -p "$out" .build
scratch=$(mktemp -d /private/tmp/decision-calibrate.XXXXXX)
repo=$PWD
cp -R "$source_root/Sources" "$source_root/Build" "$scratch/"
cp Benchmarks/decision-calibrate.swift "$scratch/"
exe="$repo/.build/decision-calibrate-${scratch:t}"
(
 cd "$scratch"
 source Build/optimizer-sources.zsh
 swiftc -module-cache-path "$scratch/module-cache" -swift-version 6 -parse-as-library -O \
   -whole-module-optimization -num-threads 5 decision-calibrate.swift "${optimizer_sources[@]}" -o "$exe"
)
cat > "$out/Protocol.json" <<'JSON'
{"schema":"decision-calibration-protocol-v1","countPerStratum":128,"families":["deterministic","task","launch"],"objectives":["completion","firstText"],"trueGains":[0,0.029,0.031,0.10],"policies":["v4","v5","keep"],"seeds":"79310771 + index * 2341","maximumSeconds":3600,"maximumReplies":660,"calibrationTarget":"Null upper <=5%; clear10% lower >=80%; zero deterministic guard violations","correction":"Bonferroni alpha=.05/24 for 3 families x 2 objectives x 2 versions x 2 targets","stability":"16 scenario seeds x 2 near-boundary effects x 2 objectives; paired draws 1000 vs 10000; production bootstrap seed fixed","scope":"Synthetic finite Studio106 workload, no device calibration or activation authority"}
JSON
if [[ "$mode" == panel2 ]]; then
 python3 - "$out/Protocol.json" <<'PY2'
import json, pathlib, sys
pathlib.Path(sys.argv[1]).write_text(json.dumps({
 'schema':'decision-calibration-panel2-protocol-v1', 'countPerCompletionStratum':512,
 'families':['deterministic','task','launch'], 'objectives':['completion'],
 'trueGains':[0,0.10], 'policies':['v4','v5','keep'],
 'seeds':'137310779 + index * 2341', 'maximumSeconds':3600, 'maximumReplies':660,
 'calibrationTarget':'Null upper <=5%; clear10% lower >=80%; zero deterministic guard violations',
 'correction':'Same conservative Bonferroni alpha=.05/24; no pooling with original panel',
 'firstTextDiagnostic':'Separate 64-case-per-family 10% panel; seeds 179317913 + index * 2341',
 'stability':'Independent stability2 seeds; 1000 vs 10000 draws; production bootstrap seed fixed',
 'scope':'Second untouched synthetic panel; no on-device calibration or activation authority'
}, indent=2, sort_keys=True))
PY2
fi
"$exe" "$mode" > "$out/Calibration.jsonl"
"$exe" $([[ "$mode" == panel2 ]] && print stability2 || print stability) > "$out/Stability.jsonl"
python3 -B Benchmarks/decision-calibrate-report.py "$out" "$exe" "$scratch" "$mode"
print "Calibration results: $out"
