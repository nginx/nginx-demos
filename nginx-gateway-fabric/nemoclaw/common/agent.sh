#!/usr/bin/env bash
# Send one message to the agent and print its reply: common/agent.sh "Reply with one word: pong"
# The agent runs it as an ordinary turn, inside the sandbox and its network policy.
set -euo pipefail
source "$(dirname "$0")/env.sh"
pod="$(sandbox_pod)"; [ -n "$pod" ] || { echo "no recap sandbox pod" >&2; exit 1; }
rt="$($K -n nemoclaw exec "$pod" -c agent -- ls /sandbox/artifacts/.fabric/openclaw/runtimes/ 2>/dev/null | tail -1)"
python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$1" \
  | $K -n nemoclaw exec -i "$pod" -c agent -- timeout 600 fabric-agent-ctl invoke --agent recap --runtime-id "$rt" --input - 2>/dev/null \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); print(((d.get("result") or {}).get("output") or {}).get("response",""))'
