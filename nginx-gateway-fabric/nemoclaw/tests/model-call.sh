#!/usr/bin/env bash
# One model call through agent-egress: the agent answers, and NGINX logged the call.
set -euo pipefail
source "$(dirname "$0")/../common/env.sh"
echo "== The agent's reply"
"$DEMO/common/agent.sh" "Reply with exactly one word: pong"
echo "== The same call in the agent-egress NGINX log"
$K -n gateways logs deploy/agent-egress-nginx -c nginx --since=10m | grep 'chat/completions' | tail -3
