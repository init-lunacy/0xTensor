#!/bin/zsh
# Build, replay, or measure. Only "contention" sends prompts to the local engine.
set -euo pipefail
umask 077
cd "${0:A:h:h:h}"
lab=Benchmarks/Voice
work=.build/voice2
py="$work/env/bin/python"
export PYTHONDONTWRITEBYTECODE=1 OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 TOKENIZERS_PARALLELISM=false
case "${1:-verify}" in
  prepare)
    mkdir -p "$work"
    if [[ ! -x "$py" ]]; then "${PYTHON:-python3.13}" -m venv "$work/env"; fi
    "$py" -m pip install -r "$lab/requirements.txt"
    "$py" "$lab/fetch.py"
    "$py" -m pip install --no-deps --no-index "$work"/assets/turn-1-mini/*.whl
    tar -xzf "$work/assets/ptts.tar.gz" -C "$work" --strip-components 1 ptts-0.10.0-aarch64-apple-darwin/ptts
    zsh "$lab/prepare.zsh"
    exit 0 ;;
  collect|verify|contention) ;;
  *) echo "Choose prepare, collect, contention or verify"; exit 2 ;;
esac
export HF_HUB_OFFLINE=1
if [[ "${1:-verify}" == collect ]]; then
    echo '{"status":"Not measured","samples":[],"workload":"Pipecat + MiniLM + Phonon CPU"}' > "$work/contention.json"
    "$py" "$lab/synthesis.py"
    "$py" "$lab/interruption.py"
    "$py" "$lab/routing.py"
    "$py" "$lab/replay.py" --collect
elif [[ "${1:-verify}" == contention ]]; then
    "$py" "$lab/contention.py"
    "$py" "$lab/replay.py"
fi
swiftc -swift-version 6 -O -parse-as-library Archive/Research/Sources/MaxPlus/Optimizer/PairedStatistics.swift \
   "$lab"/{AutoTune,Replay,Calibration,Verify}.swift -o "$work/verify"
"$work/verify" | tee "$work/results.txt"
