# UI driver — using the running app from the command line

Unit tests exercise services and models on a few rows. They do not open a
sheet, press a button or wait on a list of 40 000 songs. Five review passes
(2026-11-27 … 2026-12-05) read the code and ran the unit suite; the failures an
operator saw were all in the running window with a real library, and none of
those passes saw them. This driver is how to see them.

It is a Swift Testing suite (`TopPresenterTests/UISmokeTests.swift`) that runs
INSIDE the app, takes pictures of the app's windows and posts the mouse and key
events an operator produces. It needs no Accessibility or Screen Recording
permission, because everything happens in the app's own process.

## Start

```bash
export TP_UI_WORK=/private/tmp/toppresenter-ui   # anywhere OUTSIDE ~/Documents, ~/Desktop, ~/Downloads
export TP_UI_CONFIG=Release                      # what ships; Debug is several times slower
scripts/ui/build.sh                              # after every source change
scripts/ui/start.sh &                            # the session; ends on `quit` or 20 idle minutes
open -a "$TP_UI_WORK/dd-$TP_UI_CONFIG/Build/Products/$TP_UI_CONFIG/TopPresenter.app"   # make the copy the active app
scripts/ui/send.sh 'windows' 'shot'
cat "$TP_UI_WORK/ui/stalls.log"                  # every freeze of the window so far
```

The Release copy takes only the tests it needs with it (`UISmokeTests`, `RealLibraryPerformanceTests`,
`RealLibraryScaleTests`): optimised as one module, all of them took an hour.

## The freeze recorder

The session writes one line to `$TP_UI_WORK/ui/stalls.log` for every stretch of 250 ms
or more in which the main thread did not run: when it began, how long it lasted, and
the command that was running, the last click or key before it, and the app's function
that took most of it. It runs from the first moment of the session, so what the app does
by itself after launch is in it too. `ui/stall-<n>.txt` has the calls of the n-th one: the
app's own functions, outermost first, each with its share of the time. They are read in
the app itself, every 10 ms while the main thread does not answer. The tool `sample`,
used before, took half a second to begin: most freezes were over by then.

**Read `stalls.log` after a whole session of ordinary use**, not only the time of the
commands that were expected to be slow. Pass 6 timed what it tried and declared the
list fixed while every arrow key still froze the window for a third of a second.

`build.sh` signs the copy ad-hoc and gives it the bundle id
`com.robyrew.TopPresenter.smoke`: its own sandbox container, so its library is
not the installed app's. The library persists between sessions (delete
`~/Library/Containers/com.robyrew.TopPresenter.smoke` to start empty).

## Commands

One per argument to `send.sh`, fields separated by a tab (`\t`). `window` is
`main`, `sheet`, `output`, `top`, or a window number from `windows`/`shot`.
Coordinates are points from the top-left of the window's picture.

| Command | Does |
|---|---|
| `shot` | A PNG of every visible window in `$TP_UI_WORK/ui/` (`shot-<n>-<window>.png`), one pixel per point; `shot\t2` with two |
| `windows` | Lists the app's windows |
| `click\twindow\tx\ty` | Click. `dclick` double, `rclick` right, `vclick` straight to the view under the point |
| `pop\twindow\tx\ty` | Opens the menu under a point, lists its items (`✓` ticked, `·` without a sign, `(off)`) and takes `menu-<n>.png`, then closes it. A fifth field presses an item: `pop\tmain\t250\t117\tMove to>Easter`. `rpop` for a right click. A menu opened with `click` holds the driver, which reads no command until it is closed |
| `drag\twindow\tx1\ty1\tx2\ty2` | Drag |
| `scroll\twindow\tx\ty\tlines` | Scroll wheel |
| `type\twindow\ttext` | Inserts text where the cursor is (`\\n` for a line break) |
| `key\twindow\tcombo` | `return`, `escape`, `down`, `cmd+a`, `cmd+shift+s` … |
| `language\tde` | The language of the next start; without one, that of macOS again |
| `recordings` | Gives the copy a folder of its own for recordings, in place of the panel that asks for one |
| `toolbar\tmain` | The items of a window's toolbar, whether each is seen and how wide it is |
| `menu\tFile>Export Bibles…` | Presses a menu bar item, by its title in the language the copy runs in; `menus` lists them. What depends on the window in front is as it was when the menu was last opened by hand |
| `drop\tpath1\|path2` | What a drop on the window posts: the import sheet opens with these files |
| `open\tpath1\|path2` | What Finder sends when a file is opened with the app |
| `db\tcounts` | Library counts; also `n` (songs and Bibles only, cheap enough to poll), `songs`, `song:<title>`, `bibles`, `sessions`, `verseindex:<abbreviation>` |
| `indextime` | Times the song catalogue as at launch; `indextime\tfull` makes it again from nothing |
| `focus\twindow` | First responder, key window, whether the app is active |
| `hit\twindow\tx\ty` | The chain of views under a point |
| `size\twindow\tw\th` | Gives a window that size, the top left corner stays |
| `appearance\tdark` | The whole app in dark, or in `light` |
| `wait\tms`, `quit` | |

`send.sh` prints how long the app took to answer each command. The command
loop runs on the main actor, so **a command that takes seconds is the window
frozen for that long**. Follow an action with `wait\t50` to time the work the
action started.

## What to know

- **Use the real corpus.** `ExtraAssets/Songs` (73 000 `.tpsong`) and
  `ExtraAssets/Bibles` (70 Bibles). Copy what you import to a folder outside
  `~/Documents` first.
- **macOS permission dialogs block silently.** A copy that reads `~/Documents`
  raises "would like to access files in your Documents folder" and the read
  waits for the answer; a copy with the installed app's bundle id but another
  signature raises the app-data prompt and never finishes launching — and while
  that dialog is up NO copy with that bundle id launches, the unit-test host
  included. Never launch a differently signed build under
  `com.robyrew.TopPresenter`.
- **The copy has to be the active app** for clicks and keys to take the
  operator's road (`focus` says). Launched by `xcodebuild` it is not; `open -a`
  on the running copy makes it so. When it is not active the driver hands
  events straight to the views, which skips first-responder changes.
- **Open and Save panels cannot be driven** (they run outside the app's
  process). Use `drop` to feed files; exports that end in a save panel stop
  there.
- **Showing a verse or a song opens the output window over the screen** on a
  Mac with one display. Send `menu\tPresentation>Hide text` when done.
- `db\tcounts` counts every table and takes half a second by itself on a
  store with 1.7 million verses: a freeze recorded "during db counts" is the
  probe. Poll an import with `db\tn`.
