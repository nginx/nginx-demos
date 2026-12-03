#!/usr/bin/env bash
# The InferencePool: how the router spread load (different prompts vs one repeated
# prompt), losing a vLLM pod mid-run, and losing the router (fail-open).
# Runs from a short-lived pod beside the Gateway; the key reaches it as a mounted file.
set -euo pipefail
source "$(dirname "$0")/../common/env.sh"
$K -n gateways create secret generic probe-key --from-file=model-key="$DEMO/secrets/model-key" \
  --dry-run=client -o yaml | $K apply -f - >/dev/null
trap '$K -n gateways delete secret probe-key --ignore-not-found >/dev/null; $K -n summarizer scale deploy/summarizer-epp --replicas=1 >/dev/null 2>&1 || true' EXIT
probe() {
  $K -n gateways run "probe-$RANDOM" --rm -i --restart=Never --quiet --image=curlimages/curl \
    --overrides='{"spec":{"volumes":[{"name":"k","secret":{"secretName":"probe-key"}}],
      "containers":[{"name":"p","image":"curlimages/curl","stdin":true,"stdinOnce":true,
      "command":["sh","-s"],"volumeMounts":[{"name":"k","mountPath":"/k","readOnly":true}]}]}}' --command -- sh -s
}
pods() { $K -n summarizer get pods -l app=summarizer -o jsonpath='{range .items[*]}{.status.podIP} {.metadata.name}{"\n"}{end}'; }
per_pod() {  # the last N pool calls in the access log, counted by the vLLM pod that served them
  $K -n gateways logs deploy/agent-gateway-nginx -c nginx --since=5m | grep '^{"time"' | grep ':8000"' | tail -"$1" \
    | python3 -c 'import json,sys,collections; c=collections.Counter(json.loads(l)["upstream"] for l in sys.stdin); print(dict(c))'
}
# shellcheck disable=SC2016  # expanded in the probe pod, not here
REQ='P=http://agent-gateway-nginx.gateways.svc.cluster.local:8000/v1/chat/completions
call() { curl -s -o /dev/null -w "%{http_code} " -X POST -H "Authorization: Bearer $(cat /k/model-key)" \
  -H "Content-Type: application/json" -d "{\"model\":\"summarizer\",\"messages\":[{\"role\":\"user\",\"content\":\"Summarize in one sentence: $1\"}],\"max_tokens\":40}" $P; }'

echo "== The pods";  pods
echo; echo "== Twelve different prompts, half a second apart"
probe <<SH
$REQ
for i in \$(seq 1 12); do call "item number \$i about NGINX" & sleep 0.5; done; wait; echo
SH
per_pod 12
echo; echo "== Eight identical prompts at once (the prefix-cache scorer keeps them together)"
probe <<SH
$REQ
for i in \$(seq 1 8); do call "the same item" & done; wait; echo
SH
per_pod 8

echo; echo "== Deleting one vLLM pod in the middle of 16 requests"
victim="$(pods | head -1 | cut -d' ' -f2)"
( sleep 4; $K -n summarizer delete pod "$victim" --wait=false >/dev/null; echo "(deleted $victim)" ) &
probe <<SH
$REQ
for i in \$(seq 1 16); do call "request \$i" & sleep 0.5; done; wait; echo
SH
wait

echo; echo "== The router scaled to zero: NGINX falls back to the pool on its own"
$K -n summarizer scale deploy/summarizer-epp --replicas=0 >/dev/null
$K -n summarizer wait --for=delete pod -l llm-d-router-gateway=summarizer-epp --timeout=60s 2>/dev/null || sleep 10
probe <<SH
$REQ
for i in 1 2 3 4; do call "fallback \$i"; done; echo
SH
$K -n gateways logs deploy/agent-gateway-nginx -c nginx --since=2m 2>&1 | grep -m1 'fail-open' || true
$K -n summarizer scale deploy/summarizer-epp --replicas=1 >/dev/null
echo "(router back to one replica)"
