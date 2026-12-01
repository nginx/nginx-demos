#!/usr/bin/env bash
# Delete the demo's cluster and its registry, and forget the NemoClaw state that went with
# them. Keys in secrets/ and the image metadata in images/ stay.
set -euo pipefail
source "$(dirname "$0")/common/env.sh"
cd "$DEMO"
kind delete cluster --name "$CLUSTER"
docker rm -f "$REG_NAME" >/dev/null 2>&1 || true
rm -rf .nemoclaw .nemoclaw-uid build images/openclaw.ref
echo "deleted. The registry's volume ($REG_NAME) is kept; 'docker volume rm $REG_NAME' frees it."
