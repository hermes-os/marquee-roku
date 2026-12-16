#!/bin/sh
# The repository gate (see README, "Gate"). Exits non-zero on any failure.
#
#   1. Every BrightScript file compiles and lints clean (brighterscript + bslint),
#      the channel, the test driver and the rule tests alike.
#   2. pytest runs the channel's own BrightScript under brs-cli: the rule tests
#      (tests/brs/rules, test_rules.py), the catalog tests against real
#      minidlna servers, and the packaged channel end to end. They multicast
#      SSDP and run media servers, so they run in a private user+network
#      namespace: nothing reaches or is announced on the real network.
#
# Needs: node/npm, python3 + pytest, minidlna, ffmpeg, iproute2, util-linux.
# Extra arguments go to pytest (e.g. -k paging).
set -eu
cd "$(dirname "$0")/.."
[ -x node_modules/.bin/bsc ] && [ -x node_modules/.bin/brs-cli ] || npm ci --no-audit --no-fund
for project in bsconfig.json tests/bsconfig.json tests/art.bsconfig.json tests/rules.bsconfig.json; do
    # bsc fails on errors only; a clean gate has no warnings either
    out=$(npx --no-install bsc --project "$project" 2>&1) || { echo "$out"; exit 1; }
    if echo "$out" | grep -qE ' - (error|warning) '; then echo "$out"; exit 1; fi
    echo "bsc $project: clean"
done
exec unshare --map-root-user --net python3 -m pytest -q tests "$@"
