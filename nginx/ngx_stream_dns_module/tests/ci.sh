#!/usr/bin/env bash
# Smoke test: the image build compiles and runs the parser unit tests, then builds the module for
# the official nginx image. This starts it with tests/nginx.conf, which proxies to a local DNS
# responder instead of 8.8.8.8, and runs test/test_nginx.py (the Dockerfile's test stage, on the
# same network): it sends an A query over UDP and over TCP and checks each reply. Then it checks
# the access log shows what the module parsed from both, request and response. Run from the repo
# root with .github/scripts/smoke.sh nginx/ngx_stream_dns_module.
set -euo pipefail
# shellcheck source=../../../.github/scripts/smoke-lib.sh
source "$(git rev-parse --show-toplevel)/.github/scripts/smoke-lib.sh"

build dns .
build dns-test . --target test

echo "==> the image's nginx.conf and the test config load"
docker run --rm smoke-dns nginx -t
docker run --rm -v "$PWD/tests/nginx.conf:/etc/nginx/nginx.conf:ro" smoke-dns nginx -t

start dns 15353:5353 -v "$PWD/tests/nginx.conf:/etc/nginx/nginx.conf:ro" smoke-dns

for i in $(seq 1 30); do
  docker run --rm --network container:smoke-dns smoke-dns-test && break
  [ "$i" -lt 30 ] || { SMOKE_FAILED=1; exit 1; }
  sleep 1
done

# A session is logged when it ends: after the one UDP reply (proxy_responses 1), or when the client
# closes the TCP connection.
for want in 'UDP qname="example.com" qtype="A" id="4660" rcode="NOERROR" ips="192.0.2.1"' \
            'TCP qname="example.com" qtype="A" id="22136" rcode="NOERROR" ips="192.0.2.1"'; do
  for i in $(seq 1 30); do
    docker logs smoke-dns 2>/dev/null | grep -qF -- "$want" && break
    [ "$i" -lt 30 ] || { echo "FAIL: access log has no line with: $want" >&2; SMOKE_FAILED=1; exit 1; }
    sleep 1
  done
  echo "ok: access log: $want"
done
