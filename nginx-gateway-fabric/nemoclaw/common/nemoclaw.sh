#!/usr/bin/env bash
# Run the source-built nemoclaw CLI against deployment.yaml. Usage: common/nemoclaw.sh plan|apply|destroy [args]
set -euo pipefail
source "$(dirname "$0")/env.sh"
: "${NEMOCLAW_BIN:?set NEMOCLAW_BIN to the dist/darwin_arm64/bin folder of a NemoClaw build, see common/build-nemoclaw.md}"
: "${NEMOCLAW_AGENT_IMAGE_METADATA:=$DEMO/images/openclaw.metadata.json}"
export PATH="$NEMOCLAW_BIN:$PATH" NEMOCLAW_DISABLE_TELEMETRY=1
export NEMOCLAW_CLUSTER_KUBECONFIG="$HOME/.kube/config" NEMOCLAW_AGENT_IMAGE_METADATA
NGF_MODEL_KEY="$(cat "$DEMO/secrets/model-key")"; export NGF_MODEL_KEY
config="$DEMO/build/deployment.yaml"
mkdir -p "$DEMO/build"
# The image is pinned by digest, which differs per build: fill it in from the metadata.
ref="$(cat "$DEMO/images/openclaw.ref")"
# NemoClaw keeps one deployment UID for life: up.sh makes it once, in .nemoclaw-uid.
sed -e "s|@OPENCLAW_IMAGE@|$ref|" -e "s|@NEMOCLAW_UID@|$(cat "$DEMO/.nemoclaw-uid")|" \
  "$DEMO/deployment.yaml" > "$config"
cmd="$1"; shift
exec nemoclaw --state-dir "$DEMO/.nemoclaw" "$cmd" "$@" "$config"
