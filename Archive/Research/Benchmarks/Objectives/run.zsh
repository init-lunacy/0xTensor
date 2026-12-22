#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h:h}"
out=${1:?Supply fresh output directory}
source_root=${2:-$PWD}
mode=${4:-v1}
[[ "$mode" == v1 || "$mode" == holdout || "$mode" == holdout-explore ]] || exit 2
count=${3:-$([[ "$mode" == v1 ]] && print 160 || print 512)}
[[ "$mode" == v1 || "$count" == 512 ]] || { print -u2 "Holdout requires 512 worlds per stratum"; exit 2; }
[[ "$count" == <-> && $count -ge 1 && $count -le 512 ]] || exit 2
[[ ! -e "$out/Outcomes.jsonl" ]] || { print -u2 'Refusing to overwrite evidence'; exit 1; }
mkdir -p "$out"
out=${out:A}
scratch=$(mktemp -d /private/tmp/studio-objectives.XXXXXX)
cp -R "$source_root/Sources" "$source_root/Build" "$scratch/"
cp Benchmarks/Objectives/main.swift "$scratch/"
python3 Benchmarks/Objectives/report.py protocol "$out" "$count" "$source_root" "$scratch" "$mode"
(
 cd "$scratch"
 source Build/optimizer-sources.zsh
 swiftc -module-cache-path "$scratch/module-cache" -swift-version 6 -parse-as-library -O -whole-module-optimization -num-threads 2 main.swift "${optimizer_sources[@]}" -o panel
) > "$out/Compile.log" 2>&1
"$scratch/panel" "$count" "$mode" > "$out/Outcomes.jsonl"
python3 Benchmarks/Objectives/report.py report "$out"
print "Objectives panel: $out"
rm -rf "$scratch"
