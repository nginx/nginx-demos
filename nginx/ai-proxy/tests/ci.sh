#!/usr/bin/env bash
# Smoke test: runs the demo as the README does (the NGINX image from the README with the demo's
# config, NJS script and key templates mounted) against a stand-in for the OpenAI and Anthropic
# APIs (tests/mock), so it needs no API keys and nothing reaches the real APIs. Follows the README:
# requests to both providers, the OpenAI to Anthropic translation, per-user model access, token
# usage in the access log, and failover after a restart with a bad OpenAI key. Run from the repo
# root with .github/scripts/smoke.sh nginx/ai-proxy.
set -euo pipefail
# shellcheck source=../../../.github/scripts/smoke-lib.sh
source "$(git rev-parse --show-toplevel)/.github/scripts/smoke-lib.sh"

# The image the README's docker run commands use.
image=$(sed -n 's/^ *\(nginx:[0-9][^ ]*\)$/\1/p' README.md | sort -u)
if [ "$(grep -c . <<<"$image")" != 1 ]; then
  echo "README.md's docker run commands should use one nginx image, found: ${image:-none}" >&2
  exit 1
fi

tmp=$(mktemp -d)
docker network create smoke-ai-proxy >/dev/null
trap 'SMOKE_FAILED=${SMOKE_FAILED:-$?}; smoke_cleanup; docker network rm smoke-ai-proxy >/dev/null 2>&1 || true; rm -rf "$tmp"' EXIT

# One certificate for both API hostnames. The proxy trusts only this certificate, so it can't reach
# the real APIs.
echo "==> certificate for the stand-in APIs"
docker run --rm --user "$(id -u):$(id -g)" -v "$tmp:/out" --entrypoint openssl "$image" \
  req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 1 -subj /CN=ai-proxy-smoke-test \
  -addext 'subjectAltName=DNS:api.openai.com,DNS:api.anthropic.com' \
  -keyout /out/key.pem -out /out/cert.pem

# The demo's config, resolving through Docker's DNS, which knows the stand-in's names, instead of
# 8.8.8.8.
mkdir "$tmp/config"
cp -R config/. "$tmp/config/"
sed 's/^resolver 8\.8\.8\.8;$/resolver 127.0.0.11 ipv6=off;/' config/aiproxy.conf >"$tmp/config/aiproxy.conf"
if ! grep -q '^resolver 127\.0\.0\.11 ' "$tmp/config/aiproxy.conf"; then
  echo "config/aiproxy.conf has no 'resolver 8.8.8.8;' line to point at Docker's DNS" >&2
  exit 1
fi

echo "==> start the stand-in APIs"
docker run -d --name smoke-ai-proxy-mock --network smoke-ai-proxy \
  --network-alias api.openai.com --network-alias api.anthropic.com \
  -v "$PWD/tests/mock/nginx.conf:/etc/nginx/nginx.conf:ro" \
  -v "$PWD/tests/mock/providers.js:/etc/nginx/providers.js:ro" \
  -v "$tmp/cert.pem:/certs/cert.pem:ro" -v "$tmp/key.pem:/certs/key.pem:ro" \
  "$image" >/dev/null
SMOKE_CONTAINERS+=(smoke-ai-proxy-mock)

# start_proxy <OpenAI key>: starts the demo like the README's docker run, with a tmpfs for the
# generated key snippets instead of the nginx-keys volume.
start_proxy() {
  docker rm -f smoke-ai-proxy >/dev/null 2>&1 || true
  start ai-proxy 15242:4242 --network smoke-ai-proxy \
    -v "$tmp/config:/etc/nginx:ro" \
    -v "$PWD/njs:/etc/njs:ro" \
    -v "$PWD/templates:/etc/nginx-ai-proxy/templates:ro" \
    --tmpfs /etc/nginx-ai-proxy/keys \
    -v "$tmp/cert.pem:/etc/ssl/certs/ca-certificates.crt:ro" \
    -e NGINX_ENVSUBST_TEMPLATE_DIR=/etc/nginx-ai-proxy/templates \
    -e NGINX_ENVSUBST_OUTPUT_DIR=/etc/nginx-ai-proxy/keys \
    -e OPENAI_API_KEY="$1" \
    -e ANTHROPIC_API_KEY=smoke-anthropic-key \
    "$image"
}

