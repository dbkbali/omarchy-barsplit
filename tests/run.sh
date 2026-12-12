#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "==> 1. Running Model.js unit tests"
node --test "$ROOT/tests/model.test.mjs"

echo "==> 2. Validating Omarchy plugin manifest"
omarchy plugin validate "$ROOT"

echo "==> 3. Running offscreen Omarchy bar widget check"
omarchy agent look plugin "$ROOT"

echo "==> All BarSplit checks passed!"
