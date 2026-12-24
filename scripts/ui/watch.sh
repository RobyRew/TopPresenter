#!/bin/zsh
# Samples the app copy each time the driver reports a freeze of 700 ms or
# more (ui/stall.now), into ui/stall-<n>.txt. Ends with the session.
WORK="${TP_UI_WORK:-/private/tmp/toppresenter-ui}"
MINE="${WORK#/private}"   # xcodebuild drops "/private" from the paths it is given
n=0
/bin/sleep 3
while pgrep -qf "xcodebuild test-without-building -xctestrun .*$MINE/"; do
  if [ -f "$WORK/ui/stall.now" ]; then
    n=$((n+1))
    P=$(pgrep -f "$MINE/.*/TopPresenter.app/Contents/MacOS/TopPresenter" | head -1)
    rm -f "$WORK/ui/stall.now"
    [ -n "$P" ] && sample "$P" 2 -file "$WORK/ui/stall-$n.txt" >/dev/null 2>&1
    echo "$(date +%H:%M:%S) stall-$n.txt" >> "$WORK/ui/samples.log"
  fi
  /bin/sleep 0.2
done
