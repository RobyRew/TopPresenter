#!/bin/zsh
# hot.sh <sample file> [min samples] [lines] — the app's own frames on the
# main thread of a sample, deepest callers first, with the framework calls
# that explain them.
awk '/Call graph:/{f=1} f&&/^    [0-9]+ Thread_/{c++} c==1{print} c>1{exit}' "$1" \
 | awk -v m="${2:-200}" '{ match($0,/[0-9]+ /); n=substr($0,RSTART,RLENGTH)+0; if (n>=m) print }' \
 | sed -E 's/^ *[+!:| ]*//; s/\[0x[0-9a-f,x.]+\]//' \
 | grep -E 'in TopPresenter|SwiftData\)|CoreData\)|OutlineList|getIDs|ForEachState\.|installObservation|remove\(atOffsets|AppKitMenuCore|sqlite3_step|NSFetchRequest|TableView|LazyLayout|LazySubviewPlacements' \
 | cut -c1-200 | awk '!seen[$0]++' | head -${3:-40}
