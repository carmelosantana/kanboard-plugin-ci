#!/usr/bin/env bash
# release-excludes.sh [--ship-docs] — the paths a suite plugin's release zip leaves out, one per line (rsync
# --exclude patterns). The single list behind plugin-release.yml, package.sh and release-preflight.sh, so the
# preflight scans exactly what ships. docs/ is left out unless the plugin's release.yml sets ship-docs.
#
# Dev folders are anchored to the plugin root with a leading /: rsync drops an unanchored name at any depth,
# which once cut Assets/js/app/tools/ out of HotDogPress 0.3.0. Repo metadata (.git, .gitignore, .DS_Store)
# stays unanchored, so it is left out wherever it sits.
set -euo pipefail
printf '%s\n' .git /.github /Test /testing /tools /prototype /research_notes /local /.claude /.superpowers .DS_Store .gitignore
[[ "${1:-}" == --ship-docs ]] || echo /docs
