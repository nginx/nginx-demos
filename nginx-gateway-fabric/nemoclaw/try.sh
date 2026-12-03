#!/usr/bin/env bash
# Run the demo's tests: ./try.sh runs them all, ./try.sh bypass checks pool runs some.
#   model-call  one model call through agent-gateway, in the NGINX log
#   bypass      checks that no call leaves the sandbox except through NGINX
#   config      one controller, two Gateways, the generated NGINX config, the JSON log
#   checks      the key check (401), the GPU cap (429), the upload route, route status
#   publish     the daily recap, by hand: fetch, write, render, upload, live on the site
#   pool        the InferencePool: load spread, losing a pod, losing the router
set -euo pipefail
cd "$(dirname "$0")"
all=(model-call bypass config checks publish pool)
tests=("$@"); [ $# -gt 0 ] || tests=("${all[@]}")
for t in "${tests[@]}"; do
  [ -x "tests/$t.sh" ] || { echo "no test '$t'; pick from: ${all[*]}" >&2; exit 2; }
  echo "######## $t"
  "tests/$t.sh"
  echo
done
