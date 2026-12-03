#!/usr/bin/env bash
# The daily recap as two OpenClaw cron jobs in the sandbox (Europe/Madrid time).
#   06:45  recap-prepare  command job: fetch the feeds, summarize each item on the pool
#   07:30  recap-publish  agent job: write the overview, render, and upload through agent-gateway
# Idempotent: jobs are keyed by --declaration-key.
set -euo pipefail
source "$(dirname "$0")/common/env.sh"
O="$DEMO/common/openclaw.sh"
existing="$($O cron list --json 2>/dev/null | python3 -c '
import json,sys; print(" ".join(j.get("declarationKey","") for j in json.load(sys.stdin)["jobs"]))')"
if [[ " $existing " != *" recap:prepare "* ]]; then
  $O cron add --name recap-prepare --display-name "Recap: fetch and summarize feeds" \
    --cron "45 6 * * *" --tz Europe/Madrid --exact \
    --command "node run.mjs prepare" --command-cwd /sandbox/recap \
    --timeout-seconds 2400 --no-deliver --declaration-key recap:prepare >/dev/null
fi
if [[ " $existing " != *" recap:publish "* ]]; then
  $O cron add --name recap-publish --display-name "Recap: write overview and publish" \
    --cron "30 7 * * *" --tz Europe/Madrid --exact \
    --message "Read /sandbox/recap/INSTRUCTIONS.md and follow it exactly." \
    --session isolated --timeout-seconds 1800 --no-deliver --declaration-key recap:publish >/dev/null
fi
$O cron list
