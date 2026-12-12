#!/usr/bin/env bash
# Build a signed, notarized, stapled reshelf.dmg for distribution outside the
# App Store (Developer ID). No secrets in this script:
#   • the signing identity is auto-detected from your Keychain
#   • notarization uses a Keychain credential profile (default: reshelf-notary)
#
# One-time setup before first run:
#   xcrun notarytool store-credentials "reshelf-notary" \
#     --apple-id "<your-apple-id>" --team-id "<TEAMID>" --password "<app-specific-password>"
#
# Then:  bash scripts/release.sh
#
# Release checklist (every step, in order):
#   1. Public build (the default): bash scripts/release.sh. It ends with
#      scripts/check-public.sh on the DMG and the ZIP; upload nothing it refuses.
#   2. Before any gh release upload: bash scripts/check-public.sh <each file>.
#   3. Before pushing a branch to the public repo: no commit on it may name
#      the private overlay's site. HARD STEP: the polish-2026-11-29 branch has
#      such commits (before the overlay existed); squash or rebuild it so its
#      history holds none (git log -p | grep -i for the site name must be
#      empty), then push.
#   4. The CHANGELOG section of the version is read by users (appcast.sh puts
#      it in the update window): plain notes for users, no work notes.
#   5. After the GitHub release and appcast.sh: bump the Homebrew cask in the
#      tap (aka-kika/homebrew-tap, Casks/reshelf.rb): version and the sha256 of
#      the public DMG (shasum -a 256), then brew audit --cask --online
#      aka-kika/tap/reshelf and one install on a test Mac, never Kika's.
#   Kika's own Mac: bash scripts/release.sh --private copies the git-ignored
#   Private/ overlay into the app before signing; its files are named
#   -private and are never uploaded or published.
#   Launch day of the extra credit link's site (on Kika's word only): add it
#   to `baseLinks` in OpenSourceShelf/Views/SettingsView.swift (icon into
#   Resources/SocialIcons), then drop it from Private/. One change; the gate
#   (check-public.sh) stays as it is, since it looks for the overlay files only.
set -euo pipefail

SCHEME="OpenSource Shelf"
APP_NAME="reshelf"
NOTARY_PROFILE="${RESHELF_NOTARY_PROFILE:-reshelf-notary}"

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="$PROJECT_DIR/.build/DerivedDataDist"
DIST="$PROJECT_DIR/.build/dist"
APP="$DERIVED/Build/Products/Release/$APP_NAME.app"

# Auto-detect the Developer ID Application identity from the Keychain.
# Pinned by SHA-1 (2026-09-18): two Developer ID certificates share one name in the
# Keychain, and "first match by name" picked the spare. Override with RESHELF_SIGN_IDENTITY.
IDENTITY="${RESHELF_SIGN_IDENTITY:-7E3E9BC6656A41A13F77F5C05E1663E77419388E}"
if [ -z "$IDENTITY" ]; then
  echo "✗ No 'Developer ID Application' identity found in the Keychain." >&2
  echo "  Create/download one from the Apple Developer portal and install it." >&2
  exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PROJECT_DIR/OpenSourceShelf/Info.plist")"
# Public by default. A build for Kika's own Mac is `release.sh --private`:
# the Private/ overlay goes into the app and the files are named -private.
# Only an explicit argument makes a private build: a leftover environment
# variable must never flip a public release (review mcode 4).
if [ -n "${RESHELF_PRIVATE_BUILD:-}" ]; then
  echo "✗ RESHELF_PRIVATE_BUILD is set in the environment. Unset it; a private build is" >&2
  echo "  bash scripts/release.sh --private" >&2
  exit 1
fi
# No private name in a tracked file; stops when the names list is missing.
bash "$PROJECT_DIR/scripts/check-public-names.sh" || { echo "✗ release stopped: the names check failed" >&2; exit 1; }
PRIVATE=0
[ "${1:-}" = "--private" ] && PRIVATE=1
if [ "$PRIVATE" = "1" ]; then
  SUFFIX="-private"
  for f in extra-credit-link.json extra-credit-icon.pdf; do
    [ -f "$PROJECT_DIR/Private/$f" ] || { echo "✗ Private build: Private/$f is missing" >&2; exit 1; }
  done
else
  SUFFIX=""
fi
DMG="$DIST/$APP_NAME-$VERSION$SUFFIX.dmg"

