#!/bin/bash
# The title-bar click band follows the window's width (sidebar button, 0e60).
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
out="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}/TitlebarRouterWidth"
mkdir -p "$out"
swiftc -o "$out/test" \
    "$app/Views/MainWindowChromeConfigurator.swift" \
    "$app/Views/Components/ShelfTheme.swift" \
    "$here/main.swift" || { echo "FAIL: build"; exit 1; }
"$out/test"
