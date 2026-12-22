#!/bin/zsh
# Only invoked by the signed guardian. Working directory is always the verified Max Plus root.
set -eu
unsetopt BG_NICE
umask 077
# Validate the adapter's complete argument shape before touching ports or files.
case "${2:-}:$#" in
  tuned:6|stock:6|tuned:9|stock:9|tuned:15|stock:15|mlx:12|mlx:14|llama:15|llama:16) ;;
  *) exit 2 ;;
esac
model=$1
variant=$2
prefill=256
if [[ "$variant" == mlx && $# == 14 ]]; then
  [[ "${13}" == prefill-v1 && ( "${14}" == 128 || "${14}" == 256 || "${14}" == 512 ) ]]
  prefill=${14}
fi
format=$3
adapter=$4
key=$5
route=$6
selector=${7:-0}
verification=${8:-auto}
gpu=${9:-100}
[[ "$selector" =~ '^(0|-?([1-9][0-9]?|100))$' ]]
[[ "$verification" == all || "$verification" == auto ]]
[[ "$gpu" == 90 || "$gpu" == 100 ]]
draft="${PWD:h}/Swift Local/models/Qwen4-35B-A3B-DFlash2"
if [[ "${10:--}" != "-" ]]; then draft="${10}"; fi
state=${11:-bf16}
cached=${12:-exact}
[[ "$state" == none || "$state" == fp32 || "$state" == bf16 ]]
[[ "$cached" == int8 || "$cached" == exact ]]
states=()
if [[ "$state" != none ]]; then states=(--state-format "$state" --cached-states "$cached"); fi
if [[ "$selector" != 0 ]]; then
  draft="$HOME/Library/Application Support/Heretic Max Plus/Models/Selector-v1-$selector"
fi
[[ "$route" == standard || "$route" == apex || "$route" == greedy || "$route" == finite || "$route" == repair ]]
[[ "$key" =~ '^[a-zA-Z0-9-]+$' && ( -f "$model/config.json" || ( "$model" == *.gguf && -f "$model" ) ) ]]
[[ "$format" == int8 || "$format" == nvfp4 || "$format" == bf16 ]]
case "$variant" in
  llama|mlx) runtime="$PWD/runtime" ;;
  tuned) runtime="$PWD/runtime" ;;
  stock) runtime="${PWD:h}/Swift Local/runtime" ;;
  *) exit 2 ;;
esac
launcher=("$runtime/install/launcher.py")
if [[ "$adapter" == yes ]]; then launcher=("${0:A:h}/Adapter.py" "$variant"); fi
for port in 8863 8864; do
  if nc -z 127.0.0.1 $port 2>/dev/null; then exit 1; fi
done
for port in 8824 8834 8844 8854; do
  if nc -z 127.0.0.1 $port 2>/dev/null; then
    curl --noproxy '*' -fsS --max-time 3 http://127.0.0.1:$port/status |
      ./runtime/python/bin/python3 -I -B -c 'import sys,json; sys.exit(not json.load(sys.stdin)["weights"]["released"])' || exit 1
  fi
done
engine_pid=''
chat_pid=''
cleanup() {
  trap - EXIT INT TERM HUP
  for p in "$chat_pid" "$engine_pid"; do
    if [[ -n "$p" ]]; then kill -TERM "$p" 2>/dev/null || true; fi
  done
  wait || true
}
trap cleanup EXIT
trap 'exit 0' INT TERM HUP
export SPLASH_DATA_DIR="$PWD/.state/studio35/$key"
export PYTHONDONTWRITEBYTECODE=1 HF_HUB_OFFLINE=1
mkdir -p "$SPLASH_DATA_DIR"
if [[ "$variant" == mlx ]]; then
  [[ "$route" != standard && "$adapter" == no && -f "$model/config.json" ]]
  export STUDIO_TEXT_ONLY=1
  "$runtime/python/bin/python3" -I -B "${0:A:h}/MLXHost.py" --model "$model" \
    --home "$HOME/Library/Application Support/0xTensor/Providers" --port 8864 --context 8192 --prefill-step-size "$prefill" &
elif [[ "$variant" == llama ]]; then
  export STUDIO_CONTEXT=8192
  [[ "$route" != standard && "$adapter" == no && "$model" == *.gguf ]]
  "$runtime/python/bin/python3" -I -B "${0:A:h}/LlamaHost.py" "$model" "${13}" "${14}" "${15}" "${16:-${14}}" &
else
cacheOptions=(--persistent-cache --cache-dir "$SPLASH_DATA_DIR/prefix")
if [[ "${TENSOR_PROOF_COLD_PREFIX:-0}" == 1 ]]; then cacheOptions=(); fi
"$runtime/python/bin/python3" -I -B "${launcher[@]}" serve \
  --model imprintlabs/Swift-Qwen4-35B-A3B-MLX-Imprint --model-dir "$model" \
  --draft-model "$draft" \
  --offline --host 127.0.0.1 --port 8864 --served-model-name swift-heretic-max --announce-served-name \
  --max-context 64K --max-concurrent-requests 1 --gpu-share "$gpu" --verify-rows "$verification" \
  --weights original --max-memory 22G --kv-format "$format" "${states[@]}" \
  --max-cache-disk 1G --cache-history-spacing 4K "${cacheOptions[@]}" \
  --default-reasoning-effort high --strict-thinking auto --idle-release 10m &
fi
engine_pid=$!
unset TENSOR_MLX_PREFIX_KEY
until curl --noproxy '*' --max-time 2 -fsS http://127.0.0.1:8864/ready >/dev/null 2>&1; do
  kill -0 "$engine_pid" 2>/dev/null || exit 1
  sleep 1
done
if [[ "$route" == standard ]]; then
  ./runtime/python/bin/python3 -I -B "${0:A:h}/Routing/server.py" &
else
  ./runtime/python/bin/python3 -I -B "${0:A:h}/Routing/apex.py" "$route" &
fi
chat_pid=$!
while kill -0 "$chat_pid" 2>/dev/null && kill -0 "$engine_pid" 2>/dev/null; do sleep 1; done
