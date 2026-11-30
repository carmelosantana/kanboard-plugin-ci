#!/usr/bin/env bash
# release-excludes.sh [--ship-docs] — the paths a suite plugin's release zip leaves out, one per line (rsync
# --exclude patterns). The single list behind plugin-release.yml, package.sh and release-preflight.sh, so the
# preflight scans exactly what ships. docs/ is left out unless the plugin's release.yml sets ship-docs.
set -euo pipefail
printf '%s\n' .git .github Test testing tools prototype research_notes local .claude .superpowers .DS_Store .gitignore
[[ "${1:-}" == --ship-docs ]] || echo docs
