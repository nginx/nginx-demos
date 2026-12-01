#!/usr/bin/env bash
# Creates the kind cluster and installs the platform: Gateway API + Inference Extension CRDs,
# NGINX Gateway Fabric, Kyverno, Policy Reporter.
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=../../lab/versions.env
source lab/versions.env
# shellcheck disable=SC1091  # generated in lab/Dockerfile from setup/cluster/Chart.yaml
source /etc/chart-versions.env

chart_field() {
  local val
  val=$(yq ".dependencies[] | select(.name == \"$1\") | .$2" setup/cluster/Chart.yaml)
  [ -n "$val" ] && [ "$val" != "null" ] || { echo "setup/cluster/Chart.yaml: missing $1.$2" >&2; exit 1; }
  printf '%s\n' "$val"
}

KYVERNO_CHART_VERSION=$(chart_field kyverno version)
KYVERNO_CHART_REPO=$(chart_field kyverno repository)
POLICY_REPORTER_CHART_VERSION=$(chart_field policy-reporter version)
POLICY_REPORTER_CHART_REPO=$(chart_field policy-reporter repository)

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

if ! kind get clusters 2>/dev/null | grep -qx "$CLUSTER_NAME"; then
  step "Creating kind cluster $CLUSTER_NAME"
  kind create cluster --name "$CLUSTER_NAME" --image "$KIND_NODE_IMAGE" --config setup/cluster/kind-config.yaml
fi
kubectl config use-context "kind-$CLUSTER_NAME" >/dev/null

step "Loading images into the cluster (nothing is pulled in-cluster)"
setup/cluster/images.sh

step "Gateway API $GATEWAY_API_VERSION (standard) and Inference Extension $GIE_VERSION CRDs"
kubectl apply --server-side -f \
  "https://github.com/kubernetes-sigs/gateway-api/releases/download/$GATEWAY_API_VERSION/standard-install.yaml"
kubectl apply --server-side -f \
  "https://github.com/kubernetes-sigs/gateway-api-inference-extension/releases/download/$GIE_VERSION/manifests.yaml"

step "InferenceObjective CRD (llm-d-router $LLMD_ROUTER_VERSION)"
kubectl apply --server-side -f \
  "https://raw.githubusercontent.com/llm-d/llm-d-router/$LLMD_ROUTER_VERSION/config/crd/bases/llm-d.ai_inferenceobjectives.yaml"

step "NGINX Gateway Fabric $NGF_VERSION"
helm upgrade --install ngf oci://ghcr.io/nginx/charts/nginx-gateway-fabric \
  --version "$NGF_VERSION" -n nginx-gateway --create-namespace \
  -f setup/cluster/values/ngf.yaml --wait

step "Kyverno $KYVERNO_VERSION (chart $KYVERNO_CHART_VERSION)"
helm upgrade --install kyverno kyverno --repo "$KYVERNO_CHART_REPO" \
  --version "$KYVERNO_CHART_VERSION" -n kyverno --create-namespace \
  -f setup/cluster/values/kyverno.yaml \
  --set "webhooksCleanup.image.tag=$KYVERNO_VERSION" \
  --set "test.image.tag=$KYVERNO_VERSION" --wait

step "Policy Reporter (chart $POLICY_REPORTER_CHART_VERSION)"
helm upgrade --install policy-reporter policy-reporter --repo "$POLICY_REPORTER_CHART_REPO" \
  --version "$POLICY_REPORTER_CHART_VERSION" -n policy-reporter --create-namespace \
  -f setup/cluster/values/policy-reporter.yaml --wait

step "Platform installed"
