#!/usr/bin/env bash
# Pulls every demo image (from setup/cluster/images.txt plus the chart images resolved from
# setup/cluster/Chart.yaml into /etc/chart-images.txt at lab build time) into the lab's Docker
# daemon and loads it into the kind cluster's nodes.
#
# The cluster never pulls images itself, so once they're pulled the demo needs no network: every
# manifest and chart uses imagePullPolicy: Never.
#
#   setup/cluster/images.sh pull    pull only (do this while on a network that works)
#   setup/cluster/images.sh load    load already-pulled images into the cluster (no network needed)
#   setup/cluster/images.sh list    print the resolved list of images (no Docker needed)
#   setup/cluster/images.sh         pull and load
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=../../lab/versions.env
source lab/versions.env
# shellcheck disable=SC1091  # generated in lab/Dockerfile from setup/cluster/Chart.yaml
source /etc/chart-versions.env

mode=${1:-all}

# Expand ${VAR} placeholders from lab/versions.env and /etc/chart-versions.env; fail on unset vars.
expand_image() {
  local line=$1 var
  while [[ $line =~ \$\{([A-Z_][A-Z0-9_]*)\} ]]; do
    var=${BASH_REMATCH[1]}
    if [ -z "${!var:-}" ]; then
      echo "setup/cluster/images.txt: unset variable \${$var}" >&2
      exit 1
    fi
    line=${line//\$\{$var\}/${!var}}
  done
  printf '%s\n' "$line"
}

[ -s /etc/chart-images.txt ] || { echo "missing /etc/chart-images.txt (rebuild the lab image)" >&2; exit 1; }

IMAGES=()
while IFS= read -r line; do
  IMAGES+=("$(expand_image "$line")")
done < <(grep -vE '^\s*(#|$)' setup/cluster/images.txt)
while IFS= read -r line; do
  IMAGES+=("$line")
done < <(grep -vE '^\s*(#|$)' /etc/chart-images.txt)
mapfile -t IMAGES < <(printf '%s\n' "${IMAGES[@]}" | awk '!seen[$0]++')

if [ "$mode" = list ]; then
  printf '%s\n' "${IMAGES[@]}"
  exit 0
fi

# Pull for the node architecture, not whatever Docker defaults to (matters on Apple silicon with
# Rosetta, or amd64 hosts with QEMU configured).
case "$(docker info --format '{{.Architecture}}')" in
  aarch64|arm64) PLATFORM=linux/arm64 ;;
  *) PLATFORM=linux/amd64 ;;
esac

pull() {
  local img
  for img in "${IMAGES[@]}"; do
    if docker image inspect "$img" >/dev/null 2>&1; then
      printf '  have  %s\n' "$img"
    else
      printf '  pull  %s\n' "$img"
      docker pull -q --platform "$PLATFORM" "$img" >/dev/null
    fi
  done
}

load() {
  kind get clusters 2>/dev/null | grep -qx "$CLUSTER_NAME" \
    || { echo "kind cluster $CLUSTER_NAME doesn't exist yet" >&2; exit 1; }
  local img missing=0
  for img in "${IMAGES[@]}"; do
    docker image inspect "$img" >/dev/null 2>&1 || { echo "  missing on host: $img" >&2; missing=1; }
  done
  [ "$missing" = 0 ] || { echo "run: setup/cluster/images.sh pull" >&2; exit 1; }
  echo "  loading ${#IMAGES[@]} images into kind/$CLUSTER_NAME (one archive, all nodes)"
  # One `docker save` for all images is much faster than one `kind load` per image.
  local dir archive
  dir=$(mktemp -d "${TMPDIR:-/tmp}/igd-images.XXXXXX")   # portable across GNU and BSD/macOS mktemp
  archive="$dir/images.tar"
  # With Docker Desktop's containerd image store, `docker save` exports each image's full
  # multi-platform index while only $PLATFORM was pulled, and kind's import fails on the missing
  # content ("content digest ... not found"). Save just the node's platform when docker supports it.
  local save_args=()
  docker save --help 2>/dev/null | grep -q -- '--platform' && save_args=(--platform "$PLATFORM")
  docker save "${save_args[@]}" -o "$archive" "${IMAGES[@]}"
  kind load image-archive "$archive" --name "$CLUSTER_NAME"
  rm -rf "$dir"
}

case $mode in
  pull) pull ;;
  load) load ;;
  all) pull; load ;;
  *) echo "usage: $0 [pull|load|list]" >&2; exit 2 ;;
esac
