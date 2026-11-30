#!/usr/bin/env bash
# check-shared-fixtures.sh <plugin-dir> — a plugin's Test/fixtures/<name> copy of a shared fixture in this repo's
# testing/fixtures/ (such as ipv4-in-ipv6-vectors.json, used by URL-guard tests) must match it byte for byte.
# Plugins vendor the file so their suites run standalone; this catches a stale copy. Exit 1 on drift.
# Refresh a copy: cp <harness>/testing/fixtures/<name> <plugin>/Test/fixtures/
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
dir="${1:?usage: check-shared-fixtures.sh <plugin-dir>}"
bad=0
for canon in "$HERE"/fixtures/*.json; do
  name="$(basename "$canon")"
  copy="$dir/Test/fixtures/$name"
  [[ -e "$copy" ]] || continue
  if cmp -s "$canon" "$copy"; then
    echo "shared fixture: $name matches"
  else
    echo "shared fixture: Test/fixtures/$name differs from kanboard-plugin-ci testing/fixtures/$name; copy it again" >&2
    bad=1
  fi
done
exit "$bad"
