#!/usr/bin/env bash
# shellcheck disable=SC2016  # the in_alpine scripts expand inside the container
# Smoke test for CI: static checks and recap-site's deployer, with no cluster. The demo
# needs a GPU model and a NemoClaw build; its cluster test with simulated models,
# ./up.sh --mock and then tests/mock.sh, takes longer than a CI job allows and runs on a Mac.
# Run from the repo root with .github/scripts/smoke.sh nginx-gateway-fabric/nemoclaw.
set -euo pipefail
cd "$(dirname "$0")/.."

alpine="alpine:3.22"
# The scripts passed to in_alpine run, and expand, inside the container.
in_alpine() { docker run --rm -v "$PWD:/demo:ro" -w /demo "$alpine" sh -c "$1"; }

echo "==> YAML parses (manifests, Helm values, NemoClaw config, kind config)"
in_alpine '
  apk add -q --no-cache yq-go >/dev/null
  for f in k8s/*.yaml k8s/mock/*.yaml deployment.yaml common/cluster.yaml; do
    sed "s/@[A-Z_]*@/x/g" "$f" | yq -e "true" >/dev/null || { echo "FAIL: $f"; exit 1; }
    echo "ok: $f"
  done'

echo "==> recap-site's deployer on crafted uploads"
in_alpine '
  apk add -q --no-cache yq-go >/dev/null
  yq "select(.kind == \"ConfigMap\" and .metadata.name == \"recap-deployer\") | .data[\"deploy.sh\"]" \
    k8s/recap-site.yaml > /deploy.sh
  sh tests/deployer.sh'

echo "ok: nemoclaw static checks and deployer tests pass"
