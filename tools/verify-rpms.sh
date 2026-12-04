#!/bin/bash
# verify-rpms.sh REPO_DIR KEYS_DIR
#
# Every package in REPO_DIR must be signed by a key in KEYS_DIR, checked in a
# throwaway keyring: nothing is added to the machine's own trusted keys.
set -euo pipefail

REPO=$1
KEYS=$2
DB=$(mktemp -d)
trap 'rm -rf "$DB"' EXIT

for k in "$KEYS"/RPM-GPG-KEY-*; do
  rpmkeys --define "_dbpath $DB" --import "$k"
done

# Exactly one "<file>: digests signatures OK" line per package and nothing else,
# so an unsigned package ("digests OK") or an rpmkeys that crashed fails too.
WANT=$(find "$REPO" -maxdepth 1 -name '*.rpm' -printf '%p: digests signatures OK\n' | LC_ALL=C sort)
GOT=$(find "$REPO" -maxdepth 1 -name '*.rpm' -print0 \
  | LC_ALL=C xargs -0 -r rpmkeys --define "_dbpath $DB" --checksig | LC_ALL=C sort) || true
if [ -z "$WANT" ] || [ "$GOT" != "$WANT" ]; then
  echo "Not every package in $REPO is signed by a key in $KEYS:" >&2
  diff <(printf '%s\n' "$WANT") <(printf '%s\n' "$GOT") | sed -n 's/^[<>]/ &/p' >&2 || true
  exit 1
fi
