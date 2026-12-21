#!/bin/bash
# The repo table's columns: order, hidden ones, Name always shown.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
out="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}/ListColumns"
mkdir -p "$out"
swiftc -o "$out/test" \
    "$app/Models/ProjectStatus.swift" \
    "$app/Models/ListColumns.swift" \
    "$here/main.swift" || { echo "FAIL: build"; exit 1; }
"$out/test"
