#!/bin/sh
# Tests recap-site's deployer (k8s/recap-site.yaml) on crafted uploads, in an alpine
# container: tests/ci.sh runs it, with the deployer script extracted to /deploy.sh.
# It sources the script's functions, without its poll loop, and runs uploads through them
# the way the loop does.
set -eu
export DATA=/data MAX_KB=100 MAX_FILES=5
sed '/^mkdir -p "\$INBOX"/,$d' /deploy.sh > /tmp/lib.sh
# shellcheck disable=SC1091  # extracted from the ConfigMap at run time
. /tmp/lib.sh
mkdir -p "$INBOX" "$SITE_ROOT/releases"
failures=0
check() {  # check <what> <wanted> <got>
  if [ "$3" = "$2" ]; then echo "ok: $1 ($3)"; else echo "FAIL: $1: wanted $2, got $3"; failures=$((failures + 1)); fi
}
run() {
  upload="$1"; name="$(basename "$upload")"; work="$(mktemp -d /tmp/build.XXXXXX)"
  if reason=$(check_listing "$upload"); then
    if tar -xzf "$upload" -C "$work" 2>/tmp/tar.err; then
      if reason=$(validate "$work"); then publish "$work" "$name"; else reject "$reason" "$name"; fi
    else reject "extract failed" "$name"; fi
  else reject "$reason" "$name"; fi
  rm -rf "$work"
}
site() { d=$(mktemp -d); printf '%s' "$2" > "$d/index.html"; tar -czf "$1" -C "$d" .; rm -rf "$d"; }
releases() { find "$SITE_ROOT/releases" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' '; }

# A small archive that expands past MAX_KB is rejected from its listing, before extraction.
d=$(mktemp -d); echo hi > "$d/index.html"; head -c 5000000 /dev/zero > "$d/big.bin"
tar -czf /tmp/big.tar.gz -C "$d" .; rm -rf "$d"
run /tmp/big.tar.gz
check "archive that expands past MAX_KB is rejected" "0" "$(releases)"
if grep -q 'big.tar.gz: build too large' "$SITE_ROOT/rejected.log"; then echo "ok: rejected before extraction, by size"
else echo "FAIL: big.tar.gz wasn't rejected for its size"; failures=$((failures + 1)); fi

# Too many files, from the listing too.
d=$(mktemp -d); echo hi > "$d/index.html"; for i in 1 2 3 4 5 6; do echo "$i" > "$d/f$i"; done
tar -czf /tmp/many.tar.gz -C "$d" .; rm -rf "$d"
run /tmp/many.tar.gz
if grep -q 'many.tar.gz: too many files' "$SITE_ROOT/rejected.log"; then echo "ok: too many files is rejected"
else echo "FAIL: many.tar.gz wasn't rejected for its file count"; failures=$((failures + 1)); fi

# Two different uploads in the same second get a release each, and the second goes live.
site /tmp/recap-20261201T070000Z.tar.gz "first"; site /tmp/recap-20261201T070001Z.tar.gz "second"
run /tmp/recap-20261201T070000Z.tar.gz; run /tmp/recap-20261201T070001Z.tar.gz
check "two uploads in one second make two releases" "2" "$(releases)"
check "the second upload is live" "second" "$(cat "$SITE_ROOT/current/index.html")"
check "no build nested in another release" "0" "$(find "$SITE_ROOT/releases" -mindepth 2 -type d | wc -l | tr -d ' ')"

# An unchanged upload still records itself in build.txt, which recover.sh reads.
site /tmp/recap-20261202T070000Z.tar.gz "second"
run /tmp/recap-20261202T070000Z.tar.gz
check "unchanged upload is recorded" "recap-20261202T070000Z.tar.gz" "$(sed -n 's/^upload: //p' "$SITE_ROOT/current/build.txt")"
check "unchanged upload makes no new release" "2" "$(releases)"

[ "$failures" -eq 0 ] || { echo "$failures deployer check(s) failed"; exit 1; }
echo "ok: deployer"
