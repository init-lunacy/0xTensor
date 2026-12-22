#!/bin/zsh
unsetopt BG_NICE
set -eu
# The signed app runs this launcher from its resources with a verified runtime as cwd.
router=app/server.py
if [[ "$#" == 2 && "$1" == --headless && "$2" == --installed ]]; then
    router="${0:A:h}/server.py"
else
    cd "${0:A:h}"
fi
umask 077
url=http://127.0.0.1:8863
if curl --noproxy '*' -fsS --max-time 2 "$url/" 2>/dev/null | grep -F '<title>0xTensor</title>' >/dev/null; then
    if [[ "${1:-}" != "--headless" ]]; then open "$url/"; fi
    exit
fi
for port in 8863 8864; do
    if nc -z 127.0.0.1 $port >/dev/null 2>&1; then
        echo "Port $port is busy. Stop the other Max server with Control-C before switching builds."
        exit 1
    fi
done
if [[ ! -r "../Swift Local/models/Qwen4-35B-A3B-DFlash2/model.safetensors" || ! -r "../Heretic Focus/models/Heretic-Focus/heretic.safetensors" ]]; then
    echo "Missing model files. Keep 0xTensor beside Swift Local and Heretic Focus."
    exit 1
fi
for port in 8824 8834 8844 8854; do
    if nc -z 127.0.0.1 "$port" >/dev/null 2>&1; then
        if ! curl --noproxy '*' -fsS --max-time 3 http://127.0.0.1:$port/status | ./runtime/python/bin/python3 -I -B -c 'import sys,json; sys.exit(not json.load(sys.stdin)["weights"]["released"])'; then
            echo "Another local Swift model is loaded or starting. Stop it with Control-C in its Terminal or wait for idle release."
            exit 1
        fi
    fi
done
echo "Keep other Swift chats idle while 0xTensor is running."
unset SWIFT_TRIAL_CONTROL SWIFT_CHAT_PORT
engine_pid=''
ui_pid=''
cleanup() {
    trap - EXIT INT TERM HUP
    if [[ -n "$ui_pid" ]]; then kill -TERM "$ui_pid" 2>/dev/null || true; fi
    if [[ -n "$engine_pid" ]]; then kill -TERM "$engine_pid" 2>/dev/null || true; fi
    wait || true
}
trap cleanup EXIT
trap 'exit 0' INT TERM HUP
echo 'Starting 0xTensor. Keep this window open. Press Control-C to stop.'
./app/engine &
engine_pid=$!
until curl --noproxy '*' --max-time 2 -fsS http://127.0.0.1:8864/ready >/dev/null 2>&1; do
    kill -0 "$engine_pid" 2>/dev/null || { echo 'Splash stopped during startup.'; exit 1; }
    sleep 1
done
./runtime/python/bin/python3 -I -B "$router" &
ui_pid=$!
until curl --noproxy '*' -fsS --max-time 2 "$url/v1/models" >/dev/null 2>&1; do
    kill -0 "$ui_pid" 2>/dev/null && kill -0 "$engine_pid" 2>/dev/null || exit 1
    sleep 0.3
done
echo "Chat is ready at $url/"
if [[ "${1:-}" != "--headless" ]]; then open "$url/" || true; fi
while kill -0 "$ui_pid" 2>/dev/null && kill -0 "$engine_pid" 2>/dev/null; do sleep 2; done
