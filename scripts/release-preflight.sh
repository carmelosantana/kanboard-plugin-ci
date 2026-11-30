#!/usr/bin/env bash
# release-preflight.sh <PluginDir> [directory-feed] — run before `gh repo create`, the first push or a tag.
#   1. Leak scan of the ship set: the tracked files at HEAD, packaged by package.sh with plugin-release.yml's
#      excludes (release-excludes.sh; docs/ only when the plugin's .github/workflows/release.yml sets
#      ship-docs: true, or with --ship-docs) and unpacked, scanned by leak-scan.php (home paths, keys, tokens, claude.ai artifact links, dotenv files, and
#      any literal in LEAK_DENY_FILE). Untracked and uncommitted files are not what ships, so they are not scanned.
#   2. Dependencies: every requires and recommends min_version is met by the release the ModMenu directory lists
#      (ci-requires.php with CI_REQUIRES_STRICT=1; the feed defaults to the live directory).
# Prints each finding and exits 1 on any; "preflight: <Name> <version> ok" otherwise.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SHIP_DOCS=false
[[ "${1:-}" == --ship-docs ]] && { SHIP_DOCS=true; shift; }
DIR="$(cd "${1:?usage: release-preflight.sh [--ship-docs] <PluginDir> [feed]}" && pwd)"
FEED="${2:-}"
grep -qE '^[[:space:]]*ship-docs:[[:space:]]*true' "$DIR/.github/workflows/release.yml" 2>/dev/null && SHIP_DOCS=true
# The same list as plugin-release.yml (package.sh reads it too): checked here so the dependency is explicit.
[[ -x "$HERE/release-excludes.sh" ]] || { echo "preflight: no release-excludes.sh beside this script" >&2; exit 2; }
read -r NAME VERSION <<< "$("$HERE/plugin-meta.sh" "$DIR")"

STAGE="$(mktemp -d)"; trap 'rm -rf "$STAGE"' EXIT
mkdir "$STAGE/src" "$STAGE/ship"
git -C "$DIR" archive --format=tar HEAD | tar -x -C "$STAGE/src"
[[ -z "$(git -C "$DIR" status --porcelain)" ]] || echo "preflight: note: uncommitted changes are not scanned (the ship set is HEAD)"
zip="$(SHIP_DOCS=$SHIP_DOCS "$HERE/package.sh" "$STAGE/src" "$STAGE/out")"
echo "preflight: ship set as plugin-release.yml builds it (ship-docs=$SHIP_DOCS)"
unzip -q "$zip" -d "$STAGE/ship"

bad=0
php "$HERE/leak-scan.php" "$STAGE/ship" || { echo "preflight: leaks in the ship set (above); remove them, or untrack the files" >&2; bad=1; }
if ! CI_REQUIRES_STRICT=1 php "$HERE/../testing/ci-requires.php" "$DIR/plugin.json" ${FEED:+"$FEED"} > /dev/null; then
  echo "preflight: a requires/recommends min_version has no released version in the directory (above)" >&2; bad=1
fi
[[ $bad -eq 0 ]] && echo "preflight: $NAME $VERSION ok"
exit "$bad"
