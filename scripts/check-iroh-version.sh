#!/usr/bin/env bash
# Usage: scripts/check-iroh-version.sh
#
# Checks that compose.yaml runs the iroh-relay version in Cargo.lock on devlanes' main
# (README, "Update the relay").
set -euo pipefail

LOCKFILE=https://raw.githubusercontent.com/devlanes-run/devlanes/main/Cargo.lock

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

cd "$(dirname "$0")/.."

lock=$(curl -fsSL --retry 3 "$LOCKFILE")
# One version only: a second iroh-relay in the lock would leave the answer ambiguous.
devlanes=$(awk '$0 == "name = \"iroh-relay\"" { getline; print }' <<<"$lock" | sed -n 's/^version = "\(.*\)"$/\1/p' | sort -u)
[ -n "$devlanes" ] || die "no iroh-relay in $LOCKFILE"
[ "$(wc -l <<<"$devlanes")" -eq 1 ] || die "$LOCKFILE has several iroh-relay versions: $(paste -sd' ' <<<"$devlanes")"

images=$(sed -n 's|^ *image: n0computer/iroh-relay:v\([^@]*\)@.*|\1|p' compose.yaml | sort -u)
[ -n "$images" ] || die "compose.yaml has no n0computer/iroh-relay:vX.Y.Z@sha256:... image"
[ "$(wc -l <<<"$images")" -eq 1 ] || die "compose.yaml runs several versions: $(paste -sd' ' <<<"$images")"

[ "$images" = "$devlanes" ] || die "compose.yaml runs iroh-relay $images, devlanes pins $devlanes; see README, \"Update the relay\""
printf 'compose.yaml and devlanes both use iroh-relay %s\n' "$devlanes"
