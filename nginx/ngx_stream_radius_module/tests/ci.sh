#!/usr/bin/env bash
# Smoke test: runs the C unit tests and compiles ngx_stream_radius_module against the pinned
# official nginx image (tests/Dockerfile), checks that the compiled .so and vendor dictionaries
# load with nginx -t, then proxies a RADIUS Access-Request through NGINX and checks the access
# log shows the parsed request and response fields. Run from the repo root with
# .github/scripts/smoke.sh nginx/ngx_stream_radius_module.
set -euo pipefail
# shellcheck source=../../../.github/scripts/smoke-lib.sh
source "$(git rev-parse --show-toplevel)/.github/scripts/smoke-lib.sh"

build radius . -f tests/Dockerfile
build radius-test . -f tests/Dockerfile --target test

echo "==> module and vendor dictionaries validate (nginx -t)"
docker run --rm -v "$PWD/tests/nginx.conf:/etc/nginx/nginx.conf:ro" smoke-radius nginx -t
echo "ok: module and vendor dictionaries load"

start radius 15812:1812/udp -v "$PWD/tests/nginx.conf:/etc/nginx/nginx.conf:ro" smoke-radius

for i in $(seq 1 30); do
  docker run --rm --network container:smoke-radius smoke-radius-test && break
  [ "$i" -lt 30 ] || { SMOKE_FAILED=1; exit 1; }
  sleep 1
done

for i in $(seq 1 30); do
  log=$(docker logs smoke-radius 2>/dev/null)
  grep -qF 'radius_valid="1" code_name="Access-Request" user="alice" resp_code="2" resp_name="Access-Accept"' <<<"$log" && break
  [ "$i" -lt 30 ] || { echo "FAIL: parsed RADIUS request/response not found in access log" >&2; SMOKE_FAILED=1; exit 1; }
  sleep 1
done
echo "ok: module parsed Access-Request and Access-Accept in access log"
