#!/bin/bash
# The catalog list's sort (18 Dec): four fields, two directions with words that
# follow the field, stable ties (Recently Updated newest first, then Name A to
# Z), unknown dates and star counts last, and the one-time move of the old setting.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
out="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}/CatalogSort"
mkdir -p "$out"
rm -f "$out/test"
swiftc -o "$out/test" "$app/Models/CatalogSort.swift" "$here/main.swift" || { echo "FAIL: build"; exit 1; }
"$out/test"
