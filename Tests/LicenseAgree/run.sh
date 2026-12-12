#!/bin/bash
# The app and the agent skill give every license the same group (review L3):
# one list of names, both answers, compared line by line. Also checks the
# answers that matter most (review L1, L2, L5).
set -u
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
base="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}"; mkdir -p "$base"
out="$(mktemp -d "$base/LicenseAgree.XXXXXX")"
swiftc -o "$out/test" "$app/Services/LicenseTable.swift" "$app/Services/LicenseGroup.swift" \
    "$here/main.swift" 2>&1 | grep -v "warning:" || true
[ -x "$out/test" ] || { echo "FAIL: build"; exit 1; }
"$out/test" "$here/names.txt" > "$out/app.txt"
python3 -I "$here/agree.py" "$here/../../extras/reshelf-skill/scripts/shelf.py" "$here/names.txt" > "$out/skill.txt"
fail=0
if ! diff "$out/app.txt" "$out/skill.txt" > "$out/diff.txt"; then
    echo "FAIL: the app and the skill disagree:"; cat "$out/diff.txt"; fail=1
fi
want() { grep -qxF "$1	$2" "$out/app.txt" || { echo "FAIL: $1 should be $2: $(grep -F "$1	" "$out/app.txt" | head -1)"; fail=1; }; }
want "BUSL-1.1" "limited use"
want "BSL 1.1" "limited use"
want "BSL-1.0" "permissive"
want "CC-BY-NC-ND-4.0" "limited use"
want "MIT with Commons Clause" "limited use"
want "MIT AND GPL-3.0" "no clear license"
want "Artistic-2.0" "no clear license"
want "GPL-3.0" "share-alike"
want "The Unlicense" "permissive"
# A choice of licenses: the freer one, in either order (review C, M29).
want "MIT OR GPL-3.0" "permissive"
want "GPL-3.0-only OR MIT" "permissive"
want "(GPL-2.0 OR MIT)" "permissive"
want "LGPL-2.1 OR GPL-3.0" "share-alike"
want "BUSL-1.1 OR GPL-3.0" "share-alike"
want "GPL-3.0 or later" "share-alike"
want "GPL v2 or any later version" "share-alike"
[ $fail = 0 ] && echo "LicenseAgree: all passed ($(wc -l < "$out/app.txt" | tr -d ' ') names)"
exit $fail
