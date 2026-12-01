#!/usr/bin/env bash
# Build the demo: kind with a local registry, NGINX Gateway Fabric with its two Gateways,
# recap-site, the summarizer InferencePool, and NemoClaw's OpenClaw sandbox, whose policy
# sends every call it makes through the agent-egress Gateway. Safe to re-run.
#
#   ./up.sh          the demo: Ollama on the Mac, two vLLM pods, and NemoClaw
#   ./up.sh --mock   simulated models (llm-d-inference-sim) in place of Ollama and vLLM, and
#                    no NemoClaw: everything NGINX does, without a GPU or a NemoClaw build.
#                    tests/mock.sh tests it.
set -euo pipefail
source "$(dirname "$0")/common/env.sh"
cd "$DEMO"
mock=false
case "${1:-}" in
  "") ;;
  --mock) mock=true ;;
  *) echo "usage: ./up.sh [--mock]" >&2; exit 2 ;;
esac

echo "== kind cluster and registry"
if ! kind get clusters | grep -qx "$CLUSTER"; then
  kind create cluster --config common/cluster.yaml --wait 180s
fi
docker inspect "$REG_NAME" >/dev/null 2>&1 || docker run -d --restart=unless-stopped --name "$REG_NAME" \
  -p "127.0.0.1:${REG_PORT}:5000" -v "${REG_NAME}:/var/lib/registry" registry:3 >/dev/null
docker start "$REG_NAME" >/dev/null
docker network connect kind "$REG_NAME" 2>/dev/null || true
docker exec "$NODE" mkdir -p "/etc/containerd/certs.d/localhost:${REG_PORT}"
printf '[host."http://%s:5000"]\n' "$REG_NAME" | docker exec -i "$NODE" tee "/etc/containerd/certs.d/localhost:${REG_PORT}/hosts.toml" >/dev/null
$K wait --for=condition=Ready node --all --timeout=120s

echo "== NGINX Gateway Fabric 2.9.0 (Gateway API and Inference Extension CRDs, then the chart)"
# The CRD versions NGINX Gateway Fabric 2.9.0 pins in config/crd/, from each project's
# release: the same CRDs, without kubectl kustomize's git clone.
$K apply --server-side -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.7.0/standard-install.yaml >/dev/null
$K apply --server-side -f https://github.com/kubernetes-sigs/gateway-api-inference-extension/releases/download/v1.6.2/manifests.yaml >/dev/null
helm --kube-context "$CTX" upgrade --install ngf oci://ghcr.io/nginx/charts/nginx-gateway-fabric \
  --version 2.9.0 -n nginx-gateway --create-namespace -f k8s/ngf-values.yaml --wait --timeout 5m >/dev/null

echo "== cert-manager, for the router's certificate"
helm --kube-context "$CTX" upgrade --install cert-manager oci://quay.io/jetstack/charts/cert-manager \
  --version v1.20.5 -n cert-manager --create-namespace --set crds.enabled=true --wait --timeout 5m >/dev/null

echo "== recap-site"
$K apply -f k8s/recap-site.yaml
$K -n recap rollout status deploy/recap-site --timeout=180s

if $mock; then
  echo "== two simulated model servers, and the router's certificate"
  # Everything in model-servers.yaml except vLLM itself: its Deployment, model download, and cache.
  awk 'BEGIN { RS = "\n---\n"; ORS = "\n---\n" }
       !/kind: (Deployment|Job|PersistentVolumeClaim)\n/' k8s/model-servers.yaml | $K apply -f -
  $K apply -f k8s/mock/model-servers.yaml
  $K -n summarizer wait --for=condition=Ready certificate/epp-cert --timeout=120s
  $K -n summarizer rollout status deploy/summarizer --timeout=5m
else
echo "== the vLLM CPU image, in the local registry (about 3 GB to pull the first time)"
if ! curl -sf "http://127.0.0.1:${REG_PORT}/v2/vllm/vllm-openai-cpu/manifests/v0.34.0" \
     -H 'Accept: application/vnd.oci.image.index.v1+json' >/dev/null; then
  docker pull -q vllm/vllm-openai-cpu:v0.34.0 >/dev/null
  docker tag vllm/vllm-openai-cpu:v0.34.0 "localhost:${REG_PORT}/vllm/vllm-openai-cpu:v0.34.0"
  docker push -q "localhost:${REG_PORT}/vllm/vllm-openai-cpu:v0.34.0" >/dev/null
fi

