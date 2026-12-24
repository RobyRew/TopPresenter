#!/bin/zsh
# Starts a driver session: the app copy runs until `quit` or 20 idle minutes.
# Run it in the background, then send commands with send.sh. Every freeze of
# the window is written to $TP_UI_WORK/ui/stalls.log; watch.sh samples them.
WORK="${TP_UI_WORK:-/private/tmp/toppresenter-ui}"
CONFIG="${TP_UI_CONFIG:-Debug}"
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
APP="$WORK/dd-$CONFIG/Build/Products/$CONFIG/TopPresenter.app"
# Only this folder's own session: the installed app may be open, and another
# project may be running its tests. Without "/private", which xcodebuild drops
# from the paths it is given.
pkill -f "xcodebuild test-without-building -xctestrun .*${WORK#/private}/" 2>/dev/null
pkill -f "${APP#/private}/Contents/MacOS/TopPresenter" 2>/dev/null
rm -rf "$WORK/ui"; mkdir -p "$WORK/ui"; : > "$WORK/ui/cmd.txt"; rm -rf "$WORK/run.xcresult"
RUN=$(ls "$WORK/dd-$CONFIG"/Build/Products/*.xctestrun | head -1)
cd "$REPO"
( "$(dirname "$0")/watch.sh" & )
TEST_RUNNER_TP_UI_DIR="$WORK/ui" xcodebuild test-without-building -xctestrun "$RUN" \
  -destination 'platform=macOS' -parallel-testing-enabled NO \
  -only-testing:TopPresenterTests/UISmokeTests -resultBundlePath "$WORK/run.xcresult" > "$WORK/run.log" 2>&1
grep -E 'Test run with|recorded an issue|Testing failed|encountered an error' "$WORK/run.log" | cut -c1-300 | head
