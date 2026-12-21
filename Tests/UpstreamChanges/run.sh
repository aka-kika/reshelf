#!/bin/bash
# What changed upstream before a Pull (21 Dec): the newest commits GitHub has
# and the clone does not, merges left out, read up to the clone's commit, and
# GitHub asked once per repo and commit pair.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
out="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}/UpstreamChanges"
mkdir -p "$out"
swiftc -o "$out/test" \
    "$app/Services/UpstreamChanges.swift" \
    "$app/Services/GitHubDate.swift" \
    "$app/Services/Ingestion/GitHubRepositoryURL.swift" \
    "$here/Stubs.swift" \
    "$here/main.swift" 2>&1 | grep -v "warning:" || true
[ -x "$out/test" ] || { echo "FAIL: build"; exit 1; }
"$out/test"
