#!/bin/bash
# Review A13: after deleting or hiding a selected row that is not the first,
# the list selects its first row again (the inspector stayed empty).
set -u
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
base="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}"; mkdir -p "$base"
out="$(mktemp -d "$base/SelectionSeed.XXXXXX")"
swiftc -o "$out/test" "$app/Models/CatalogListSelection.swift" "$here/main.swift" 2>&1 | grep -v "warning:" || true
[ -x "$out/test" ] || { echo "FAIL: build"; exit 1; }
"$out/test"
