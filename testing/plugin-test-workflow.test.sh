#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORKFLOW="$ROOT/.github/workflows/plugin-test.yml"

python3 - "$WORKFLOW" <<'PY'
from pathlib import Path
import sys

workflow = Path(sys.argv[1]).read_text()

required = {
    "matrix strategy": "strategy:",
    "PHP version matrix": "php-version: ['8.5', '8.6']",
    "caller-compatible baseline": "php-version: ${{ inputs.php-version }}",
    "matrix-selected setup": "php-version: ${{ matrix.php-version }}",
    "Node runtime setup": "uses: actions/setup-node@949feb2413d6458794dcd2491c4babbbce0c15c1 # v7.1.0",
    "Node 22.18+ runtime": "node-version: '22.18'",
    "current Kanboard baseline": "default: 'v1.2.58'",
    "PHPUnit 11 compatibility runner": "tools: composer, phpunit:11.5.58",
    "selected PHPUnit binary": "PHPUNIT_BIN: phpunit",
}

missing = [name for name, text in required.items() if text not in workflow]
if missing:
    raise SystemExit("plugin-test workflow missing: " + ", ".join(missing))

print("plugin-test-workflow.test.sh PASS")
PY
