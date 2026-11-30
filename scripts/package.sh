#!/usr/bin/env bash
# package.sh <PluginDir> <OutDir>
# Build a Kanboard-plugin release zip whose single top-level folder is the
# plugin.json name, leaving out what plugin-release.yml leaves out (release-excludes.sh;
# SHIP_DOCS=true keeps docs/). Prints the artifact path.
set -euo pipefail

SRC="${1:?usage: package.sh <PluginDir> <OutDir>}"
OUT="${2:?usage: package.sh <PluginDir> <OutDir>}"

# The name and version become paths, so plugin-meta.sh validates both (and exits non-zero on anything unsafe).
META="$("$(dirname "$0")/plugin-meta.sh" "$SRC")"
read -r NAME VERSION <<< "$META"

# zip follows symlinks, so one would put whatever it points at into the release: refuse.
LINKS="$(cd "$SRC" && find . -path ./.git -prune -o -type l -print)"
[ -z "$LINKS" ] || { echo "ERROR: symlinks in $NAME would be followed into the zip:" >&2; echo "$LINKS" >&2; exit 1; }

mkdir -p "$OUT"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

# Copy the plugin under a top-level folder = plugin name, excluding dev paths.
mapfile -t EXCLUDES < <("$(dirname "$0")/release-excludes.sh" $([ "${SHIP_DOCS:-}" = true ] && echo --ship-docs))
rsync -a "${EXCLUDES[@]/#/--exclude=}" "$SRC/" "$STAGE/$NAME/"

ARTIFACT="$OUT/${NAME}-${VERSION}.zip"
rm -f "$ARTIFACT"
( cd "$STAGE" && zip -q -r "$ARTIFACT" "$NAME" )

echo "$ARTIFACT"
