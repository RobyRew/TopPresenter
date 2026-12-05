#!/bin/zsh
# send.sh 'verb<TAB>arg…' ['verb…' …] — sends each command to the running
# session and prints its answer with the time the app took to give it. A
# command that takes seconds is the main thread being busy for that long.
# Write a tab as \t. Pictures land in $TP_UI_WORK/ui/.
WORK="${TP_UI_WORK:-/private/tmp/toppresenter-ui}"
for c in "$@"; do
  s=$(perl -MTime::HiRes=time -e 'printf "%.0f", time*1000')
  printf '%b\n' "$c" >> "$WORK/ui/cmd.txt"
  n=$(grep -c . "$WORK/ui/cmd.txt")
  t=0
  until [ -f "$WORK/ui/res-$n.txt" ]; do
    /bin/sleep 0.1; t=$((t+1))
    [ $t -gt 6000 ] && { echo "[$n] NO ANSWER in 10 min (app hung or session ended)"; exit 1; }
  done
  e=$(perl -MTime::HiRes=time -e 'printf "%.0f", time*1000')
  echo "[$n] $(printf '%b' "$c" | tr '\t' ' ')   ($((e-s)) ms)"; cat "$WORK/ui/res-$n.txt"; echo
done
