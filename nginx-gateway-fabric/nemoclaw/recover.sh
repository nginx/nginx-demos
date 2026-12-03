#!/usr/bin/env bash
# Bring the recap agent back after its sandbox died, and catch up on a missed recap.
#
# OpenShell suspends a sandbox whose pod disappears and doesn't restart it. The pod goes
# away when its supervisor exits, for example after the host sleeps or the kind node is
# paused long enough for the supervisor's one-hour token to expire.
# `nemoclaw apply` replaces the sandbox, which starts from the image, so the recap
# toolkit and cron jobs are installed again afterwards. Then, if it's past the 07:30
# slot and no recap was uploaded today, both jobs run now.
#
# Does nothing when the sandbox is healthy and today's recap is out, so it's safe to run
# from cron each morning (see README.md, Keeping it running).
set -euo pipefail
source "$(dirname "$0")/common/env.sh"
cd "$DEMO"
NK="$K -n nemoclaw"

# Can't check is not broken: never replace the sandbox when the cluster itself is
# unreachable (Docker down, kind node stopped).
if ! $NK get pods >/dev/null 2>&1; then
  echo "cluster unreachable; not touching the sandbox" >&2
  exit 1
fi

sandbox_running() { $NK get pods --no-headers 2>/dev/null | grep -- '--recap ' | awk '{print $2}' | grep -qx 1/1; }
job_id() {
  common/openclaw.sh cron list --json 2>/dev/null | python3 -c '
import json,sys
print(next((j["id"] for j in json.load(sys.stdin)["jobs"] if j.get("declarationKey")==sys.argv[1]), ""))' "$1"
}
# recap-site's build.txt names the last accepted upload, recap-<UTC time>.tar.gz. The
# deployer updates it even when an upload matches the live release, so it says whether
# the agent ran today.
recap_published_today() {
  local up
  up="$(curl -sf -m 5 "http://127.0.0.1:${SITE_PORT}/build.txt" | sed -n 's/^upload: recap-\([0-9]\{8\}T[0-9]\{6\}Z\).*/\1/p')"
  [ -n "$up" ] || return 1
  # The upload's UTC time as a date in Madrid, the jobs' time zone. python3 rather than
  # date(1), whose options for parsing a time differ between GNU, BSD, and busybox.
  [ "$(python3 -c '
import sys, datetime, zoneinfo
t = datetime.datetime.strptime(sys.argv[1], "%Y%m%dT%H%M%SZ").replace(tzinfo=datetime.timezone.utc)
print(t.astimezone(zoneinfo.ZoneInfo("Europe/Madrid")).strftime("%Y%m%d"))' "$up")" = "$(TZ=Europe/Madrid date +%Y%m%d)" ]
}

if ! sandbox_running; then
  echo "recap sandbox is not running; replacing it with nemoclaw apply"
  common/nemoclaw.sh apply --progress plain | { grep -E 'complete|Apply|rror' || true; }
  for _ in $(seq 1 60); do sandbox_running && break; sleep 5; done
  sandbox_running || { echo "sandbox did not start" >&2; exit 1; }
fi
# The OpenClaw gateway inside the sandbox takes a few seconds after the pod.
for _ in $(seq 1 30); do common/openclaw.sh cron status >/dev/null 2>&1 && break; sleep 5; done
common/recap-install.sh >/dev/null

# recap-prepare reports "Command cleanup could not confirm that owned work stopped" after
# every run, even when it worked, and OpenClaw disables a job after 10 errors in a row.
# Re-create it once it has 5, or if it was disabled.
common/openclaw.sh cron list --json 2>/dev/null | python3 -c '
import json,sys
for j in json.load(sys.stdin)["jobs"]:
    if j.get("declarationKey")=="recap:prepare" and (j["state"].get("consecutiveErrors",0)>=5 or not j.get("enabled",True)):
        print(j["id"])' | while read -r id; do
  common/openclaw.sh cron rm "$id" >/dev/null && echo "re-creating recap-prepare to reset its error count"
done
./recap-schedule.sh >/dev/null
echo "recap sandbox and cron jobs are healthy"

if [ "${RECAP_CATCH_UP:-1}" = 1 ] && [ $((10#$(TZ=Europe/Madrid date +%H%M))) -ge 730 ] && ! recap_published_today; then
  echo "=== catch-up $(date '+%Y-%m-%d %H:%M:%S'): no recap uploaded today; running both jobs now"
  prepare="$(job_id recap:prepare)"; publish="$(job_id recap:publish)"
  # Check prepare's output, digest.json, rather than its status (see above).
  common/openclaw.sh cron run "$prepare" --wait --wait-timeout 40m --timeout 60000 >/dev/null 2>&1 || true
  if $NK exec "$(sandbox_pod)" -c agent -- find /sandbox/recap/digest.json -mmin -60 2>/dev/null | grep -q digest; then
    common/openclaw.sh cron run "$publish" --wait --wait-timeout 30m --timeout 60000 >/dev/null 2>&1 || true
    sleep 15   # the deployer polls its inbox
    if recap_published_today; then echo "catch-up: recap published"
    else echo "catch-up: recap-publish ran but no upload arrived; see common/openclaw.sh cron runs $publish" >&2; fi
  else
    echo "catch-up: recap-prepare didn't write digest.json; see common/openclaw.sh cron runs $prepare" >&2
  fi
fi
