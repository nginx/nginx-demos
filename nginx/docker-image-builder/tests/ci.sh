#!/usr/bin/env bash
# Smoke test: builds the NGINX Open Source image with NGINX Agent v2 and v3 (the NGINX Plus images
# need a license, so they aren't built here), checks NGINX serves, checks each Agent version, and
# runs a yq edit on the Agent v2 config like container/start.sh does. Run from the repo root with
# .github/scripts/smoke.sh nginx/docker-image-builder.
set -euo pipefail
# shellcheck source=../../../.github/scripts/smoke-lib.sh
source "$(git rev-parse --show-toplevel)/.github/scripts/smoke-lib.sh"

build image-builder-oss . -f Dockerfile.oss --build-arg NGINX_AGENT=true
start image-builder-oss 15280:80 smoke-image-builder-oss

wait_http http://127.0.0.1:15280/
expect "NGINX serves (Agent v2)" 200 'Welcome to nginx' http://127.0.0.1:15280/

echo "==> Agent v2 version and yq edit, as start.sh does"
# `sh -ec`, so a failed version check fails the test, not just the last command.
docker exec -e NGINX_AGENT_LOG_LEVEL=debug smoke-image-builder-oss sh -ec '
  nginx-agent -v | grep -qE "v2\."
  yq --version
  yq -i ".log.level=strenv(NGINX_AGENT_LOG_LEVEL)" /etc/nginx-agent/nginx-agent.conf
  test "$(yq .log.level /etc/nginx-agent/nginx-agent.conf)" = debug'
echo "ok: Agent v2 and yq work in the image"

build image-builder-oss-agent3 . -f Dockerfile.oss --build-arg NGINX_AGENT=true --build-arg NGINX_AGENT_VERSION=3
start image-builder-oss-agent3 15281:80 smoke-image-builder-oss-agent3

wait_http http://127.0.0.1:15281/
expect "NGINX serves (Agent v3)" 200 'Welcome to nginx' http://127.0.0.1:15281/

echo "==> Agent v3 version"
docker exec smoke-image-builder-oss-agent3 sh -ec 'nginx-agent -v | grep -qE "v3\."'
echo "ok: Agent v3 works in the image"
