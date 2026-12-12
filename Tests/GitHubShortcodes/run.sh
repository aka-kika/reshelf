#!/bin/bash
# GitHub emoji shortcodes leave repo descriptions; times, links and
# words with colons stay.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
out="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}/GitHubShortcodes"
mkdir -p "$out"
rm -f "$out/test"
swiftc -o "$out/test" "$app/Services/Ingestion/GitHubText.swift" "$here/main.swift" 2>&1 | grep -v "warning:" || true
[ -x "$out/test" ] || { echo "FAIL: build"; exit 1; }
"$out/test"
