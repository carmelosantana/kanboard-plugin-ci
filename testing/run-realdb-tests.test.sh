#!/usr/bin/env bash
# Tests for run-realdb-tests.sh's commit pinning, with a stub `docker` on PATH (no containers start): given a commit,
# the suite container must see a git archive of that commit, not the live worktree, and the run must print the SHA.
#
# Usage: testing/run-realdb-tests.test.sh
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
RUNNER="$HERE/run-realdb-tests.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fails=0
pass() { echo "ok   - $1"; }
fail() { echo "FAIL - $1"; echo "$2" | sed 's/^/       /'; fails=$((fails + 1)); }

# Stub docker: the engine is 28, every call succeeds, and the suite run (`run --rm`) records what the plugin mount
# holds: its marker.txt and whether a .git is present.
mkdir -p "$TMP/bin"
cat > "$TMP/bin/docker" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  version) echo 28.0.0 ;;
  build) cat > /dev/null ;;
  run)
    if [[ " $* " == *" --rm "* ]]; then
      prev=
      for a in "$@"; do
        if [[ "$prev" == -v && "$a" == *"/RdbFixture:ro" ]]; then
          src="${a%%:*}"
          { echo "marker=$(cat "$src/marker.txt")"; [[ -e "$src/.git" ]] && echo git=yes || echo git=no; } > "$STUB_LOG"
        fi
        prev="$a"
      done
    fi ;;
esac
exit 0
STUB
chmod +x "$TMP/bin/docker"

ROOT="$TMP/root"
KB="$TMP/kb"
mkdir -p "$ROOT/RdbFixture" "$KB/tests" "$KB/plugins"
git -C "$ROOT/RdbFixture" init -q
echo '{ "name": "RdbFixture", "version": "1.0.0" }' > "$ROOT/RdbFixture/plugin.json"
echo committed > "$ROOT/RdbFixture/marker.txt"
git -C "$ROOT/RdbFixture" add -A
git -C "$ROOT/RdbFixture" -c user.name=t -c user.email=t@example.invalid commit -qm fixture
sha="$(git -C "$ROOT/RdbFixture" rev-parse HEAD)"
echo dirty > "$ROOT/RdbFixture/marker.txt"   # an agent mid-edit

run() { : > "$TMP/log"; PATH="$TMP/bin:$PATH" STUB_LOG="$TMP/log" PLUGINS_ROOT="$ROOT" KB_SRC="$KB" KB_IMAGE=stub "$RUNNER" "$@" 2>&1; }

# 1. A commit (short form) is archived: the container sees the committed file, no .git, and the full SHA is printed.
out="$(run RdbFixture mariadb "${sha:0:8}")"; rc=$?
if [[ $rc -eq 0 ]] && grep -q "marker=committed" "$TMP/log" && grep -q "git=no" "$TMP/log" && grep -q "commit $sha" <<<"$out"; then
  pass "a commit runs from a git archive and prints its SHA"
else
  fail "a commit runs from a git archive and prints its SHA (rc=$rc)" "$out
$(cat "$TMP/log")"
fi

# 2. No commit: the live worktree, labelled as unpinned with its HEAD and dirty state.
out="$(run RdbFixture postgres)"; rc=$?
if [[ $rc -eq 0 ]] && grep -q "marker=dirty" "$TMP/log" && grep -q "worktree (unpinned, HEAD $sha, dirty)" <<<"$out"; then
  pass "no commit runs the worktree and says so"
else
  fail "no commit runs the worktree and says so (rc=$rc)" "$out
$(cat "$TMP/log")"
fi

# 3. An unknown commit stops before any container work.
out="$(run RdbFixture mariadb deadbeefdeadbeef)"; rc=$?
if [[ $rc -eq 1 ]] && grep -q "not a commit" <<<"$out" && [[ ! -s "$TMP/log" ]]; then
  pass "an unknown commit exits 1"
else
  fail "an unknown commit exits 1 (rc=$rc)" "$out"
fi

[[ $fails -eq 0 ]] && echo "all passed" || { echo "$fails failed"; exit 1; }
