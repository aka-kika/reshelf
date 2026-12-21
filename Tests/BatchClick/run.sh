#!/bin/bash
# The table's selection, split into the batch and the inspector's row.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
out="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}/BatchClick"
mkdir -p "$out"
swiftc -o "$out/test" \
    "$app/Models/ProjectStatus.swift" \
    "$here/main.swift" || { echo "FAIL: build"; exit 1; }
"$out/test"
