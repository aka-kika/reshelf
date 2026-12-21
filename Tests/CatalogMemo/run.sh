#!/bin/bash
# Speed fixes (20 Dec): the list and the sidebar keep their last sort and counts,
# and work them out again only when the catalog or a setting changed (a save,
# a repo added or removed, a clone found on disk), never for a click; and the
# details panel, now one for every repo, keeps what it finds per repo.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
base="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}"; mkdir -p "$base"
out="$(mktemp -d "$base/CatalogMemo.XXXXXX")"
swiftc -o "$out/test" "$app/Services/CatalogMemo.swift" "$here/main.swift" 2>&1 | grep -v "warning:" || true
[ -x "$out/test" ] || { echo "FAIL: build"; exit 1; }
"$out/test"
