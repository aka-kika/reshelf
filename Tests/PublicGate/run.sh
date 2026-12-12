#!/bin/bash
# Nothing private goes public (Kika, 29 Nov): the tracked source names no
# private name from the list outside the repo (check-public-names.sh), Private/ is git-ignored, and check-public.sh
# refuses a build with the overlay, a private name or an unreadable file,
# and passes a clean one. release.sh and appcast.sh both run the check.
set -u
root="$(cd "$(dirname "$0")/../.." && pwd)"
base="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}"
mkdir -p "$base"
out="$(mktemp -d "$base/PublicGate.XXXXXX")"
fail=0
bad() { echo "FAIL: $*"; fail=1; }

# Private names: the list is not in this repo (a check that lists names
# publishes them, even spelled in pieces). scripts/check-public-names.sh
# reads it from the maintainer's Mac; here it runs on the real tree when the
# list is there, and on a made-up word with a temporary list always.
names="$root/scripts/check-public-names.sh"
if [ -r "${PUBLIC_GATE_DIR:-$HOME/.config/public-gate}/names.txt" ]; then
    bash "$names" >/dev/null 2>&1 || bad "a tracked file holds a private name (run scripts/check-public-names.sh)"
fi
fake="$out/fake-repo"; mkdir -p "$fake/scripts"; cp "$names" "$fake/scripts/"
git -C "$fake" init -q; echo "nothing here" > "$fake/a.txt"; git -C "$fake" add -A
lists="$out/lists"; mkdir -p "$lists"
printf '# test list\n(^|[^[:alnum:]_])zorblefit([^[:alnum:]_]|$)\n' > "$lists/names.txt"
printf 'Quuxwing\n' > "$lists/reshelf-cs.txt"
run_names() { PUBLIC_GATE_DIR="$lists" bash "$fake/scripts/check-public-names.sh" "$@"; }
run_names >/dev/null 2>&1 || bad "a clean tree fails the names check"
echo "about Zorblefit, the app" > "$fake/b.txt"; git -C "$fake" add -A
run_names >/dev/null 2>&1 && bad "a made-up private word passes"
run_names 2>&1 | grep -qi zorblefit && bad "the check prints the name"
echo "zorblefitting is a longer word" > "$fake/b.txt"; git -C "$fake" add -A
run_names >/dev/null 2>&1 || bad "a bounded word matched inside a longer one"
echo "quuxwing in lower case" > "$fake/b.txt"; git -C "$fake" add -A
run_names >/dev/null 2>&1 || bad "an exact-case name matched in another case"
echo "Quuxwing" > "$fake/b.txt"; git -C "$fake" add -A
run_names >/dev/null 2>&1 && bad "an exact-case name passes"
echo "clean" > "$fake/b.txt"; echo x > "$fake/zorblefit.md"; git -C "$fake" add -A
run_names >/dev/null 2>&1 && bad "a private name in a file name passes"
git -C "$fake" rm -q --cached zorblefit.md; rm -f "$fake/zorblefit.md"
printf '(unclosed\n' >> "$lists/names.txt"
run_names >/dev/null 2>&1 && bad "a git grep error passes (must fail closed)"
PUBLIC_GATE_DIR="$out/none" bash "$fake/scripts/check-public-names.sh" >/dev/null 2>&1 && bad "no lists pass (must fail closed)"
CI=true PUBLIC_GATE_DIR="$out/none" bash "$fake/scripts/check-public-names.sh" 2>/dev/null | grep -q "lists not here, skipped" || bad "CI without the lists does not skip"
grep -q 'check-public-names.sh' "$root/scripts/release.sh" || bad "release.sh does not run the names check"
git -C "$root" check-ignore -q Private/extra-credit-link.json || bad "Private/ is not git-ignored"
grep -q 'check-public.sh' "$root/scripts/release.sh" || bad "release.sh does not run check-public.sh"
grep -q 'check-public.sh' "$root/scripts/appcast.sh" || bad "appcast.sh does not run check-public.sh"
grep -q '"${1:-}" = "--private"' "$root/scripts/release.sh" || bad "release.sh: a private build is not an explicit argument"
RESHELF_PRIVATE_BUILD=1 bash "$root/scripts/release.sh" >/dev/null 2>&1 && bad "release.sh runs with RESHELF_PRIVATE_BUILD set in the environment"
grep -rq 'extra-credit' "$root/OpenSourceShelf/Resources" && bad "the overlay sits in the tracked Resources"

check="$root/scripts/check-public.sh"
mk() { mkdir -p "$out/$1/reshelf.app/Contents/Resources"; touch "$out/$1/reshelf.app/Contents/Info.plist"; }
mk clean; (cd "$out/clean" && zip -qr ../reshelf-9.9.zip reshelf.app)
mk priv; touch "$out/priv/reshelf.app/Contents/Resources/extra-credit-link.json"
(cd "$out/priv" && zip -qr ../reshelf-9.8.zip reshelf.app)

bash "$check" "$out/reshelf-9.9.zip" >/dev/null 2>&1 || bad "a clean ZIP is refused"
bash "$check" "$out/reshelf-9.8.zip" >/dev/null 2>&1 && bad "a ZIP with the overlay passes"
cp "$out/reshelf-9.9.zip" "$out/reshelf-9.9-private.zip"
bash "$check" "$out/reshelf-9.9-private.zip" >/dev/null 2>&1 && bad "a -private file passes"
echo "not a zip" > "$out/broken.zip"
bash "$check" "$out/broken.zip" >/dev/null 2>&1 && bad "an unreadable ZIP passes (must fail closed)"
echo x > "$out/note.txt"; (cd "$out" && zip -q other.zip note.txt)
bash "$check" "$out/other.zip" >/dev/null 2>&1 && bad "a ZIP without reshelf.app passes (nothing was checked)"
bash "$check" "$out/clean/reshelf.app" >/dev/null 2>&1 || bad "a clean .app is refused"
bash "$check" "$out/priv/reshelf.app" >/dev/null 2>&1 && bad "an .app with the overlay passes"
bash "$check" "$out/missing.zip" >/dev/null 2>&1 && bad "a missing file passes"

[ $fail = 0 ] && echo "PublicGate: all passed"
exit $fail
