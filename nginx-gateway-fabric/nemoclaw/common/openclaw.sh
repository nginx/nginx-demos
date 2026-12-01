#!/usr/bin/env bash
# Run the OpenClaw CLI inside the recap sandbox, e.g. common/openclaw.sh cron list
set -euo pipefail
source "$(dirname "$0")/env.sh"
pod="$(sandbox_pod)"; [ -n "$pod" ] || { echo "no recap sandbox pod" >&2; exit 1; }
# The arguments reach the remote shell as its positional parameters, so node gets each one
# as it was given: nothing in them is expanded or re-parsed.
# shellcheck disable=SC2016  # the script runs, and expands, inside the sandbox
exec $K -n nemoclaw exec "$pod" -c agent -- sh -c '
  rt=$(ls /sandbox/artifacts/.fabric/openclaw/runtimes/ | tail -1)
  gw=/sandbox/artifacts/.fabric/openclaw/runtimes/$rt/interfaces/gateway.json
  url=$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))[\"ws_url\"])" "$gw")
  tokfile=$(dirname "$gw")/$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))[\"token_file\"])" "$gw")
  export OPENCLAW_CONFIG_PATH=$(ls -d /sandbox/tmp/nemo-fabric-openclaw-*/openclaw.json | head -1)
  export OPENCLAW_STATE_DIR=$(ls -d /sandbox/tmp/nemo-fabric-openclaw-*/state | head -1)
  cd /sandbox && exec node /app/openclaw.mjs "$@" --url "$url" --token "$(cat "$tokfile")"
' sh "$@" 2> >(grep -v '^Defaulted container' >&2)
