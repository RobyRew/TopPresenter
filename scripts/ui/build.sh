#!/bin/zsh
# Builds the app and its tests ad-hoc signed into the work folder, then gives
# that copy its OWN bundle id (its own sandbox container, so the library it
# acts on is not the one of the installed app) and write access to the folder
# the driver talks through. See docs/UI-DRIVER.md.
set -e
WORK="${TP_UI_WORK:-/private/tmp/toppresenter-ui}"
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
ID="${TP_UI_BUNDLE_ID:-com.robyrew.TopPresenter.smoke}"
mkdir -p "$WORK/ui"
cd "$REPO"
xcodebuild -scheme TopPresenter -project TopPresenter.xcodeproj -destination 'platform=macOS' \
  -derivedDataPath "$WORK/dd" CODE_SIGN_IDENTITY="-" CODE_SIGN_STYLE=Manual \
  CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=YES DEVELOPMENT_TEAM="" \
  build-for-testing > "$WORK/build.log" 2>&1 || true
grep -E '\.swift:[0-9]+:[0-9]+: error:|TEST BUILD (SUCCEEDED|FAILED)|BUILD FAILED' "$WORK/build.log" | cut -c1-260 | sort -u | head -20
grep -q 'TEST BUILD SUCCEEDED' "$WORK/build.log"
APP="$WORK/dd/Build/Products/Debug/TopPresenter.app"
codesign -d --entitlements :- "$APP" 2>/dev/null > "$WORK/ent-built.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $ID" "$APP/Contents/Info.plist"
sed "s/com\.robyrew\.TopPresenter-spk/$ID-spk/g" "$WORK/ent-built.plist" > "$WORK/ent.plist"
KEY=com.apple.security.temporary-exception.files.absolute-path.read-write
/usr/libexec/PlistBuddy -c "Add :$KEY array" "$WORK/ent.plist"
/usr/libexec/PlistBuddy -c "Add :$KEY:0 string $WORK/ui/" "$WORK/ent.plist"
codesign --force --sign - --entitlements "$WORK/ent.plist" "$APP" >/dev/null 2>&1
echo "signed as $ID"
