#!/usr/bin/env bash
# Pass/fail test of everything NGINX does, against ./up.sh --mock: simulated models, no
# NemoClaw. A short-lived pod beside the Gateway stands in for the sandbox's supervisor, and
# the keys reach it as mounted files, never on a command line. Exits non-zero on the first
# check that fails.
set -euo pipefail
source "$(dirname "$0")/../common/env.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok: $*"; }
expect() {  # expect <what> <wanted> <got>
  [ "${3-}" = "$2" ] || fail "$1: wanted $2, got ${3:-nothing}"
  pass "$1 ($3)"
}

$K -n gateways create secret generic probe-keys \
  --from-file=model-key="$DEMO/secrets/model-key" --from-file=upload-key="$DEMO/secrets/upload-key" \
  --dry-run=client -o yaml | $K apply -f - >/dev/null
cleanup() {
  $K -n gateways delete secret probe-keys --ignore-not-found >/dev/null 2>&1 || true
  $K -n summarizer scale deploy/summarizer-epp --replicas=1 >/dev/null 2>&1 || true
}
trap cleanup EXIT

# lines <array>: read stdin into the array, one element per line. Not mapfile, which
# bash before 4.0 doesn't have.
lines() { local _l; eval "$1=()"; while IFS= read -r _l; do eval "$1+=(\"\$_l\")"; done; }

# probe <namespace>: run the shell script on stdin in a curl pod; the keys are in /k.
# PROBE_LABELS=k=v gives the pod a label, to stand in for one Gateway's NGINX pods.
probe() {
  $K -n "$1" run "probe-$RANDOM" --rm -i --restart=Never --quiet --image=curlimages/curl:8.19.0 \
    ${PROBE_LABELS:+--labels="$PROBE_LABELS"} \
    --overrides='{"spec":{"volumes":[{"name":"k","secret":{"secretName":"probe-keys","optional":true}}],
      "containers":[{"name":"p","image":"curlimages/curl:8.19.0","stdin":true,"stdinOnce":true,
      "command":["sh","-s"],"volumeMounts":[{"name":"k","mountPath":"/k","readOnly":true}]}]}}' --command -- sh -s
}

echo "== Routes are accepted, with no rule left out"
for r in models uploads summarizer; do
  conds="$($K -n gateways get httproute "$r" -o jsonpath='{range .status.parents[*].conditions[*]}{.type}={.status} {end}')"
  [[ "$conds" == *"Accepted=True"* ]] || fail "route $r not accepted: $conds"
  [[ "$conds" != *"PartiallyInvalid=True"* ]] || fail "route $r dropped a rule: $conds"
  pass "route $r: $conds"
done

echo; echo "== The model route (agent-gateway :80)"
# shellcheck disable=SC2016  # expanded in the probe pod
lines r < <(probe gateways <<'SH'
B=http://agent-gateway-nginx.gateways.svc.cluster.local
key() { printf 'Authorization: Bearer %s' "$(cat /k/model-key)"; }
code() { curl -s -o /dev/null -m 30 -w '%{http_code}' "$@"; }
echo "$(code -X POST $B/v1/chat/completions -d '{}')"
echo "$(code -X POST -H 'Authorization: Bearer nope' $B/v1/chat/completions -d '{}')"
echo "$(code -H "$(key)" $B/v1/models)"
echo "$(code -H "$(key)" $B/api/tags)"
body='{"model":"qwen3.6:35b-a3b-nvfp4","messages":[{"role":"user","content":"hi"}],"max_tokens":20}'
for i in 1 2 3 4; do
  code -X POST -H "$(key)" -H 'Content-Type: application/json' -d "$body" $B/v1/chat/completions > /tmp/c$i &
done; wait
cat /tmp/c1 /tmp/c2 /tmp/c3 /tmp/c4 | fold -w3 | sort | tr '\n' ' '; echo
exit 0
SH
)
expect "no key" 401 "${r[0]-}"
expect "wrong key" 401 "${r[1]-}"
expect "right key, GET /v1/models" 200 "${r[2]-}"
expect "Ollama's admin API has no route" 404 "${r[3]-}"
expect "GPU cap, four calls at once" "200 200 429 429 " "${r[4]-}"

