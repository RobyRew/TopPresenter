#!/bin/zsh
# Starts a driver session: the app copy runs until `quit` or 20 idle minutes.
# Run it in the background, then send commands with send.sh.
WORK="${TP_UI_WORK:-/private/tmp/toppresenter-ui}"
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
APP="$WORK/dd/Build/Products/Debug/TopPresenter.app"
pkill -f 'xcodebuild test-without-building' 2>/dev/null
pkill -f "$APP/Contents/MacOS/TopPresenter" 2>/dev/null
rm -rf "$WORK/ui"; mkdir -p "$WORK/ui"; : > "$WORK/ui/cmd.txt"; rm -rf "$WORK/run.xcresult"
RUN=$(ls "$WORK"/dd/Build/Products/*.xctestrun | head -1)
cd "$REPO"
TEST_RUNNER_TP_UI_DIR="$WORK/ui" xcodebuild test-without-building -xctestrun "$RUN" \
  -destination 'platform=macOS' -parallel-testing-enabled NO \
  -only-testing:TopPresenterTests/UISmokeTests -resultBundlePath "$WORK/run.xcresult" > "$WORK/run.log" 2>&1
grep -E 'Test run with|recorded an issue|Testing failed|encountered an error' "$WORK/run.log" | cut -c1-300 | head
