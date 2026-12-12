#!/bin/bash
# The search panel's recent searches: newest first, no repeats, at most 8,
# Clear forgets them; stored in this Mac's preferences only.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
out="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}/RecentSearches"
mkdir -p "$out"
rm -f "$out/test"
swiftc -o "$out/test" "$app/Services/RecentSearches.swift" "$here/main.swift" 2>&1 | grep -v "warning:" || true
[ -x "$out/test" ] || { echo "FAIL: build"; exit 1; }
"$out/test"
