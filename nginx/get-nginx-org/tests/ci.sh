#!/usr/bin/env bash
# Smoke test: checks nginx.sh syntax and CLI flags, confirms index.txt still fails POSIX sh
# parsing on its first line (so piping the landing page into sh runs nothing), and tests piping
# nginx.sh into sh inside pinned Ubuntu (apt + PGP keys) and Alpine (apk + RSA key) containers.
# Run from the repo root with .github/scripts/smoke.sh nginx/get-nginx-org.
set -euo pipefail
# shellcheck source=../../../.github/scripts/smoke-lib.sh
source "$(git rev-parse --show-toplevel)/.github/scripts/smoke-lib.sh"

ubuntu="ubuntu:24.04@sha256:66460d557b25769b102175144d538d88219c077c678a49af4afca6fbfc1b5252"
alpine="alpine:3.23@sha256:469c9ea410b9215eaee7976ba6c0639039b444be8e5d638f7abbada189971eb2"

echo "==> syntax and landing-page guard"
sh -n nginx.sh
echo "ok: nginx.sh parses as POSIX sh"

if sh -n index.txt >/dev/null 2>&1; then
  echo "FAIL: index.txt parsed as valid sh (its title line must be a syntax error)" >&2
  SMOKE_FAILED=1
  exit 1
fi
echo "ok: index.txt stops sh on line 1"

sh nginx.sh --help | grep -q -- '--dry-run'
echo "ok: --help works"

echo "==> dry-run on Ubuntu 24.04"
docker run --rm -v "$PWD/nginx.sh:/nginx.sh:ro" "$ubuntu" sh -c '
  sh /nginx.sh --dry-run
  ! command -v nginx >/dev/null 2>&1'
echo "ok: --dry-run made no changes"

echo "==> install mainline + njs on Ubuntu 24.04 (apt + PGP verification)"
docker run --rm -v "$PWD/nginx.sh:/nginx.sh:ro" "$ubuntu" sh -c '
  cat /nginx.sh | sh -s -- -y --module njs
  /usr/sbin/nginx -V 2>&1 | grep -q "nginx version:"
  test -f /usr/lib/nginx/modules/ngx_http_js_module.so
  /usr/sbin/nginx -t'
echo "ok: Ubuntu 24.04 install verified"

echo "==> install mainline + njs on Alpine 3.23 (apk + RSA key verification)"
docker run --rm -v "$PWD/nginx.sh:/nginx.sh:ro" "$alpine" sh -c '
  cat /nginx.sh | sh -s -- -y --module njs
  /usr/sbin/nginx -V 2>&1 | grep -q "nginx version:"
  test -f /usr/lib/nginx/modules/ngx_http_js_module.so
  /usr/sbin/nginx -t'
echo "ok: Alpine 3.23 install verified"
