#!/usr/bin/env bash
# Runs `vela def test` for every addon that has definition tests (files named *_test.cue).
# Usage: hack/addon-def-test/run.sh [path to the vela CLI]. Needs a CLI that has `vela def test` (v1.12 or later).
set -euo pipefail

VELA="${1:-vela}"
cd "$(dirname "$0")/../.."

# An addon is the folder directly under addons/ or experimental/addons/.
addons="$(find addons experimental/addons -name '*_test.cue' |
	awk -F/ '{ if ($1 == "addons") print $1 "/" $2; else print $1 "/" $2 "/" $3 }' | sort -u)"

if [ -z "$addons" ]; then
	echo "No addon has definition tests."
	exit 0
fi

failed=0
for addon in $addons; do
	echo "== $addon"
	if ! "$VELA" def test "$addon"; then
		failed=1
	fi
done
exit "$failed"
