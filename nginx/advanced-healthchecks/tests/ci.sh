#!/usr/bin/env bash
# Smoke test: the demo runs its two Python apps on the host (see their READMEs), so this installs
# each app's pinned requirements.txt with --require-hashes in the Python image its lockfile was
# compiled for, starts the app, and checks it answers. Run from the repo root with
# .github/scripts/smoke.sh nginx/advanced-healthchecks.
set -euo pipefail
# shellcheck source=../../../.github/scripts/smoke-lib.sh
source "$(git rev-parse --show-toplevel)/.github/scripts/smoke-lib.sh"

python=$(sed -n 's/^FROM \(python:[^ ]*\)$/\1/p' tests/Dockerfile)
test -n "$python" || { echo "tests/Dockerfile has no python FROM line" >&2; exit 1; }

run_app() { # <name> <dir> <script> <host-port>:<container-port>
  start "healthchecks-$1" "$4" -v "$PWD/$2:/app:ro" -w /app "$python" \
    sh -c "pip install -q --no-cache-dir --root-user-action=ignore --require-hashes -r requirements.txt && exec python $3"
}
run_app health-api health-api serverstats.py 15050:5000
run_app webserver webserver webserver.py 15081:8080

wait_http http://127.0.0.1:15050/stats
expect "health API: stats" 200 '"virtualMemory"' http://127.0.0.1:15050/stats
wait_http http://127.0.0.1:15081/
expect "webserver" 200 - http://127.0.0.1:15081/
