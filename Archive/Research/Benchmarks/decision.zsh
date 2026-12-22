#!/bin/zsh
# Explicit opt-in decision benchmark. Existing binaries are never overwritten.
set -euo pipefail
cd "${0:A:h:h}"
repo=$PWD
out=${1:?Supply a result directory outside the repository}
source_root=${2:-$repo}
[[ ! -e "$out/Rows.jsonl" ]] || { print -u2 "Refusing to replace existing decision evidence"; exit 1; }
mkdir -p "$out" .build
scratch=$(mktemp -d /private/tmp/decision-build.XXXXXX)
mkdir -p "$scratch/Benchmarks"
cp -R "$repo/Benchmarks/Optimizer" "$scratch/Benchmarks/"
cp -R "$source_root/Sources" "$source_root/Build" "$scratch/"
exe="$repo/.build/decision-${scratch:t}"
(
  cd "$scratch"
  source Build/optimizer-sources.zsh
  swiftc -module-cache-path "$scratch/module-cache" -swift-version 6 -parse-as-library -O \
    -whole-module-optimization -num-threads 5 Benchmarks/Optimizer/*.swift \
    "${optimizer_sources[@]}" -o "$exe"
)
"$exe" decision-test > "$out/Regression.json"
# This is a small descriptive smoke suite, not a calibrated acceptance study.
"$exe" decision develop 1 2 8 0 3.4,grid,random cold 2 > "$out/Rows.jsonl"
python3 -B Benchmarks/decision_report.py "$out/Rows.jsonl" > "$out/Summary.json"
python3 - "$exe" "$source_root" "$scratch" "$out" <<'PY'
import hashlib, json, pathlib, sys
exe, source, scratch, out = sys.argv[1:]
files = sorted(p for top in ('Sources', 'Build', 'Benchmarks/Optimizer')
               for p in (pathlib.Path(scratch) / top).rglob('*') if p.is_file())
manifest = {str(p.relative_to(scratch)): hashlib.sha256(p.read_bytes()).hexdigest() for p in files}
pathlib.Path(out, 'Provenance.json').write_text(json.dumps({
    'binary': exe, 'binarySHA256': hashlib.sha256(pathlib.Path(exe).read_bytes()).hexdigest(),
    'sourceRoot': source, 'snapshot': scratch, 'sourceSHA256': manifest,
    'command': [exe, 'decision', 'develop', '1', '2', '8', '0', '3.4,grid,random', 'cold', '2'],
    'scope': 'Frozen current optimizer; simulated measurements; no UI or model effects',
    'limitations': 'Pilot allowances match; total cost differs and is reported. Random uses historical unscheduled proposals and may fail production replay. Legacy abstain does not distinguish Keep/Inconclusive.'
}, indent=2, sort_keys=True))
PY
print "Decision results: $out"
