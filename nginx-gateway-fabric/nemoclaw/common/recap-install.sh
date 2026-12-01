#!/usr/bin/env bash
# Copy the recap toolkit, and the upload key the recap scripts send, into the sandbox. Run
# after every `nemoclaw apply` that replaces the sandbox: a new one starts with an empty
# /sandbox.
set -euo pipefail
source "$(dirname "$0")/env.sh"
pod="$(sandbox_pod)"; [ -n "$pod" ] || { echo "no recap sandbox pod" >&2; exit 1; }
COPYFILE_DISABLE=1 tar --no-xattrs -C "$DEMO/recap" -cf - . \
  | $K -n nemoclaw exec -i "$pod" -c agent -- sh -c 'mkdir -p /sandbox/recap && tar -C /sandbox/recap -xf -'
# The upload key is the one secret the recap scripts hold directly.
$K -n nemoclaw exec -i "$pod" -c agent -- sh -c 'umask 077 && cat > /sandbox/recap/upload-key' < "$DEMO/secrets/upload-key"
echo "recap toolkit installed in $pod"
