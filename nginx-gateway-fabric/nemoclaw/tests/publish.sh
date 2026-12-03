#!/usr/bin/env bash
# The agent's daily job, by hand: fetch the feeds, write the overview, render, and upload
# through agent-gateway. Then the site on the site-gateway shows it.
set -euo pipefail
source "$(dirname "$0")/../common/env.sh"
echo "== Fetch the feeds (through OpenShell's feed grants) and summarize each item on the pool"
$K -n nemoclaw exec "$(sandbox_pod)" -c agent -- sh -c 'cd /sandbox/recap && node run.mjs prepare'
echo; echo "== The agent writes the overview and publishes"
"$DEMO/common/agent.sh" "Read /sandbox/recap/INSTRUCTIONS.md and follow it exactly."
sleep 5
echo; echo "== Live on the site-gateway"
curl -s -m 5 "http://127.0.0.1:${SITE_PORT}/build.txt"
echo "Open http://127.0.0.1:${SITE_PORT}/"
