#!/bin/zsh
# Read-only checks on existing versions and recorded evidence.
set -euo pipefail
cd "${0:A:h:h}"
app=${1:-"$HOME/Applications/Max Plus Studio 3.5.app"}
base=${2:-"$HOME/Applications/Max Plus Studio 3.4.app"}
evidence="$PWD/Docs/Auto/Studio35"
tools="$app/Contents/Helpers"
codesign --verify --strict --deep "$app"
codesign --verify --strict --deep "$base"
(cd "../Max Plus Studio 3.4" && shasum --quiet -a 256 -c "$evidence/Source34.sha")
(cd "$base" && shasum --quiet -a 256 -c "$evidence/Bundle34.sha")
"$tools/MaxPlusLab" studio-rank < Docs/Auto/Studio34/Controller.json |cmp - Docs/Auto/Studio34/Decision.json
"$tools/OptimizerBench" blind 9300 64 16 0 3.4 cold |cmp - <("$base/Contents/Helpers/OptimizerBench" blind 9300 64 16 0 3.4 cold)
"$tools/OptimizerBench" research check < "$evidence/Proposal.json" |python3 -B -c 'import sys,json;assert json.load(sys.stdin)==json.load(open(sys.argv[1]))' "$evidence/Check.json"
python3 -B Benchmarks/verify35.py "$evidence" |cmp - "$evidence/Analysis.json"
echo "Verified baseline files, signed helpers, 512 frozen cases, protected replay, proposal and replication."
