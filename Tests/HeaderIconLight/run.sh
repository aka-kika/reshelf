#!/bin/bash
# The header's menu icons (Language, Sort) are as dim as the other header
# icons in light and in dark (build 50: near black in light mode).
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
out="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}/HeaderIconLight"
mkdir -p "$out"
rm -f "$out/test"
swiftc -o "$out/test" \
    "$app/Views/Components/ShelfLayout.swift" \
    "$app/Views/Components/ShelfTheme.swift" \
    "$app/Views/MainWindowChromeConfigurator.swift" \
    "$here/main.swift" 2>&1 | grep -v "warning:" || true
[ -x "$out/test" ] || { echo "FAIL: build"; exit 1; }
"$out/test"
