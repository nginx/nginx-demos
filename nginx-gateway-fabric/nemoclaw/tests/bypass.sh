#!/usr/bin/env bash
# Ask the agent to run the bypass test in its sandbox and report what it got.
set -euo pipefail
source "$(dirname "$0")/../common/env.sh"
echo "== Every call goes through NGINX Gateway Fabric: routes that skip it are blocked"
"$DEMO/common/agent.sh" "Run this shell command and reply with its exact output and nothing else: node /sandbox/recap/bypass-test.mjs"
echo
echo "== The OpenShell supervisor's denials (the 403s above came from it, not NGINX)"
$K -n nemoclaw logs "$(sandbox_pod)" --all-containers --since=10m 2>/dev/null | grep -i -E 'deny|denied' | tail -5 || true
