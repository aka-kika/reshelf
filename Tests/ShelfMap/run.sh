#!/bin/bash
# An odd category name cannot walk shelf-map.sh outside the clone folder.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
script="$here/../../extras/reshelf-skill/scripts/shelf-map.sh"
work="$(mktemp -d -t reshelf-shelf-map)"
trap 'rm -rf "$work"' EXIT
root="$work/repos"
outside="$work/outside-secret"
mkdir -p "$root/CLI/tool" "$outside"
printf 'keep\n' > "$outside/secret.txt"

out="$(RESHELF_CLONE_ROOT="$root" bash "$script" '../outside-secret')"
printf '%s\n' "$out" | grep -q "$outside" && { echo "FAIL: escaped: $out"; exit 1; }
printf '%s\n' "$out" | grep -q 'secret.txt' && { echo "FAIL: read outside: $out"; exit 1; }

out="$(RESHELF_CLONE_ROOT="$root" bash "$script" '..')"
printf '%s\n' "$out" | grep -q "$work/outside" && { echo "FAIL: .. walked out: $out"; exit 1; }

# A real category still lists.
out="$(RESHELF_CLONE_ROOT="$root" bash "$script" 'CLI')"
printf '%s\n' "$out" | grep -q 'CLI' || { echo "FAIL: CLI missing: $out"; exit 1; }
# Only clones with reshelf's marker count (review A11).
mkdir -p "$root/CLI/made/.git" "$root/CLI/mine/.git"
touch "$root/CLI/made/.git/reshelf-clone"
out="$(RESHELF_CLONE_ROOT="$root" bash "$script")"
printf '%s\n' "$out" | grep -Eq 'CLI +1 repo' || { echo "FAIL: count is not 1 marked clone: $out"; exit 1; }
out="$(RESHELF_CLONE_ROOT="$root" bash "$script" 'CLI')"
printf '%s\n' "$out" | grep -q '• made' || { echo "FAIL: marked clone not listed: $out"; exit 1; }
printf '%s\n' "$out" | grep -q '• mine' && { echo "FAIL: unmarked git folder listed: $out"; exit 1; }
echo "ShelfMap: all passed"
