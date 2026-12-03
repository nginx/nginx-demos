#!/usr/bin/env bash
# The checks on the model and upload routes: the key check (401), the GPU cap (two 200s, two 429s from four
# long calls at once), the upload key, and route status. Runs from a short-lived pod
# beside the Gateway, standing in for the supervisor. The key reaches it as a mounted
# file, never on a command line.
set -euo pipefail
source "$(dirname "$0")/../common/env.sh"
$K -n gateways create secret generic probe-key --from-file=model-key="$DEMO/secrets/model-key" \
  --dry-run=client -o yaml | $K apply -f - >/dev/null
trap '$K -n gateways delete secret probe-key --ignore-not-found >/dev/null' EXIT

probe() {
  $K -n gateways run "probe-$RANDOM" --rm -i --restart=Never --quiet --image=curlimages/curl \
    --overrides='{"spec":{"volumes":[{"name":"k","secret":{"secretName":"probe-key"}}],
      "containers":[{"name":"p","image":"curlimages/curl","stdin":true,"stdinOnce":true,
      "command":["sh","-s"],"volumeMounts":[{"name":"k","mountPath":"/k","readOnly":true}]}]}}' --command -- sh -s
}

probe <<'SH'
B=http://agent-gateway-nginx.gateways.svc.cluster.local
auth() { printf 'Authorization: Bearer %s' "$(cat /k/model-key)"; }
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
echo "== The key check"
echo "no key:     $(code -X POST $B/v1/chat/completions -d '{}')"
echo "wrong key:  $(code -X POST -H 'Authorization: Bearer nope' $B/v1/chat/completions -d '{}')"
echo "right key:  $(code -H "$(auth)" $B/v1/models)"
echo
echo "== The GPU cap: four long calls at once"
body='{"model":"qwen3.6:35b-a3b-nvfp4","messages":[{"role":"user","content":"Count from 1 to 200, one number per line."}],"max_tokens":600}'
for i in 1 2 3 4; do
  curl -s -o /dev/null -w "call $i: %{http_code} after %{time_total}s\n" -X POST \
    -H "$(auth)" -H 'Content-Type: application/json' -d "$body" $B/v1/chat/completions &
done; wait
echo
echo "== The upload route"
echo "no key:             $(code -X PUT --data-binary x $B/inbox/test.tar.gz)"
echo "GET instead of PUT: $(code $B/inbox/test.tar.gz)"
SH

echo; echo "== Route status: Accepted, and no PartiallyInvalid (nothing dropped)"
for r in models uploads; do
  echo "$r: $($K -n gateways get httproute $r -o jsonpath='{range .status.parents[*].conditions[*]}{.type}={.status} {end}')"
done
