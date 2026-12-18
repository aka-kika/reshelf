#!/bin/bash
# reshelf://add?url=…&note=…: the link is read with or without a note, and a
# note sent for a repo already on the shelf is added below hers, never over it.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
out="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}/AddLinkNote"
mkdir -p "$out"
rm -f "$out/test"
swiftc -o "$out/test" \
    "$app/Services/Ingestion/GitHubRepositoryURL.swift" \
    "$app/Services/AddLink.swift" \
    "$here/main.swift" || { echo "FAIL: build"; exit 1; }
"$out/test"
