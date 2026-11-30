#!/usr/bin/env bash
# Tests for release-preflight.sh: the ship set (tracked files at HEAD, packaged as package.sh does) is leak-scanned,
# and every requires/recommends min_version must be met by the release the directory feed lists.
# Usage: scripts/release-preflight.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PRE="$HERE/release-preflight.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fails=0
expect() {  # <want-rc> <name> <grep-or-empty> [env...]
  local want=$1 name=$2 pat=$3; shift 3
  out="$(env "$@" "$PRE" "$T/Demo" "$T/feed.json" 2>&1)"; rc=$?
  if [[ $rc -eq $want && ( -z "$pat" || "$out" == *"$pat"* ) ]]; then echo "ok   - $name"; else echo "FAIL - $name (rc=$rc)"; echo "$out" | sed 's/^/       /'; fails=$((fails + 1)); fi
}
g() { git -C "$T/Demo" "$@" >/dev/null 2>&1; }
commit() { g add -A; g -c user.name=t -c user.email=t@example.invalid commit -qm "$1"; }

cat > "$T/feed.json" <<'JSON'
[ { "name": "Base", "homepage": "https://github.com/acme/base", "download": "https://github.com/acme/base/releases/download/v1.2.0/Base-1.2.0.zip" } ]
JSON
mkdir -p "$T/Demo/Test"
g init -q
printf '<?php\nnamespace Kanboard\\Plugin\\Demo;\n' > "$T/Demo/Plugin.php"
echo '{ "name": "Demo", "version": "1.0.0", "requires": [ { "plugin": "Base", "min_version": "1.1.0" } ] }' > "$T/Demo/plugin.json"
echo 'fixture path /home/alice/kb' > "$T/Demo/Test/FixtureTest.php"   # Test/ never ships
commit base

expect 0 "a clean ship set with released dependencies passes" "preflight: Demo 1.0.0 ok"

echo 'see /home/alice/notes.md' > "$T/Demo/scratch.md"   # untracked: not in the ship set
expect 0 "untracked files are not scanned" ""

echo 'see /home/alice/notes.md' > "$T/Demo/NOTES.md"; commit notes
expect 1 "a tracked home path fails and names the file" "Demo/NOTES.md:1: home path: /home/alice/"
g rm -q NOTES.md; commit rm

# Each remaining rule, on a fixture built at run time (so this file holds no token-shaped string).
fake_tok="ghp_$(printf 'x%.0s' {1..36})"
for case in "token|tok.txt|key $fake_tok|token: ghp_xx…" "artifact link|art.md|https://claude.ai/code/artifact/abc-123|artifact link" \
            "private key|key.pem|-----BEGIN OPENSSH PRIVATE KEY-----|private key" "dotenv|config/prod.env|A=1|dotenv file"; do
  IFS='|' read -r rule file body want <<< "$case"
  mkdir -p "$T/Demo/$(dirname "$file")"; echo "$body" > "$T/Demo/$file"; commit "$rule"
  expect 1 "$rule fails" "$want"
  g rm -q "$file"; commit "rm $rule"
done

echo 'host plex-box.example' > "$T/Demo/README.md"; commit readme
printf '# my LAN\nplex-box.example\n' > "$T/deny.txt"
expect 1 "a literal from LEAK_DENY_FILE fails" "denied literal: plex-box.example" LEAK_DENY_FILE="$T/deny.txt"

echo '{ "name": "Demo", "version": "1.0.0", "recommends": [ { "plugin": "Base", "min_version": "1.3.0" } ] }' > "$T/Demo/plugin.json"; commit rec
expect 1 "a recommends min_version above the listed release fails" "older than min_version 1.3.0"

echo '{ "name": "Demo", "version": "1.0.0", "requires": [ { "plugin": "Missing" } ] }' > "$T/Demo/plugin.json"; commit req
expect 1 "an unlisted requires fails" "Missing: not listed"

[[ $fails -eq 0 ]] && echo "all passed" || { echo "$fails failed"; exit 1; }
