#!/bin/zsh
# Supervise the existing launcher. Exit on app death, including a crash.
set -eu
unsetopt BG_NICE
owner=$PPID
child=''
cleanup() {
  trap - EXIT INT TERM HUP
  if [[ -n "$child" ]]; then
    kill -TERM "$child" 2>/dev/null || true
    wait "$child" || true
  fi
}
trap cleanup EXIT
trap 'exit 0' INT TERM HUP
if [[ "$1" == "--profile" ]]; then
  shift
  /bin/zsh -f "${0:A:h}/Managed.zsh" "$@" &
else
  /bin/zsh -f "${0:A:h}/Routing/$1" --headless --installed &
fi
child=$!
unset TENSOR_MLX_PREFIX_KEY
while kill -0 "$owner" 2>/dev/null && kill -0 "$child" 2>/dev/null; do
  sleep 1
done