echo "▶︎ Identity: $IDENTITY"
echo "▶︎ Version:  $VERSION$SUFFIX"
rm -rf "$DIST"; mkdir -p "$DIST"

echo "▶︎ Building universal Release (arm64 + x86_64)…"
xcodebuild -project "$PROJECT_DIR/OpenSourceShelf.xcodeproj" -scheme "$SCHEME" \
  -configuration Release -derivedDataPath "$DERIVED" \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  clean build >/dev/null

if [ "$PRIVATE" = "1" ]; then
  echo "▶︎ Private build: adding the Private/ overlay before signing…"
  cp "$PROJECT_DIR/Private/extra-credit-link.json" "$PROJECT_DIR/Private/extra-credit-icon.pdf" "$APP/Contents/Resources/"
fi

echo "▶︎ Signing app inside-out (Sparkle nests a framework, XPC services and helpers)…"
# Sparkle embeds Sparkle.framework containing Installer.xpc, Downloader.xpc,
# Autoupdate and Updater.app. Each needs its own Developer ID signature, applied
# innermost first — signing the outer bundle first invalidates whatever it wraps,
# and notarization rejects the result.
# No --entitlements: the app needs none, and this drops any get-task-allow flag.
SPARKLE_FW="$APP/Contents/Frameworks/Sparkle.framework"
if [ -d "$SPARKLE_FW" ]; then
  for inner in \
    "$SPARKLE_FW/Versions/B/XPCServices/Installer.xpc" \
    "$SPARKLE_FW/Versions/B/XPCServices/Downloader.xpc" \
    "$SPARKLE_FW/Versions/B/Autoupdate" \
    "$SPARKLE_FW/Versions/B/Updater.app" \
    "$SPARKLE_FW"; do
    [ -e "$inner" ] || continue
    echo "    · $(basename "$inner")"
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$inner"
  done
fi
codesign --force --options runtime --timestamp \
  --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
echo "  $(codesign -dvv "$APP" 2>&1 | grep -E 'TeamIdentifier|Runtime' | tr '\n' ' ')"

# Pass 1 of 2. Sparkle verifies the app it downloads; a stapled ticket lets that
# succeed without a network round-trip, and stapling an .app requires notarizing
# something that contains it — hence a ZIP submission of its own, separate from
# the DMG's below.
ZIP="$DIST/$APP_NAME-$VERSION$SUFFIX.zip"
echo "▶︎ Notarizing the app (pass 1 of 2, via ZIP)…"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"   # re-zip so the ticket ships inside it

echo "▶︎ Creating DMG (dmgbuild, styled window)…"
# The install window's art and layout live in scripts/dmg/ (background.svg +
# build_dmg.py). dmgbuild runs from its own venv under .build/ so nothing is
# installed system-wide; rsvg-convert (Homebrew librsvg) renders the art.
DMG_VENV="$PROJECT_DIR/.build/dmgbuild-venv"
if ! "$DMG_VENV/bin/python" -c "import dmgbuild" 2>/dev/null; then
  python3 -m venv "$DMG_VENV"
  "$DMG_VENV/bin/python" -m pip install --quiet "dmgbuild>=1.6.7"
fi
command -v rsvg-convert >/dev/null || { echo "✗ rsvg-convert missing: brew install librsvg" >&2; exit 1; }
"$DMG_VENV/bin/python" "$PROJECT_DIR/scripts/dmg/build_dmg.py" \
  --app "$APP" --out "$DMG" --volname "$APP_NAME $VERSION" >/dev/null
[ -f "$DMG" ] || { echo "✗ DMG creation failed" >&2; exit 1; }

echo "▶︎ Signing DMG…"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"

echo "▶︎ Notarizing the DMG (pass 2 of 2)…"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait

echo "▶︎ Stapling + verifying…"
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
spctl --assess --type open --context context:primary-signature -v "$DMG" 2>&1 || true

echo ""
echo "✅ Done:"
echo "   DMG (humans):  $DMG"
echo "   ZIP (Sparkle): $ZIP"

if [ "$PRIVATE" = "1" ]; then
  echo ""
  echo "PRIVATE BUILD: for Kika's Mac only. Do not upload these files anywhere."
else
  echo "▶︎ Checking the public files…"
  bash "$PROJECT_DIR/scripts/check-public.sh" "$DMG"
  bash "$PROJECT_DIR/scripts/check-public.sh" "$ZIP"
fi
