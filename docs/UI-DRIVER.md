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
scripts/ui/build.sh                              # after every source change
scripts/ui/start.sh &                            # the session; ends on `quit` or 20 idle minutes
open -a "$TP_UI_WORK/dd/Build/Products/Debug/TopPresenter.app"   # make the copy the active app
scripts/ui/send.sh 'windows' 'shot'
```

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
| `shot` | A PNG of every visible window in `$TP_UI_WORK/ui/` (`shot-<n>-<window>.png`), one pixel per point |
| `windows` | Lists the app's windows |
| `click\twindow\tx\ty` | Click. `dclick` double, `rclick` right, `vclick` straight to the view under the point |
| `drag\twindow\tx1\ty1\tx2\ty2` | Drag |
| `scroll\twindow\tx\ty\tlines` | Scroll wheel |
| `type\twindow\ttext` | Inserts text where the cursor is (`\\n` for a line break) |
| `key\twindow\tcombo` | `return`, `escape`, `down`, `cmd+a`, `cmd+shift+s` … |
| `menu\tFile>Batch Export...` | Presses a menu bar item; `menus` lists them |
| `drop\tpath1\|path2` | What a drop on the window posts: the import sheet opens with these files |
| `open\tpath1\|path2` | What Finder sends when a file is opened with the app |
| `db\tcounts` | Library counts; also `songs`, `song:<title>`, `bibles`, `sessions` |
| `focus\twindow` | First responder, key window, whether the app is active |
| `hit\twindow\tx\ty` | The chain of views under a point |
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
  Mac with one display. Send `menu\tPresentation>Clear Output` when done.
- To find where a freeze is: `sample <pid> 5 -file out.txt` while a command
  is not answering, and read the main thread.
