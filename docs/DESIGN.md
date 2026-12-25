# The design language of TopPresenter

What the interface is for, how it is laid out, which parts it is made of and how they behave. A new view starts
from here. A view that needs something else changes this file first.

## Who sits in front of it

One person at the back of a church hall, often a volunteer, in the dark, while the service goes on.

| Moment | What they do | What must never happen |
|---|---|---|
| Before | Put songs, verses, pictures and presentations in order; correct a text; choose the look | Losing work, hunting for a file |
| During | Step on; jump to the chorus; "sing 214 instead"; "Luke 2 from verse 8" within seconds; go black | Something wrong on the screen, or not knowing what is on it |
| After | See what was sung, bring in new songs, export | |

*During* decides every conflict between the three.

## Seven rules

1. **The slides are the interface.** What will be on the screen is drawn as it will look, large, and is itself the
   button. Everything around it is quiet.
2. **Red is what people see now. Blue is what comes next. Everything else is ink.** Something open in a list is
   grey, a switch that is on is grey, a chosen look has an outline in ink, and so has the part of a song that is
   being edited.
3. **Looking around changes nothing.** A click on a row opens it. A click on a slide makes it next. A double click,
   or ⌘⏎ in the search, shows it now. A click on the
   large picture or on the next slide opens the page it is on: the way back.
4. **Only five buttons change what people see**: Back, Show, Black, Hide text, Freeze, and the player of a video.
   A new look, corrected words or another number of lines are drawn at once in every small picture and reach the
   screen with the next Show.
5. **The output is always there.** The picture, what is next and the buttons have the same place on every page, so
   the hand finds them without looking. Who needs the width closes the column: the same is then at the foot of the
   page. On the page Live it always is, because the right side there belongs to the people who watch.
6. **One way in for each thing.** One search, one place for the look, one name for a thing. A button stands once on
   a screen. What is rare is in a menu, and the same menu opens with a right click.
7. **Nothing is lost without a question, and nothing asks without a reason.** What cannot be undone is confirmed;
   the rest is done and can be undone.

## The words

*Service*, not schedule or session. *Look*, not theme, layout or profile. *Presentations*, not custom slides.
*On screen*, not live. *Next*. *Show*. *Hide text*, not clear. *Room* for the screen people look at.
A button says what it does ("Add to the service"), never "OK". A sentence says what happened and what can be done,
without "please" and "error". No exclamation marks.

## The window

```
sidebar 200 │ list 240 │ stage │ output 372
```

