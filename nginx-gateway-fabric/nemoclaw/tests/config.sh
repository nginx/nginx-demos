#!/usr/bin/env bash
# The Gateways: one controller, two Gateways with their own NGINX, the config
# NGINX Gateway Fabric generated for the model route, and the JSON access log.
set -euo pipefail
source "$(dirname "$0")/../common/env.sh"
echo "== One controller";              $K -n nginx-gateway get deploy
echo; echo "== Two Gateways";          $K get gateway -A
echo; echo "== Two NGINX data planes"; $K -n gateways get deploy,svc
echo; echo "== The model route's generated config (nginx -T)"
$K -n gateways exec deploy/agent-gateway-nginx -- nginx -T 2>/dev/null \
  | grep -E '^\s*(resolver|upstream|server .*resolve|location|include .*ProxySettings|proxy_pass|js_content|internal;)' | head -20
echo; echo "== The site through the site-gateway"
curl -s -m 5 "http://127.0.0.1:${SITE_PORT}/" | head -3
echo; echo "== The agent makes a call, and it lands in the log as one JSON line"
"$DEMO/common/agent.sh" "Reply with exactly one word: pong" >/dev/null
$K -n gateways logs deploy/agent-gateway-nginx -c nginx --since=10m | grep '"uri"' | tail -2
