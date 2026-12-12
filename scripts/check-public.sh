#!/usr/bin/env bash
# Refuses anything that must not go public: a reshelf build that carries the
# private overlay (extra-credit-link.json from the git-ignored Private/ folder).
# Fails closed: if it cannot read the app inside, it says no.
#
#   bash scripts/check-public.sh <reshelf.zip | reshelf.dmg | reshelf.app>
#
# Run it on every file before it is uploaded to a GitHub Release, and before
# the appcast is published (scripts/appcast.sh calls it).
set -uo pipefail
TARGET="${1:-}"
fail() { echo "✗ NOT PUBLIC: $TARGET: $*" >&2; exit 1; }
[ -n "$TARGET" ] && [ -e "$TARGET" ] || fail "no such file"
case "$TARGET" in
  *-private*) fail "a private build (by its name)";;
esac

LIST=""
case "$TARGET" in
  *.zip)
    LIST="$(unzip -Z1 "$TARGET" 2>/dev/null)" || fail "cannot read the ZIP"
    ;;
  *.dmg)
    MNT="$(mktemp -d)"
    hdiutil attach "$TARGET" -nobrowse -noautoopen -readonly -mountpoint "$MNT" >/dev/null 2>&1 \
      || fail "cannot open the DMG"
    LIST="$(cd "$MNT" && find . -path '*.app/*' 2>/dev/null)"
    hdiutil detach "$MNT" -quiet >/dev/null 2>&1 || true
    ;;
  *.app)
    LIST="$(cd "$(dirname "$TARGET")" && find "$(basename "$TARGET")" 2>/dev/null)"
    ;;
  *) fail "not a .zip, .dmg or .app";;
esac

# The app must be in there, or nothing was checked.
echo "$LIST" | grep -q 'reshelf.app/Contents/Info.plist' || fail "no reshelf.app inside: nothing could be checked"
if echo "$LIST" | grep -q 'extra-credit'; then
  fail "it carries the private overlay (extra-credit files)"
fi
echo "✓ public: $TARGET"
