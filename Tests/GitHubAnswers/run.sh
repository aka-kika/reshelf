#!/bin/bash
# GitHub's answers are kept without the token, and asking again costs nothing
# when nothing changed. A stand-in server on this Mac; never the network.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
out="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}/GitHubAnswers"
mkdir -p "$out"
rm -f "$out/test"
swiftc -o "$out/test" "$app/Services/GitHubAuth.swift" "$here/main.swift" 2>&1 | grep -v "warning:" || true
[ -x "$out/test" ] || { echo "FAIL: build"; exit 1; }
work="$(mktemp -d "$out/run.XXXXXX")"
python3 "$here/server.py" "$work/port" &
server=$!
trap 'kill $server 2>/dev/null || true' EXIT
for _ in $(seq 50); do [ -s "$work/port" ] && break; sleep 0.1; done
port="$(cat "$work/port")"
"$out/test" first "$port" "$work/kept"
"$out/test" again "$port" "$work/kept"
