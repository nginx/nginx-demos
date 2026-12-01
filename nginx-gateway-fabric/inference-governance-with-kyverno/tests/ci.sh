#!/usr/bin/env bash
# Smoke test: builds the lab image (lab/Dockerfile, with what lab/toolbox passes it: build args
# from lab/versions.env, and setup/cluster/ as the `chart` build context) and runs what `make test`
# and `make lint` run in it: every policy's Kyverno CLI tests and shellcheck + yamllint. Neither
# needs the lab's Docker daemon or a cluster, so they run in a throwaway container instead of the
# long-running lab.
# `make up` (a kind cluster, 5-8 minutes) isn't run here. Run from the repo root with
# .github/scripts/smoke.sh nginx-gateway-fabric/inference-governance-with-kyverno.
set -euo pipefail
# shellcheck source=../../../.github/scripts/smoke-lib.sh
source "$(git rev-parse --show-toplevel)/.github/scripts/smoke-lib.sh"

echo "==> versions.env and static manifests are in sync"
(
  # shellcheck source=../lab/versions.env
  source lab/versions.env
  grep -qF -- "llm-d-inference-sim:$INFERENCE_SIM_VERSION" setup/workloads/manifests/15-vendor.yaml \
    || { echo "FAIL: setup/workloads/manifests/15-vendor.yaml is out of sync with lab/versions.env" >&2; exit 1; }
  grep -qF -- "llm-d-router-endpoint-picker:$LLMD_ROUTER_VERSION" scenarios/3-unbudgeted-gpu-workloads/shadow-70b.yaml \
    || { echo "FAIL: scenarios/3-unbudgeted-gpu-workloads/shadow-70b.yaml EPP image is out of sync with lab/versions.env" >&2; exit 1; }
  grep -qF -- "llm-d-inference-sim:$INFERENCE_SIM_VERSION" scenarios/3-unbudgeted-gpu-workloads/shadow-70b.yaml \
    || { echo "FAIL: scenarios/3-unbudgeted-gpu-workloads/shadow-70b.yaml sim image is out of sync with lab/versions.env" >&2; exit 1; }
)
echo "ok: versions.env and static manifests are in sync"

# shellcheck disable=SC2207  # one word per build arg, as lab/toolbox builds them
build_args=($(sed -nE 's/^([A-Z_]+_(IMAGE|VERSION))=([^ #]+).*/--build-arg \1=\3/p' lab/versions.env))
build inference-governance-lab lab "${build_args[@]}" --build-context chart=setup/cluster

lab() { docker run --rm -v "$PWD:/demo:ro" -w /demo --entrypoint bash smoke-inference-governance-lab -c "$1"; }

echo "==> chart pins, resolved images and Kyverno CLI match Chart.yaml and versions.env"
# shellcheck disable=SC2016  # variables expand inside the lab container
lab '
  set -euo pipefail
  source lab/versions.env
  source /etc/chart-versions.env
  for dep in kyverno:KYVERNO policy-reporter:POLICY_REPORTER; do
    name=${dep%%:*} var=${dep#*:}
    for field in version:CHART_VERSION repository:CHART_REPO; do
      want=$(yq -e ".dependencies[] | select(.name == \"$name\") | .${field%%:*}" setup/cluster/Chart.yaml)
      got=${var}_${field#*:}
      [ "${!got}" = "$want" ] \
        || { echo "FAIL: /etc/chart-versions.env has $got=${!got}, Chart.yaml has $want" >&2; exit 1; }
    done
  done
  images=$(setup/cluster/images.sh list)
  echo "$images"
  if grep -qF "\${" <<<"$images"; then
    echo "FAIL: unresolved placeholder in setup/cluster/images.sh list" >&2
    exit 1
  fi
  for want in "nginx-gateway-fabric:$NGF_VERSION" \
              "nginx-gateway-fabric/nginx:$NGF_VERSION" \
              "kyverno:$KYVERNO_VERSION" \
              "readiness-checker:$KYVERNO_VERSION" \
              "policy-reporter:" \
              "policy-reporter-ui:" \
              "policy-reporter/kyverno-plugin:" \
              "llm-d-router-endpoint-picker:$LLMD_ROUTER_VERSION" \
              "llm-d-inference-sim:$INFERENCE_SIM_VERSION" \
              "$CURL_IMAGE"; do
    grep -qF -- "$want" <<<"$images" \
      || { echo "FAIL: missing $want in setup/cluster/images.sh list" >&2; exit 1; }
  done
  # Captured first: with pipefail, `kyverno version | grep -q` fails when grep exits on the first
  # line and the CLI gets SIGPIPE writing the next one.
  cli_version=$(kyverno version)
  grep -qF -- "${KYVERNO_VERSION#v}" <<<"$cli_version" \
    || { echo "FAIL: kyverno CLI does not match $KYVERNO_VERSION: $cli_version" >&2; exit 1; }
'

# Keep these in step with the Makefile's test and lint targets.
echo "==> make test (Kyverno CLI)"
lab 'kyverno test scenarios/ setup/tests/ --require-tests --remove-color'
echo "==> make lint"
lab 'shellcheck -x -P SCRIPTDIR lab/toolbox setup/*.sh setup/*/*.sh scenarios/*.sh scenarios/*/*.sh && yamllint -c .yamllint.yaml .'
echo "==> tools in the lab"
lab 'kubectl version --client && helm version --short && kind version && yq --version && kyverno version | head -3'
echo "ok: lab builds, policy tests and lint pass"
