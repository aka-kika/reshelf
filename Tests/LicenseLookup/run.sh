#!/bin/bash
# License explainer lookup: SPDX ids and full names match by whole words,
# unknown text gets the "read the LICENSE file" card. Components.swift is
# The license table lives in Services/LicenseTable.swift.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
out="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}/LicenseLookup"
mkdir -p "$out"
rm -f "$out/test"
swiftc -o "$out/test" "$app/Services/LicenseTable.swift" "$app/Services/LicenseGroup.swift" "$here/main.swift" 2>&1 | grep -v "warning:" || true
[ -x "$out/test" ] || { echo "FAIL: build"; exit 1; }
"$out/test"
