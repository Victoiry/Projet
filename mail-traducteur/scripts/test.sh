#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
for script in "$ROOT"/scripts/*.sh; do bash -n "$script"; done
node --check "$ROOT/Resources/mailtrad-core.js"
node --test "$ROOT/tests/core.test.js"
python3 "$ROOT/tests/project_test.py"
