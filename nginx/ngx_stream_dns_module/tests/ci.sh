#!/usr/bin/env bash
# Smoke test: the image build compiles and runs the parser unit tests, then builds the module for
# the official nginx image. This starts it, sends DNS queries over UDP and TCP with the module's
# test/test_nginx.py (the Dockerfile's test stage, on the same network), and checks the access log
# shows the module parsed them. Run from the repo root with
# .github/scripts/smoke.sh nginx/ngx_stream_dns_module.
set -euo pipefail
# shellcheck source=../../../.github/scripts/smoke-lib.sh
source "$(git rev-parse --show-toplevel)/.github/scripts/smoke-lib.sh"

build dns .
build dns-test . --target test
start dns 15353:5353 smoke-dns

docker exec smoke-dns nginx -t
for i in $(seq 1 30); do
  docker run --rm --network container:smoke-dns smoke-dns-test && break
  [ "$i" -lt 30 ] || { SMOKE_FAILED=1; exit 1; }
  sleep 1
done
echo "ok: UDP and TCP queries accepted"

# A session is logged when it ends: once 8.8.8.8 answers, or the client closes the TCP connection.
for i in $(seq 1 30); do
  log=$(docker logs smoke-dns 2>/dev/null)
  grep -q 'TCP qname="example.com" qtype="A"' <<<"$log" && break
  [ "$i" -lt 30 ] || { echo "FAIL: no parsed TCP query for example.com in the access log" >&2; SMOKE_FAILED=1; exit 1; }
  sleep 1
done
echo "ok: the module parsed the query (qname and qtype in the access log)"
