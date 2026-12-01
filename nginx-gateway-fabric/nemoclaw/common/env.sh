# shellcheck shell=bash disable=SC2034  # sourced; the scripts that source it use these names
# Sourced by every script here: the cluster, registry, and port names, the keys, and helpers.
DEMO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLUSTER=nemoclaw-ngf
CTX="kind-${CLUSTER}"
NODE="${CLUSTER}-control-plane"
REG_NAME=kind-registry-ngf
REG_PORT=5002
SITE_PORT=8089
K="kubectl --context ${CTX}"
export PATH="/usr/local/bin:/opt/homebrew/bin:$PATH"

# Make the keys on first use. Scripts read them from these files and never print them.
mkdir -p "$DEMO/secrets"
for k in model-key upload-key; do
  [ -s "$DEMO/secrets/$k" ] || (umask 077; openssl rand -hex 24 > "$DEMO/secrets/$k")
done

# The recap sandbox pod, once NemoClaw has created it.
sandbox_pod() { $K -n nemoclaw get pods -o name 2>/dev/null | grep -- '--recap$' | head -1 | cut -d/ -f2; }
