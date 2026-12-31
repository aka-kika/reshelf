#!/bin/bash
# Selected text shows in the app's text boxes with every Mac accent color,
# Graphite too (its gray is the note box's own). No window goes on screen.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
out="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}/TextSelection"
mkdir -p "$out"
rm -f "$out/test"
swiftc -o "$out/test" \
    "$app/Views/Components/ShelfTheme.swift" \
    "$here/main.swift" 2>&1 | grep -v "warning:" || true
[ -x "$out/test" ] || { echo "FAIL: build"; exit 1; }
# As an argument, so a Mac with another accent tests Graphite too.
"$out/test" -AppleAccentColor -1
# The test draws boxes of its own, so the app's are counted in the source: on
# the app's paper every text box carries the tint (the Edit and Import windows
# are system white, where the system's own selection shows).
missing=0
for file in InspectView QuickCaptureSheet Components/CommandPaletteView; do
    boxes="$(grep -cE '(^|[^A-Za-z])(TextEditor|TextField)\(' "$app/Views/$file.swift")"
    tints="$(grep -cF '.tint(ShelfTheme.textBoxTint)' "$app/Views/$file.swift" || true)"
    if [ "$tints" -eq "$boxes" ]; then echo "ok   $file: every text box has the tint ($boxes)"
    else echo "FAIL $file: $tints of $boxes text boxes have the tint"; missing=1; fi
done
exit "$missing"