echo "== two vLLM pods with Qwen3-0.6B, and the router's certificate"
$K apply -f k8s/model-servers.yaml
$K -n summarizer wait --for=condition=Ready certificate/epp-cert --timeout=120s
$K -n summarizer wait --for=condition=complete job/fetch-model --timeout=15m
$K -n summarizer rollout status deploy/summarizer --timeout=20m
fi

echo "== the llm-d router, which creates the InferencePool"
helm --kube-context "$CTX" upgrade --install summarizer oci://ghcr.io/llm-d/charts/llm-d-router-gateway \
  --version v1.0.0 -n summarizer -f k8s/router-values.yaml --wait --timeout 5m >/dev/null

echo "== the keys NGINX checks, from secrets/ (exact, case-sensitive match on the whole header)"
$K create namespace gateways --dry-run=client -o yaml | $K apply -f - >/dev/null
model_key="$(cat secrets/model-key)"; upload_key="$(cat secrets/upload-key)"
$K -n gateways create secret generic agent-keys \
  --from-literal=model-key.map="\"~^Bearer ${model_key}\$\" 1;" \
  --from-literal=upload-key.map="\"~^${upload_key}\$\" 1;" \
  --dry-run=client -o yaml | $K apply -f - >/dev/null

echo "== the Gateways: edge, and agent-egress with its routes and the pool"
$K apply -f k8s/gateways.yaml
$K -n gateways wait --for=condition=Programmed gateway/edge gateway/agent-egress --timeout=180s
$K -n gateways rollout status deploy/edge-nginx deploy/agent-egress-nginx --timeout=180s

if $mock; then
  echo "== a simulated Ollama behind the model route"
  $K apply -f k8s/mock/ollama.yaml
  $K -n gateways rollout status deploy/ollama-mock --timeout=5m
  echo "Mock mode is up: simulated models, no NemoClaw. The site: http://127.0.0.1:${SITE_PORT}/"
  echo "Test it: tests/mock.sh"
  exit 0
fi

echo "== agent-sandbox controller (NemoClaw's Kubernetes mode runs sandboxes with it)"
$K apply --server-side -f https://github.com/kubernetes-sigs/agent-sandbox/releases/download/v1.0.3/sandbox.yaml >/dev/null
$K -n agent-sandbox-system rollout status deploy/agent-sandbox-controller --timeout=180s

echo "== the OpenClaw image, in the local registry"
mkdir -p images
if [ ! -s images/openclaw.ref ]; then
  : "${NEMOCLAW_SRC:?set NEMOCLAW_SRC to your NemoClaw checkout (see common/build-nemoclaw.md)}"
  docker tag nc-fabric:openclaw "localhost:${REG_PORT}/nemoclaw/openclaw:demo"
  docker push -q "localhost:${REG_PORT}/nemoclaw/openclaw:demo" >/dev/null
  digest="$(curl -sI -H 'Accept: application/vnd.oci.image.index.v1+json' \
    "http://127.0.0.1:${REG_PORT}/v2/nemoclaw/openclaw/manifests/demo" \
    | awk -F': ' 'tolower($1)=="docker-content-digest"{print $2}' | tr -d '\r')"
  rm -f images/openclaw.metadata.json
  (cd "$NEMOCLAW_SRC" && cargo images export-metadata --registry "127.0.0.1:${REG_PORT}/nemoclaw/openclaw@${digest}" \
    --output "$DEMO/images/openclaw.metadata.json" >/dev/null)
  echo "localhost:${REG_PORT}/nemoclaw/openclaw@${digest}" > images/openclaw.ref
fi

echo "== NemoClaw: the OpenShell gateway and the recap sandbox"
# A NemoClaw deployment keeps one UID for life; make it once.
[ -s .nemoclaw-uid ] || uuidgen | tr '[:upper:]' '[:lower:]' > .nemoclaw-uid
common/nemoclaw.sh apply --progress plain | { grep -E 'complete|Apply|rror' || true; }
for _ in $(seq 1 60); do [ -n "$(sandbox_pod)" ] && break; sleep 5; done
$K -n nemoclaw wait --for=condition=Ready "pod/$(sandbox_pod)" --timeout=300s
for _ in $(seq 1 30); do common/openclaw.sh cron status >/dev/null 2>&1 && break; sleep 5; done
common/recap-install.sh
./recap-schedule.sh

echo "The demo is up. The site: http://127.0.0.1:${SITE_PORT}/  Try: ./try.sh"
echo "To keep it running daily on a laptop that sleeps, install launchd/ (see the file);"
echo "it runs recover.sh, which also catches up on a recap the Mac slept through."
