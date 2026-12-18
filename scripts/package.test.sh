#!/usr/bin/env bash
# Smoke test for package.sh: builds a fixture plugin zip and asserts structure.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Fixture plugin
mkdir -p "$TMP/src/DemoPlugin/Test"
cat > "$TMP/src/DemoPlugin/Plugin.php" <<'PHP'
<?php
PHP
cat > "$TMP/src/DemoPlugin/plugin.json" <<'JSON'
{ "name": "DemoPlugin", "version": "2.3.4" }
JSON
echo "junk" > "$TMP/src/DemoPlugin/Test/foo.php"

OUT="$("$HERE/package.sh" "$TMP/src/DemoPlugin" "$TMP/out")"
[ -f "$TMP/out/DemoPlugin-2.3.4.zip" ] || { echo "FAIL: expected DemoPlugin-2.3.4.zip"; exit 1; }

# Top-level entry must be DemoPlugin/, and Test/ excluded
LIST="$(unzip -Z1 "$TMP/out/DemoPlugin-2.3.4.zip")"
echo "$LIST" | grep -q '^DemoPlugin/Plugin.php$' || { echo "FAIL: missing DemoPlugin/Plugin.php"; exit 1; }
echo "$LIST" | grep -q 'Test/' && { echo "FAIL: Test/ should be excluded"; exit 1; }

# Dev folders are left out only at the plugin root: a nested folder with the same name ships
# (HotDogPress 0.3.0 lost Assets/js/app/tools/ to an unanchored rsync --exclude=tools).
mkdir -p "$TMP/src/NestPlugin/tools" "$TMP/src/NestPlugin/testing" "$TMP/src/NestPlugin/Assets/js/tools" \
  "$TMP/src/NestPlugin/Assets/testing" "$TMP/src/NestPlugin/Model/Test" "$TMP/src/NestPlugin/Assets/docs" "$TMP/src/NestPlugin/docs"
echo '{ "name": "NestPlugin", "version": "1.0.0" }' > "$TMP/src/NestPlugin/plugin.json"
for f in tools/dev.sh testing/dev.sh docs/plan.md Assets/js/tools/x.js Assets/testing/y.js Model/Test/z.php Assets/docs/help.md; do
  echo x > "$TMP/src/NestPlugin/$f"
done
echo x > "$TMP/src/NestPlugin/Assets/.DS_Store"
"$HERE/package.sh" "$TMP/src/NestPlugin" "$TMP/out" > /dev/null
LIST="$(unzip -Z1 "$TMP/out/NestPlugin-1.0.0.zip")"
for f in Assets/js/tools/x.js Assets/testing/y.js Model/Test/z.php Assets/docs/help.md; do
  echo "$LIST" | grep -qx "NestPlugin/$f" || { echo "FAIL: nested $f must ship"; exit 1; }
done
for f in tools/ testing/ docs/ Assets/.DS_Store; do
  echo "$LIST" | grep -q "^NestPlugin/$f" && { echo "FAIL: $f must be left out"; exit 1; }
done

# A symlink in the plugin would make zip store whatever it points at: refuse to build.
mkdir -p "$TMP/src/LinkPlugin"
echo '{ "name": "LinkPlugin", "version": "1.0.0" }' > "$TMP/src/LinkPlugin/plugin.json"
echo outside > "$TMP/outside.txt"
ln -s "$TMP/outside.txt" "$TMP/src/LinkPlugin/link.txt"
if ERR="$("$HERE/package.sh" "$TMP/src/LinkPlugin" "$TMP/out" 2>&1)"; then
  echo "FAIL: a symlinked file must stop the build"; exit 1
fi
echo "$ERR" | grep -q 'symlink' || { echo "FAIL: the error should name the symlink: $ERR"; exit 1; }
[ ! -e "$TMP/out/LinkPlugin-1.0.0.zip" ] || { echo "FAIL: no zip may be written"; exit 1; }

# The name and version come from plugin.json and become paths: unsafe values stop the build before anything is written.
mkdir -p "$TMP/src/Evil"
echo '{ "name": "../../escape", "version": "1.0.0" }' > "$TMP/src/Evil/plugin.json"
if ERR="$("$HERE/package.sh" "$TMP/src/Evil" "$TMP/out2" 2>&1)"; then
  echo "FAIL: a path-like plugin name must stop the build"; exit 1
fi
echo "$ERR" | grep -q 'name' || { echo "FAIL: the error should name the field: $ERR"; exit 1; }
[ ! -e "$TMP/out2" ] || { echo "FAIL: nothing may be written for a refused plugin"; exit 1; }

echo "package.test.sh PASS"