| | |
|---|---|
| **Sidebar** | Library (Songs, Bible, Media, Presentations), Services (today's and the next two, then all), History. Later Studio. 200 to 320 wide. In a window under 1360 it closes by itself and opens over the content |
| **List** | What the page is narrowed with: songs, books, the order of a service, presentations. A filter field with + beside it, then rows; the edge can be dragged, 200 to 420. Media and History have none, and songs shown as cards need none either |
| **Stage** | The slides of what is open, under one header: 84 high, title 22 bold, facts, actions, one tile. 24 at the sides, 16 in a window under 1200 |
| **Output** | Header with the state and the Room menu; picture; what is on the screen; next; Back and Show; Black, Hide text, Freeze; below them the dock: a line for the sound that plays, the screens, the layers, the look and the slides, each with what is set, 34 high. A line opens with a click, and closes the one that was open. The edge can be dragged from 340 up to 640 while the page has room; 340 in a window under 1200 |
| **Bar** | In place of the column: 72 high at the foot of the page, with both pictures 44 high, the state, Back, Show, Black, Hide text, Freeze, a button that opens the lines of the dock, and the Room menu. While a video, a sound or the stream runs, a line of 40 over it. Narrower than 1080 the buttons are signs; narrower than 880 the next slide is its picture |
| **Toolbar** | Title and one fact; search; at the end the button that closes the right side. No other button by default |
| **Menu bar of macOS** | A panel 340 wide with the output, its buttons, the position of the slides and the windows of the pictures. Its sign shows black, frozen and hidden words |
| **Window of a picture** | The picture and nothing else; the name, a pin and the red button only under the pointer |

The smallest window is 1100 × 700. Settings, the song editor and the look editor are windows of their own: the
service goes on behind them.

## The parts

Views are put together from these. A part that is missing is added to `Views/Design`, not drawn in place.

| Part | For | Measures |
|---|---|---|
| `Stage`, `StageHeader`, `FactLine` | Every page | Header 84, hairline below |
| `ListColumn`, `ListRow`, `PanelHeading`, `FilterField`, `AddButton`, `ListOrGrid` | Every list | Row 44; 28 without a second line; field 30; heading 30, 11 semibold |
| `SlideCard`, `CueCard`, `SlideWall` | Slides in any number | Corner 9; ring 3 with a gap of 1; caption 24, for songs in the part's colour at 20 % |
| `SlidePicture` | A slide at any size, drawn by the code that draws the output | |
| `PartsRow` | The parts of a song | Chip 28, bar 4 × 14 in the part's colour, its key at the right. The one on the screen has a red ring. Without room for the names "V2", without room for those it scrolls, with what is next in view |
| `KindIcon` | What something is | A sign on 8 % ink. Never a colour |
| `inkMenu()`, `ColorWell` | A menu of values, a colour | The value in ink with its arrows; the well 38 × 22 |
| `EmptyStage`, `NothingFound` | A page with nothing, a filter with nothing | One title, one sentence, one or two buttons |
| `SettingRow`, `FilterChip`, `MoreMenu` | Options, narrowing, what is rare | Rows 32 apart. What narrows a list is in its menu; what is on stands over the rows as a chip with a cross |
| `LayerRow`, `FoldingSection`, `InspectorRow` | An editor: what can be chosen, and what it is set to | Rows 32, headings over their frames |
| `AddToServiceButton`, `AddToServiceMenu`, `draggedOntoServices` | The way from the library into a service | |
| `NoticesView` | What was done, what went wrong | At the foot of the stage, never over the output column |

**Buttons are of three kinds.** *Primary*: blue, one on a screen, 44 high in the output column and 32 elsewhere.
*Tile*: a ground of its own; for what holds the output, and lit while it is on. *Quiet*: everything else; a shape
only under the pointer. Buttons that do the same kind of thing are equally wide, and a button keeps its place when
what is chosen beside it changes.

**Slides on a stage** stand 2, 3, 4 or 5 beside each other, by the width there is (from 700, 1040 and 1400), 16
apart. ⌘+ and ⌘− take one more or one less, on every page. The page scrolls by itself only to keep what is on the
screen and what is next in view, and not after someone has scrolled.

**The search** (⌘K) lies over the list and the stage, never over the output column: whoever looks for the next song
can still press Show. Rows at the left, at the right the chosen one as it will look, what is in it, and its buttons,
always at one height. While it adds to a service a line at the foot names the service, what was added last, and
takes it back.

**An editor** is a window of its own with three columns: at the left what can be chosen, in the middle what it looks
like, at the right what is chosen. The song editor asks for *Save*, which is blue once something has changed; the
look editor saves as one goes and says so under its title. On the picture only the chosen box has corners and a
strong line.

**Books of the Bible** are named as the open translation names them, everywhere, or in the app's language for who
sets that.

## Colour

| Meaning | Light | Dark |
|---|---|---|
| On the screen: rings, words | `D4372C` | `FF453A` |
| On the screen: grounds under white | `D4372C` | `D4372C` |
| Next, and the one primary button | the accent | `4C8DFF`, as a ground `3B6AF0` |
| Frozen | `0A78B5` | `5AC8F5` |
| Not connected, missing | `FFB340` with `1A1206` on it | the same |
| Verse, chorus, bridge, pre-chorus | `56647D` `B36B00` `7A35B5` `08655B` | `A9B6CC` `FFB340` `C58BFF` `4FD6C8` |
| Second line | `5E5E66` | `A8A8B0` |
| Switches and sliders | `5F6368` | `85858D` |
| Stage, list, raised | `EDEDF0` `FAFAFB` `FFFFFF` | `161618` `1F1F22` `2C2C30` |

- The stage is the darkest ground, lists are one step up, what can be pressed is one more. In the light appearance
  the stage is the grey one.
- Words have a contrast of at least 4.5 to 1 on their ground. White never stands on amber.
- Colour is never alone: a word, a sign or a place says the same.
- Content is opaque. Only what floats over it is glass: the search and the notices. Liquid Glass from macOS 26,
  material with a hairline before it.
- The accent is one of four (blue, indigo, green, graphite), the one of macOS, or one's own. Red and amber are not
  offered: they mean something. The open row of a list is grey; who wants a colour there chooses it in Settings.

## Type, space, movement

- The system's letters. 22 bold for the title of a page, 13 semibold for headings, 13 for rows, 12 and 11 for second
  lines, 16 to 17 with a line spacing of 5 to 7 for what is read: verses, words in the editor. Numbers that change
  have figures of one width.
- 4, 8, 12, 16, 24. Corners 6 (small signs), 8 (buttons, fields, rows), 9 (slides), 10 (cards, large buttons), 12 (sheets), 18 (what floats).
- Movement answers something. 0.12 to 0.18 s for hover, press and choice, 0.28 s for what arrives or leaves. Nothing
  on the stage moves by itself. With Reduce Motion nothing moves.

## The keys

One hand is enough during a service: space, → or ⏎ show the next slide, ← goes back, B, H and F hold the picture,
1 to 9, C, P and G make a part of the song next, ⌘→ skips to the next item. In the Bible ⌥← and ⌥→ turn the chapter,
⌥↑ and ⌥↓ the book. They act when no text is being written.
No page takes the keyboard by itself. Every key stands on its button or in the menu, and all of them in
*Help ▸ Keyboard Shortcuts*.

## The states of the output

| State | What is seen |
|---|---|
| Nothing on it | The picture is empty, "Nothing on the screen", Next is offered |
| On screen | Red pill, red ring, the name of the part and "2 of 9" under it |
| Shown | The same in amber, when no screen is connected: nobody sees it. Slides keep the proportions of the last screen, 16:9 before the first one |
| Black, text hidden | The button is lit in ink, the pill says "Black is on". Show ends it |
| Frozen | Ice blue, the pill says "Frozen" and that people still see the older slide |
| Look or words changed since | "Update the screen" under the picture |
| The look has no background | A dark chequered ground behind the words: there the output lets the desktop through |
| The next verses do not fit | "Too long, drawn smaller" under Next |
| No screen connected | Amber, "Not connected"; everything can be prepared, nothing covers the app |
| End of the service | "End of the service" in place of Next, Show is grey |

## Room for what comes

None of this is built, and no button says otherwise. [MASTER-PLAN.md](MASTER-PLAN.md) has the order. The layout keeps
the place for it.

- **Several screens.** The line "Screens" in the dock opens small pictures, 56 high, with the name, a chain for
  "linked" and a state. A click opens the menu of one: look, on its own or linked, Black for this screen alone.
- **Studio** in the sidebar, once there is something in it: *Screens* (a card for each, and the table of looks),
  *Stream* (the picture on air, wide and tall side by side, scenes as cards with ⌥1 to ⌥5, destinations with their
  state), *Sound* (a fader, a meter, mute and delay for each input; one mix for the room, one for the stream).
- **Live** has the pictures over the whole page, under them scenes and sound at the left and the destinations at the
  right, and the chat as the right side of the window.
- **One editor** for looks and scenes. At the left what lies on the picture, in order, with the background at the
  bottom; in the middle the picture, wide or tall; at the right what is chosen; below, the looks there are. A layer
  that is linked has a chain, one with an own value in tall a sign that gives it back.
- **One chat** for all platforms: newest first, the platform on each message, a star, "On the picture". What a platform
  forbids is not offered for it.
- **Red stays one thing.** What goes out as a stream is "On air", with the same red, on the stream page and in one small
  sign beside the clock. It is never the same word as "On screen".

## A new view

1. Which moment is it for: before, during, after?
2. What is the one thing to press? That is its primary button. Most pages have none: the slides are.
3. Is there a part for it already?
4. What does it say when it is empty, when nothing is found, when a file is missing?
5. In German and Russian, at 1100 × 700? With 50,000 songs?
6. Light, dark, with more contrast, with Reduce Motion, with the keyboard alone, read aloud by VoiceOver?