url=http://127.0.0.1:15242/v1/chat/completions
post=(-X POST -H 'Content-Type: application/json')
claude="claude-sonnet-4-20250514"
body() { printf '{"model":"%s","messages":[{"role":"user","content":"Hello"}]}' "$1"; }

# wait_upstreams: NGINX resolves the API hostnames after it starts, so wait until a request gets
# past the proxy's 502.
wait_upstreams() {
  local code=000
  for _ in $(seq 1 60); do
    code=$(curl -s -o /dev/null -w '%{http_code}' "${post[@]}" -H 'X-User: user-b' -d "$(body gpt-5)" "$url" || true)
    case $code in
      000 | 502) sleep 1 ;;
      *) return 0 ;;
    esac
  done
  echo "FAIL: the proxy didn't reach the stand-in APIs (last status $code)" >&2
  SMOKE_FAILED=1
  return 1
}

# logged <label> <regex>: the proxy's access log has a line matching <regex>.
logged() {
  local log
  log=$(docker logs smoke-ai-proxy 2>/dev/null)
  if grep -qE -- "$2" <<<"$log"; then
    echo "ok: $1"
  else
    echo "FAIL: $1: no access log line matches '$2'" >&2
    grep -F 'POST /v1/chat/completions' <<<"$log" >&2 || true
    SMOKE_FAILED=1
    return 1
  fi
}

start_proxy smoke-openai-key
wait_upstreams

expect "user-a: OpenAI model" 200 '"content":"Hello from the OpenAI stand-in"' \
  "$url" "${post[@]}" -H 'X-User: user-a' -d "$(body gpt-5)"
expect "user-a: Anthropic model, request and response translated" 200 \
  '"object":"chat.completion","model":"'$claude'","choices":[{"index":0,"finish_reason":"end_turn","message":{"role":"assistant","content":"Hello from the Anthropic stand-in (max_tokens=512, system=none)"}}]' \
  "$url" "${post[@]}" -H 'X-User: user-a' -d "$(body $claude)"
expect "user-a: system prompt and max_tokens carried over to Anthropic" 200 '(max_tokens=64, system=Be brief)' \
  "$url" "${post[@]}" -H 'X-User: user-a' \
  -d '{"model":"'$claude'","max_tokens":64,"messages":[{"role":"system","content":"Be brief"},{"role":"user","content":"Hello"}]}'
expect "user-b: no access to the Anthropic model" 404 'is not accessible to this user' \
  "$url" "${post[@]}" -H 'X-User: user-b' -d "$(body $claude)"
expect "no X-User header" 401 'User not specified' "$url" "${post[@]}" -d "$(body gpt-5)"
expect "unknown user" 403 'User not authorized' "$url" "${post[@]}" -H 'X-User: user-c' -d "$(body gpt-5)"
expect "invalid JSON" 400 'Invalid JSON in request body' "$url" "${post[@]}" -H 'X-User: user-a' -d '{'

logged "token usage logged for OpenAI" '" 200 .*prompt_tokens=7 completion_tokens=5 total_tokens=12$'
logged "token usage logged for Anthropic, mapped to OpenAI's names" '" 200 .*prompt_tokens=8 completion_tokens=4 total_tokens=12$'
logged "no token usage logged for a failed request" '" 404 .*prompt_tokens= completion_tokens= total_tokens=$'

echo "==> restart with a bad OpenAI key, as the README's failover walkthrough does"
start_proxy bad
wait_upstreams

expect "user-a: OpenAI fails, fails over to Anthropic" 200 '"model":"'$claude'"' \
  "$url" "${post[@]}" -H 'X-User: user-a' -d "$(body gpt-5)"
expect "user-b: no failover model, OpenAI's error returned" 401 '"code":"invalid_api_key"' \
  "$url" "${post[@]}" -H 'X-User: user-b' -d "$(body gpt-5)"
