#!/bin/bash
# Save Copy (review A1): a skill saved for another agent points its S= line at
# its own scripts folder, not at Claude Code's install folder.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
base="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}"; mkdir -p "$base"
out="$(mktemp -d "$base/SkillCopy.XXXXXX")"
swiftc -o "$out/test" "$app/Services/SkillCopyPath.swift" "$here/main.swift" 2>&1 | grep -v "warning:" || true
[ -x "$out/test" ] || { echo "FAIL: build"; exit 1; }
cp -R "$here/../../extras/reshelf-skill" "$out/reshelf-2"
"$out/test" "$out/reshelf-2"
