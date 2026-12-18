#!/usr/bin/env bash
# Tests for run-realdb-tests.sh with a fake `docker` on PATH that logs every call, so no daemon is needed.
# Checks the sandbox-friendly behaviour: images are built only when missing (or changed, or REALDB_REBUILD=1),
# and cleanup stops --rm containers instead of calling `docker rm`.
#
# Usage: testing/run-realdb-tests.test.sh
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fails=0
pass() { echo "ok   - $1"; }
fail() { echo "FAIL - $1"; echo "$2" | sed 's/^/       /'; fails=$((fails + 1)); }

# A private harness copy, so the Dockerfile can be changed without touching the real one.
H="$TMP/harness"
mkdir -p "$H/testing" "$TMP/root/RdbFixture" "$TMP/kb/tests" "$TMP/kb/plugins" "$TMP/bin"
cp "$HERE/run-realdb-tests.sh" "$HERE/Dockerfile.sodium" "$H/testing/"
echo '{ "name": "RdbFixture", "version": "1.0.0" }' > "$TMP/root/RdbFixture/plugin.json"

# The fake docker: logs argv to $DOCKER_LOG; images "exist" once built (listed in $DOCKER_IMAGES).
cat > "$TMP/bin/docker" <<'FAKE'
#!/usr/bin/env bash
echo "docker $*" >> "$DOCKER_LOG"
case "$1" in
  version) echo 29.0.0 ;;
  image)
    [[ "$2" == inspect ]] || exit 0
    img="${*: -1}"
    grep -qxF "$img" "$DOCKER_IMAGES" 2>/dev/null || exit 1
    [[ "$*" == *--format* || "$*" == *-f\ * ]] && echo "sha256:fake-$img"
    exit 0 ;;
  build)
    cat >> "$DOCKER_LOG.recipes"
    while [[ $# -gt 0 ]]; do [[ "$1" == -t ]] && { echo "$2" >> "$DOCKER_IMAGES"; shift; }; shift; done ;;
esac
exit 0
FAKE
chmod +x "$TMP/bin/docker"

# run_once <log>: one run with a fresh log; extra env before the call.
run_once() {
  : > "$TMP/$1"
  DOCKER_LOG="$TMP/$1" DOCKER_IMAGES="$TMP/images" PATH="$TMP/bin:$PATH" \
    PLUGINS_ROOT="$TMP/root" KB_SRC="$TMP/kb" "${@:2}" "$H/testing/run-realdb-tests.sh" RdbFixture mariadb > "$TMP/$1.out" 2>&1
}
builds() { grep -c '^docker build' "$TMP/$1"; }

# 1. A first run with no images builds both.
run_once first.log env
n="$(builds first.log)"
[[ "$n" == 2 ]] && pass "first run builds both images" || fail "first run builds both images" "builds: $n; $(cat "$TMP/first.log" "$TMP/first.log.out")"

# 2. A second run finds both images and builds nothing (a cache-hit build still writes ~/.docker/buildx).
run_once second.log env
n="$(builds second.log)"
[[ "$n" == 0 ]] && pass "second run issues no docker build" || fail "second run issues no docker build" "$(cat "$TMP/second.log")"

# 3. REALDB_REBUILD=1 forces both builds.
run_once rebuild.log env REALDB_REBUILD=1
n="$(builds rebuild.log)"
[[ "$n" == 2 ]] && pass "REALDB_REBUILD=1 rebuilds both images" || fail "REALDB_REBUILD=1 rebuilds both images" "$(cat "$TMP/rebuild.log")"

# 4. A changed Dockerfile.sodium gets a new tag, so both images are rebuilt without REALDB_REBUILD.
echo '# changed' >> "$H/testing/Dockerfile.sodium"
run_once changed.log env
n="$(builds changed.log)"
[[ "$n" == 2 ]] && pass "a changed Dockerfile.sodium rebuilds" || fail "a changed Dockerfile.sodium rebuilds" "$(cat "$TMP/changed.log")"

# 5. Every recipe sent to docker build takes its Alpine PHP prefix from the image's own PHP: a hardcoded php84
#    installs packages the base's PHP 8.5 never loads (no tokenizer for PHPUnit, no sodium for Vault).
recipes="$(cat "$TMP"/first.log.recipes)"
if grep -qE 'php8[0-9]' <<<"$recipes"; then
  fail "no build recipe hardcodes a PHP version" "$(grep -nE 'php8[0-9]' <<<"$recipes")"
else
  pass "no build recipe hardcodes a PHP version"
fi
grep -q 'sodium' <<<"$recipes" && grep -q 'tokenizer' <<<"$recipes" \
  && pass "the recipes install sodium and tokenizer" || fail "the recipes install sodium and tokenizer" "$recipes"

# 6. Cleanup never calls docker rm; both containers run with --rm and are stopped; the network is removed.
all="$(cat "$TMP"/*.log)"
if grep -qE '^docker (rm|container rm|container remove)( |$)' <<<"$all"; then
  fail "cleanup issues no docker rm" "$(grep -E '^docker (container )?r' <<<"$all")"
else
  pass "cleanup issues no docker rm"
fi
runs="$(grep '^docker run' "$TMP/second.log")"
if [[ "$(grep -c -- ' --rm ' <<<"$runs")" == 2 ]]; then
  pass "db and php containers run with --rm"
else
  fail "db and php containers run with --rm" "$runs"
fi
if grep -qE '^docker stop .*realdb-.*-php .*realdb-.*-db' "$TMP/second.log" \
   && grep -qE '^docker network rm realdb-.*-net' "$TMP/second.log"; then
  pass "cleanup stops both containers and removes the network"
else
  fail "cleanup stops both containers and removes the network" "$(cat "$TMP/second.log")"
fi

[[ "$fails" == 0 ]] && echo "all passed" || { echo "$fails failed"; exit 1; }
