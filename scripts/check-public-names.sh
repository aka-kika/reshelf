#!/usr/bin/env bash
# No private name in a tracked file or a tracked file's name. The names are
# not in this repo: a check that lists them would publish them. They live in
# lists on the maintainer's Mac, in ${PUBLIC_GATE_DIR:-$HOME/.config/public-gate}:
# names.txt and reshelf.txt (case ignored), names-cs.txt and reshelf-cs.txt
# (exact case); one `grep -E` pattern per line, `#` for comments.
#
#   bash scripts/check-public-names.sh
#
# Fails closed: no folder or no names.txt, or git grep failing, stops it.
# On CI (CI set, as GitHub Actions does) without the folder it says
# "lists not here, skipped" and passes.
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
dir="${PUBLIC_GATE_DIR:-$HOME/.config/public-gate}"
if [ ! -r "$dir/names.txt" ]; then
  if [ -n "${CI:-}" ]; then echo "public names: lists not here, skipped"; exit 0; fi
  echo "✗ public names: no names.txt in the lists folder (set PUBLIC_GATE_DIR)" >&2
  exit 1
fi
files="$(git -C "$root" ls-files)" || { echo "✗ public names: git ls-files failed" >&2; exit 1; }
found=0
# Prints the files, never the name itself (this output can end up in a log).
scan() {  # $1 = list file, $2 = "-i" or ""
  [ -r "$1" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    case "$line" in ''|\#*) continue;; esac
    hits="$(git -C "$root" grep -l $2 -E -e "$line" -- . 2>/dev/null)"
    status=$?
    if [ $status -gt 1 ]; then echo "✗ public names: git grep failed on a pattern in $(basename "$1")" >&2; found=1; continue; fi
    [ -n "$hits" ] && { echo "✗ a private name from $(basename "$1") is in: $(echo $hits)" >&2; found=1; }
    named="$(printf '%s\n' "$files" | grep $2 -E -e "$line" 2>/dev/null)"
    [ -n "$named" ] && { echo "✗ a private name from $(basename "$1") is in a file name: $(echo $named)" >&2; found=1; }
  done < "$1"
}
scan "$dir/names.txt" -i
scan "$dir/names-cs.txt" ""
scan "$dir/reshelf.txt" -i
scan "$dir/reshelf-cs.txt" ""
[ $found = 0 ] && echo "✓ public names: none in the tracked files or their names"
exit $found
