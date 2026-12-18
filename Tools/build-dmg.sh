#!/bin/zsh
# Builds build/Mentra-<version>.dmg for the release tagged v<version>. The app is signed with a Developer ID,
# notarized and stapled, and so is the disk image around it. Also writes the release notes from CHANGELOG.md.
# Usage: MENTRA_NOTARY_PROFILE=<profile> Tools/build-dmg.sh
# <profile> is a profile saved with `xcrun notarytool store-credentials`. The version is MARKETING_VERSION.
set -euo pipefail

ROOT="${0:A:h:h}"
PROJECT="$ROOT/Mentra.xcodeproj"
OUT="$ROOT/build/release"
ARCHIVE="$OUT/Mentra.xcarchive"
APP="$OUT/export/Mentra.app"
NOTES="$OUT/release-notes.md"
NOTARY_PROFILE="${MENTRA_NOTARY_PROFILE:-}"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

fail() {
  print -u2 "build-dmg: $1"
  exit 1
}

# The distinct values of a build setting across every target and configuration of the project.
project_values() {
  sed -n "s/^[[:space:]]*$1 = \([^;]*\);$/\1/p" "$PROJECT/project.pbxproj" | sort -u
}

# Prints the entry of $VERSION in CHANGELOG.md without its heading, as the body of the GitHub release.
# Fails when the entry is missing or empty, so that every release says what changed.
changelog_entry() {
  local entry
  entry="$(awk -v heading="## [$VERSION] - " '
    index($0, heading) == 1 && substr($0, length(heading) + 1) ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/ { found = 1; next }
    found && (/^## \[/ || /^\[.*\]: /) { exit }
    found && (started || NF) { started = 1; print }
  ' "$ROOT/CHANGELOG.md")"
  if [[ -z "$entry" ]]; then
    fail "CHANGELOG.md has no dated entry for $VERSION, such as ## [$VERSION] - $(date +%Y-%m-%d)"
  fi
  print -r -- "$entry"
}

# Submits a file to Apple's notary service and waits for the verdict. Prints Apple's log of a rejection.
notarize() {
  local result id verdict
  result="$(xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json || true)"
  id="$(plutil -extract id raw - <<< "$result" 2>/dev/null || true)"
  verdict="$(plutil -extract status raw - <<< "$result" 2>/dev/null || true)"
  if [[ "$verdict" != Accepted ]]; then
    [[ -n "$id" ]] && xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" >&2
    fail "Apple did not notarize ${1:t}: ${verdict:-$result}"
  fi
}

VERSION="$(project_values MARKETING_VERSION)"
TEAM="$(project_values DEVELOPMENT_TEAM)"
MACOS="$(project_values MACOSX_DEPLOYMENT_TARGET)"
TAG="v$VERSION"
DMG="$ROOT/build/Mentra-$VERSION.dmg"

if [[ ! "$VERSION" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]]; then
  fail "every target needs the same MARKETING_VERSION <major>.<minor>.<patch>, not: ${VERSION//$'\n'/, }"
fi
if [[ ! "$TEAM" =~ '^[A-Z0-9]{10}$' ]]; then
  fail "every target needs the same DEVELOPMENT_TEAM, not: ${TEAM//$'\n'/, }"
fi
if [[ -n "$(git -C "$ROOT" status --porcelain)" ]]; then
  fail "commit or stash the changes in $ROOT before packaging $TAG"
fi
if [[ "$(git -C "$ROOT" rev-parse HEAD)" != "$(git -C "$ROOT" rev-parse -q --verify "refs/tags/$TAG^{commit}" || true)" ]]; then
  fail "check out the tag $TAG before packaging it"
fi
IDENTITY="$(security find-identity -v -p codesigning |
  awk -v team="($TEAM)\"" 'index($0, "\"Developer ID Application: ") && index($0, team) { print $2; exit }')"
if [[ -z "$IDENTITY" ]]; then
  fail "no Developer ID Application identity of team $TEAM in the keychain: Gatekeeper blocks a release signed for development"
fi
if [[ -z "$NOTARY_PROFILE" ]]; then
  fail "set MENTRA_NOTARY_PROFILE to a profile saved with xcrun notarytool store-credentials"
fi
ENTRY="$(changelog_entry)"

WORK="$(mktemp -d)"
STAGING="$WORK/staging"
MOUNT="$WORK/mount"
trap 'if [[ -d "$MOUNT" && "$(stat -f %d "$MOUNT")" != "$(stat -f %d "$WORK")" ]]; then diskutil eject "$MOUNT" >/dev/null || true; fi; rm -rf "$WORK"' EXIT
trap 'exit 143' TERM
trap 'exit 130' INT
mkdir "$STAGING" "$MOUNT"
rm -rf "$OUT"
mkdir -p "$OUT"

cat > "$NOTES" <<EOF
$ENTRY

### Install

Open \`Mentra-$VERSION.dmg\` and drag Mentra to Applications. Apple notarized the app, which is signed with a Developer ID, so macOS opens it without a warning.

With Homebrew, run \`brew install --cask httpepo/tap/mentra\`. To update a Homebrew install, run \`brew upgrade --cask mentra\`.

Mentra needs macOS $MACOS or later.
EOF

print "Building $TAG"
xcodebuild -quiet -project "$PROJECT" -scheme Mentra -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$ROOT/build/DerivedDataRelease" -archivePath "$ARCHIVE" clean archive
xcodebuild -quiet -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT/export" \
  -exportOptionsPlist "$ROOT/Config/ExportOptions.plist"
codesign --verify --strict --deep --verbose=2 "$APP"

print "Notarizing Mentra.app"
ditto -c -k --keepParent "$APP" "$WORK/Mentra.zip"
notarize "$WORK/Mentra.zip"
xcrun stapler staple "$APP"

print "Notarizing ${DMG:t}"
ditto "$APP" "$STAGING/Mentra.app"
ln -s /Applications "$STAGING/Applications"
rm -f "$DMG"
diskutil image create from --format UDZO --volumeName Mentra "$STAGING" "$DMG"
hdiutil verify "$DMG"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
notarize "$DMG"
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"

diskutil image attach --readOnly --nobrowse --mountPoint "$MOUNT" "$DMG"
codesign --verify --strict --deep --verbose=2 "$MOUNT/Mentra.app"
xcrun stapler validate "$MOUNT/Mentra.app"
spctl --assess --type execute --verbose=2 "$MOUNT/Mentra.app"
diskutil eject "$MOUNT"

print "built $DMG"
print "sha256 $(shasum -a 256 "$DMG" | cut -d ' ' -f 1)"
print "release notes in $NOTES"
