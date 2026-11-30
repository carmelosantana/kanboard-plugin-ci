#!/usr/bin/env bash
# Tests for check-shared-fixtures.sh: a plugin's copy of a shared fixture must match the canonical one byte for byte.
# Usage: testing/check-shared-fixtures.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
CHECK="$HERE/check-shared-fixtures.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
fails=0
expect() {  # <want-rc> <name> <plugin-dir> [grep]
  out="$("$CHECK" "$3" 2>&1)"; rc=$?
  if [[ $rc -eq $1 && ( -z "${4:-}" || "$out" == *"$4"* ) ]]; then echo "ok   - $2"; else echo "FAIL - $2 (rc=$rc)"; echo "$out" | sed 's/^/       /'; fails=$((fails + 1)); fi
}
mkdir -p "$TMP/none" "$TMP/same/Test/fixtures" "$TMP/drift/Test/fixtures"
cp "$HERE/fixtures/ipv4-in-ipv6-vectors.json" "$TMP/same/Test/fixtures/"
sed 's/127.0.0.1/127.0.0.2/' "$HERE/fixtures/ipv4-in-ipv6-vectors.json" > "$TMP/drift/Test/fixtures/ipv4-in-ipv6-vectors.json"
expect 0 "a plugin with no shared fixture passes" "$TMP/none"
expect 0 "a byte-identical copy passes" "$TMP/same" "ipv4-in-ipv6-vectors.json matches"
expect 1 "a drifted copy fails and names the file" "$TMP/drift" "Test/fixtures/ipv4-in-ipv6-vectors.json differs"
[[ $fails -eq 0 ]] && echo "all passed" || { echo "$fails failed"; exit 1; }
