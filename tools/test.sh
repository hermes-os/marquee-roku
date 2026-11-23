#!/bin/sh
# Runs the rule tests (tests/brs) under the brs interpreter. The heap cap keeps
# a runaway test from taking the machine's memory with it.
set -e
cd "$(dirname "$0")/.."
out=$(node --max-old-space-size=1536 node_modules/.bin/brs components/lib/*.brs tests/brs/*.brs 2>&1 | grep -v "Warning: XML component\|reserved name 'run'" || true)
printf '%s\n' "$out"
printf '%s\n' "$out" | grep -q "^ALL PASSED" || { echo "rule tests failed" >&2; exit 1; }