echo; echo "== The upload route, and recap-site's deployer"
# shellcheck disable=SC2016  # expanded in the probe pod
lines r < <(probe gateways <<'SH'
B=http://agent-gateway-nginx.gateways.svc.cluster.local
code() { curl -s -o /dev/null -m 30 -w '%{http_code}' "$@"; }
up() { printf 'X-Upload-Key: %s' "$(cat /k/upload-key)"; }
mkdir -p /tmp/site && cd /tmp/site
stamp=$(date -u +%Y%m%dT%H%M%SZ)
echo "<h1>mock $stamp</h1>" > index.html && tar -czf /tmp/site.tar.gz index.html
echo "$(code -X PUT --data-binary @/tmp/site.tar.gz $B/inbox/recap-$stamp.tar.gz)"
echo "$(code -X PUT -H "$(up)" --data-binary @/tmp/site.tar.gz $B/inbox/bad%20name.tar.gz)"
echo "$(code -X PUT -H "$(up)" --data-binary @/tmp/site.tar.gz $B/inbox/recap-$stamp.tar.gz)"
echo "recap-$stamp.tar.gz"
exit 0
SH
)
expect "upload without the key" 401 "${r[0]-}"
expect "upload with a bad file name" 404 "${r[1]-}"
expect "upload with the key" 201 "${r[2]-}"
name="${r[3]-}"
for _ in $(seq 1 30); do
  live="$(curl -s -m 5 "http://127.0.0.1:${SITE_PORT}/build.txt" | sed -n 's/^upload: //p')"
  [ "$live" = "$name" ] && break; sleep 2
done
expect "the site-gateway serves the new upload" "$name" "$live"

echo; echo "== recap-site takes traffic only from the Gateways (NetworkPolicy)"
# recap-site's Service: the site on port 80 (container port 8080), uploads on 8081. Each port
# is probed from a pod the policy blocks, and from one with the label of the Gateway it allows,
# so a wrong port or a broken policy fails here rather than passing as a blocked connection.
site=http://recap-site.recap.svc:80/healthz
upload=http://recap-site.recap.svc:8081/inbox/probe.tar.gz
blocked() { curl -s -o /dev/null -m 5 -w '%{http_code}' "$1" || true; }
lines r < <(probe gateways <<SH
$(declare -f blocked)
blocked $site; echo; blocked $upload; echo
exit 0
SH
)
expect "site port from a pod that isn't a Gateway" 000 "${r[0]-}"
expect "upload port from a pod that isn't a Gateway" 000 "${r[1]-}"
lines r < <(PROBE_LABELS=gateway.networking.k8s.io/gateway-name=site-gateway probe gateways <<SH
curl -s -o /dev/null -m 5 -w '%{http_code}' $site; echo
exit 0
SH
)
expect "site port from the site-gateway's pods" 200 "${r[0]-}"
lines r < <(PROBE_LABELS=gateway.networking.k8s.io/gateway-name=agent-gateway probe gateways <<SH
curl -s -o /dev/null -m 5 -w '%{http_code}' $upload; echo
exit 0
SH
)
expect "upload port from the agent-gateway's pods (a GET, which limit_except refuses)" 403 "${r[0]-}"

echo; echo "== The InferencePool (agent-gateway :8000)"
# shellcheck disable=SC2016  # expanded in the probe pod
pool='P=http://agent-gateway-nginx.gateways.svc.cluster.local:8000/v1/chat/completions
call() { curl -s -o /dev/null -m 30 -w "%{http_code}\n" -X POST -H "Authorization: Bearer $(cat /k/model-key)" \
  -H "Content-Type: application/json" -d "{\"model\":\"summarizer\",\"messages\":[{\"role\":\"user\",\"content\":\"item $1\"}],\"max_tokens\":20}" $P; }'
lines r < <(probe gateways <<SH
$pool
curl -s -o /dev/null -m 30 -w "%{http_code}\n" -X POST -d '{}' \$P
for i in 1 2 3 4 5 6; do call \$i; done | sort | uniq -c | awk '{print \$2 "x" \$1}'
exit 0
SH
)
expect "pool without the key" 401 "${r[0]-}"
expect "pool calls through the llm-d router" "200x6" "${r[1]-}"

echo; echo "== The router down: NGINX fails open and balances the pods itself"
failopens() { $K -n gateways logs deploy/agent-gateway-nginx -c nginx 2>/dev/null | grep -c 'fail-open' || true; }
before="$(failopens)"
$K -n summarizer scale deploy/summarizer-epp --replicas=0 >/dev/null
$K -n summarizer wait --for=delete pod -l llm-d-router-gateway=summarizer-epp --timeout=60s >/dev/null 2>&1 || sleep 10
lines r < <(probe gateways <<SH
$pool
for i in 1 2 3 4; do call \$i; done | sort | uniq -c | awk '{print \$2 "x" \$1}'
exit 0
SH
)
expect "pool calls with the router down" "200x4" "${r[0]-}"
# The log reaches kubectl a moment after the calls return: wait for new fail-open lines.
after="$before"
for _ in $(seq 1 30); do
  after="$(failopens)"; [ "$after" -gt "$before" ] && break; sleep 2
done
[ "$after" -gt "$before" ] || fail "NGINX didn't log the fail-open"
pass "NGINX logged the fail-open ($((after - before)) lines)"

echo; echo "All checks passed."
