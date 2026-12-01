#!/usr/bin/env bash
# Smoke test: checks nginx.sh syntax and CLI flags, confirms index.txt still fails POSIX sh
# parsing on its first line (so piping the landing page into sh runs nothing), and tests piping
# nginx.sh into sh inside Ubuntu (apt + PGP keys) and Alpine (apk + RSA key) containers, built
# from the digest-pinned stages in tests/Dockerfile. Run from the repo root with
# .github/scripts/smoke.sh nginx/get-nginx-org.
set -euo pipefail
# shellcheck source=../../../.github/scripts/smoke-lib.sh
source "$(git rev-parse --show-toplevel)/.github/scripts/smoke-lib.sh"

echo "==> syntax and landing-page guard"
sh -n nginx.sh
echo "ok: nginx.sh parses as POSIX sh"

if sh -n index.txt >/dev/null 2>&1; then
  echo "FAIL: index.txt parsed as valid sh (its title line must be a syntax error)" >&2
  SMOKE_FAILED=1
  exit 1
fi
echo "ok: index.txt stops sh on line 1"

help=$(sh nginx.sh --help)  # not piped: grep -q exiting early would SIGPIPE sh under pipefail
grep -q -- '--dry-run' <<<"$help"
echo "ok: --help works"

build get-nginx-org-ubuntu tests --target ubuntu
build get-nginx-org-alpine tests --target alpine

# The scripts run in `sh -ec`, so any failing command fails the test, not just the last one.
echo "==> dry-run on Ubuntu"
docker run --rm -v "$PWD/nginx.sh:/nginx.sh:ro" smoke-get-nginx-org-ubuntu sh -ec '
  sh /nginx.sh --dry-run
  ! command -v nginx >/dev/null 2>&1'
echo "ok: --dry-run made no changes"

install_check='
  cat /nginx.sh | sh -s -- -y --module njs
  /usr/sbin/nginx -V 2>&1 | grep -q "nginx version:"
  test -f /usr/lib/nginx/modules/ngx_http_js_module.so
  /usr/sbin/nginx -t'

echo "==> install mainline + njs on Ubuntu (apt + PGP verification)"
docker run --rm -v "$PWD/nginx.sh:/nginx.sh:ro" smoke-get-nginx-org-ubuntu sh -ec "$install_check"
echo "ok: Ubuntu install verified"

echo "==> install mainline + njs on Alpine (apk + RSA key verification)"
docker run --rm -v "$PWD/nginx.sh:/nginx.sh:ro" smoke-get-nginx-org-alpine sh -ec "$install_check"
echo "ok: Alpine install verified"
