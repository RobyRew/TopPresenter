# TopPresenter — Agent Guide

> This file is the single source of truth for any AI agent working on this codebase.
> Read it in full before making any changes.

---

## Project Identity

| Field | Value |
|-------|-------|
| **Name** | TopPresenter |
| **Platform** | macOS 15.7+ |
| **Language** | **Swift 6 language mode** (SWIFT_VERSION 6.0, default MainActor isolation + approachable concurrency), SwiftUI, SwiftData |
| **Xcode** | 26.3 (17C529) — CI builds on macos-26 with the SAME version; never let CI drift to an older major (it silently ignores Swift-6-era build settings) |
| **Repo** | https://github.com/RobyRew/TopPresenter |
| **License** | Apache 2.0 (see `LICENSE` + `NOTICE`) |
| **Current version** | `1.0.1` (next; `1.0.0` released 2026-09-20) — the line is `1.0.x`; betas are `1.0.x-beta.N` from the `beta` branch |
| **Author** | Cosmin Calin / RobyRew |

---

## Architecture Overview

```
TopPresenter/
├── TopPresenterApp.swift    @main — two WindowGroups (main + presentation-output), menu commands
├── Core/                    state and rules, no drawing
│   ├── AppState, AppCommands (menu bar + all Notification.Name constants), AppNotices, Constants
│   ├── PresentationManager  @Observable — the look, what is live, black/freeze/clear; its parts are
│   │                        in Layout/, Themes/ and Output/
│   ├── LibraryManager       @Observable, one per window — what is selected in each module
│   ├── OpenedFiles          @Observable, one — files that are shown without being in the library
│   ├── HistoryStore         what was shown, in a store of its own; HistoryExportService
│   ├── Song*                SongFacts, SongVersionEditing, SongEditSession (the editor's logic),
│   │                        SongSections (kinds + labels), SongSlides (a song cut into slides),
│   │                        SongLineMarkup (chords and repeats as text)
│   ├── Layout/              LayoutModels (LayoutProfile, boxes, backgrounds), TextStyles, SlideFont, BoxSources
│   │                        (SlideValues: all that a box can show), SlideLook (reading a look),
│   │                        PresentationManager+Layout (changing it, undo), LayoutObservation
│   ├── Themes/              Theme + ThemePayload, wearing and combining, ThemePackage (.tptheme)
│   ├── Stream/              StreamStudio (joins the rest), StreamEngine, StreamPainter, PictureComposer, PictureEncoder,
│   │                        RTMPSender, Broadcast, StreamDestination, StreamRecorder, Cameras, Scenes, MovingPictures;
│   │                        sound: SoundDesk (what the operator sets), SoundMixer, ChannelStrip, MasterChain,
│   │                        Spectrum, SoundMonitor (headphones), SoundTap (the app's own players)
│   ├── Live/                accounts and what they tell: LiveAccounts, LivePass (sign-in, renewal), YouTubeLive,
│   │                        TwitchLive, KickLive, Audience (viewers), Polls, LineStatistics (how good a line is)
│   ├── Chat/                ChatMessage, YouTubeChat, TwitchChat (reading), ChatDesk (one list, answers)
│   ├── Cameras/             CameraDesk (which there are, places, connection), CameraControl (what every camera
│   │                        can be asked), ViscaCamera, OnvifCamera, UsbCamera, RtspCamera (picture over the
│   │                        network), CameraLook (framing and colours made here), CameraSearch, CameraPad
│   ├── Output/              Cue + Cues (what is next, and the buttons that show it), LiveContent, LiveBible,
│   │                        VerseSlides (a chapter cut into slides), OutputDisplays, OutputWindow,
│   │                        SlideTransitions, VerseFitter, BackgroundMedia, MediaBookmark,
│   │                        PresentationHistoryRecorder
│   ├── Persistence/         BibleNavigator, CurrentSong, SQLiteDatabase, StoreRecovery,
│   │                        SwiftDataModelBridge (Core Data beside SwiftData)
│   ├── Search/              SearchIndex (@Observable, app-global) + SearchIndexBuilder, SongCatalog
│   │                        (the song index on disk), TokenIndex, PaletteSearch, PaletteTarget,
│   │                        BibleReferenceParser, SongPriority
│   └── SlideTokens/         {{…}} data in slides
├── Models/                  all @Model (SwiftData)
├── Services/
│   ├── Import/              ImportCatalog → ImportScanner → ImportCoordinator; ImportRun, SongImport,
│   │                        BibleImport, BibleBulkWriter, SongMatch/DuplicateResolver, one importer
│   │                        per format, the readers they share (XMLTree, HTMLText, ZipArchiveReader,
│   │                        CompoundFile, TextFileDecoding)
│   ├── Export/              ExportService, TopPresenterFormat
│   ├── Library/             LibraryTaskRunner (one long job at a time), LibraryMaintenanceActor, SongFactory
│   ├── Media/ Audio/ Video/ MediaPresenter is THE one way a MediaItem goes live
│   ├── Sessions/            SessionService (resolver registry), SessionRunner, SessionArchive
│   ├── Presentations/       PowerPoint and PDF files as they were made: OpenXMLDeck, BinaryDeck (reading),
│   │                        Deck (what was read), DeckOutlines, DeckLettering, DeckPainter (drawing),
│   │                        DocumentPages (one door for both), DeckSlides (into slides of the app)
│   └── Slides/              SlideDecks (presentations made of slides), SlideDeckArchive (.tpslides)
└── Views/
    ├── Design/              Palette (colours), Buttons (.tile .primary .show .quiet .iconTile …), ListParts
    │                        (ListAndStage, ListColumn, ListRow, GridTile, FilterField, PaneDivider, EmptyStage),
    │                        Stage (StageHeader, StatusPill, KeyCap, ActionTile), SlideCard and SlideWall (slides
    │                        drawn as the room sees them), SheetFrame, Surface (corners, motion, floating surface)
    ├── Main/                MainControlView (sidebar, page, output column), MainToolbar, MainCommandHandlers,
    │                        SidebarView, QuickSearchPalette (⌘K), VirtualList, WindowTitle, NoticesView
    ├── Output/              OutputColumn (on the screen, next, Back/Show, Black/Hide text/Freeze), OutputDock
    │                        (lines that open: stream, sound, screens, layers, look, slides), OutputBar (the same
    │                        at the foot of a page), OutputKeys (the keys), ScreenSetup (the menu "Room", the
    │                        positions), ScreenView (also of a picture in a window), ScreenTiles, LayerStack
    ├── MenuBar/             MenuBarPanel (the output in the menu bar of macOS)
    ├── Studio/              ScreensPage, LayerControls; LivePage (the control room) with SceneCards, StreamCards,
    │                        LiveGraph, LiveChat, PollViews, LiveSettings, DestinationEditor; CamerasPage,
    │                        CameraSettings; SoundPage (strips), SoundDetail (one input), SoundParts
    ├── Service/ Songs/ Songs/Editor/ Bible/ Media/ CustomSlides/ History/ Import/ Settings/ Updates/
    └── Presentation/        PresentationOutputView (the projector), SlideBoxes, MediaBoxViews, ThemeActions,
        │                    BoxActionsMenu, TextBoxEditOverlay
        └── ThemeEditor/     LookEditor, EditorCanvas, BoxList, BoxInspectorTab, PresenterTabs, TextLook
```

---

## Key Architectural Patterns

### State Management
- **`@Observable`** on `AppState`, `PresentationManager`, `LibraryManager`, `AudioPlayerManager`
- Objects injected via `.environment(...)` at the top level in `TopPresenterApp.swift`
- **Never use `@EnvironmentObject`** — this project uses the newer `@Observable` + `@Environment` pairing

### Command Routing
- All menu bar actions post `Notification.Name` (all defined in `AppCommands.swift`)
- Views subscribe via `.onReceive(NotificationCenter.default.publisher(for: ...))`
- **Do not call `PresentationManager` methods directly from commands** — always go through notifications

### SwiftData
- All persistent models are `@Model` classes in `Models/`
- Schema version: `SchemaV2` (the app opens `Schema(versionedSchema: SchemaV2.self)`). Future schema changes must add a new `VersionedSchema` type; a change that needs a real migration stage also has to pass `migrationPlan:` to the container (see “Migration plan” below: the plan is not wired today, so a stage added to `TopPresenterMigrationPlan` alone does nothing)
- `LibraryManager` caches sorted verses in `cachedSortedVerses` — refresh by calling `refreshCachedVerses()` via `selectedChapter.didSet`

### The look: what it is and how it is kept
- **A look has three parts**, and a theme is exactly these under a name (`ThemePayload`): `commonText` (`CommonText`: font, size, colour… of every text), `background` (common to all presenters) and `profiles` (one `LayoutProfile` for "bible", "song", "text", "media"). `pm.fontSize` and the like are `commonText`'s, by dynamic member lookup
- **A presenter can wear a theme of its own**: then its layout carries that theme's text (`LayoutProfile.text`) and background. Read text settings with `pm.text(for: key)` and change them with `setText(for:)` / `textBinding(_:for:)`; those go to the presenter's own when it has them, else to the common ones. A control that writes `pm.fontSize` directly changes the other presenters
- **Reading is `SlideLook`'s**: `pm.look(in:)` (the current one), `pm.previewLook(in:)` (with the theme the pointer rests on), `pm.outputLook` (of what is live, as it was when frozen). Every view that draws a box, the output included, takes one of the three and asks it for frame, style, source, visibility, background and transition. There are no `output…` or `frozen…` accessors any more: a new part of a look is read once, in `SlideLook`, and is frozen and previewed with the rest
- **Saving is debounced for all of it**: `lookChanged(_ part:)` marks a part, `storeLookNow()` writes the marked parts 0.3 s later, at the end of a drag in the editor, when the app goes to the back or quits (`startWatching()`), and in `deinit`. A test that reads the stored values back calls `storeLookNow()` first
- Settings that are no look (`videoLoopsByDefault`, the display, the window level) keep `didSet { defaults.set(…) }`, on `self.defaults`, never `UserDefaults.standard`. No `@AppStorage`

### The output: one way in, one way out
- **`put(_:history:)` is the one way onto the output.** Every `show…` makes a `LiveContent` (a `LiveSource` and the `SlideValues`) and ends there. What is live is said by `liveContent.source` alone: the Bible anchor, `liveSongID`, `liveCustomSlideID`, `liveDocument` are read out of it. They used to be seven values beside the content, each cleared by whoever thought of it
- **⌘⎋ stays in force until something is shown or the operator says where**: `chosenDisplay`, "Move" and "Black" of the lost-display question end it (`showOnTarget()`). A cable does not
- **Everything that is asked of the output raises `request`** (`nextRequest()`): a show, black, clear, hide. What takes time (a slide with `{{url:…}}`) keeps the number it was asked under and comes to nothing by a later one. The session runner and the slide editor both go through `presentCustomSlide(…, context:)`; `pm.isResolvingSlide` is the only such flag
- **A hidden window gets its content 60 ms later** (`staged`): it has to have drawn itself once, empty, for the transition to be seen. `nextContent` is what is live or about to be; ask that when the question is "is it mine?". The next show, clear and hide drop what is staged; black and freeze mount it first
- **An edit is not a show**, and nothing but Back, Show, Black, Hide text and Freeze changes what people see. A corrected slide waits in `correction` (and is put into `hidden` under "Hide text"), a changed look, the interlinear grid included (`HeldLook.showsInterlinear`), is told by `isOutOfDate` (the live slide is drawn with `shownLook`, the look it was shown with): both reach the screen with the next Show or with "Update the screen" (`updateScreen()`), which plays no entrance, leaves black and a hidden window as they are and says nothing to the history. Under black corrected words are taken at once: nobody sees them change. `refreshLiveSong(_:)` finds the slide with `[SongSlide].place(of:)`, as the session runner does: by rules of its own the output stood on another slide than the session, and → left lines out
  - **Only what people see makes a slide "changed"**: `correct(_:)` leaves out where the slide stands in the song (`SlidePlace` holds the words sung after it), and its number unless a box or a layer says it (`tellsPlace`). It compares `SlideValues.asSeen`, and the stream draws that. A chorus was corrected, and the verse on the screen was "changed since it was shown". The button for it is on the line of the live slide (`UpdateButton`), in the column and in the bar
  - A correction does not look at `request`: black and hide raise it, and they are pressed to hide the mistake that is being corrected. `put` and `clearOutput` cancel it instead
  - `refreshLiveSlide(_:title:subtitle:content:context:)` is the same for a text slide, `SessionRunner.textChanged(of:)` its way from a session. Being the current item of a session does not mean being on the output. The editor in Slides saves while one types and therefore sends nothing: half a word would be on the projector. There Show is pressed again
- **A slide that is still being filled in** (`{{url:…}}`) is dropped by `dropPendingSlide()`: whatever a session puts on next calls it, also a sound or a blank over a black output, which ask nothing else of the output
- **`lastChange` is set before `withAnimation`, never inside it.** A view that goes plays the transition it had when it was last drawn: set in the same block, it went with the effect of the change before (measured in a small program)
- **Every effect is one modifier type, `SlideEffect`, always inside `.asymmetric(…)` and always with `.animation(…)`.** A view keeps the TYPE of the transition it was inserted with: where effects had types of their own, a slide that was cleared went as slides change (measured; `everyEffectIsOneType`). A new effect is a case in `SlideEffect` and a line in `transitionOptions`, never another modifier, and no part of the chain may be there for some effects only
- **What must go at another moment than it was drawn for is not a transition.** The black under a slide that comes out of black is an opacity with `.animation(…delay…, value:)`: a removal transition goes as it was when the view was last drawn, which is when the black came
- **Black**: `isBlackScreen`. Everything stays mounted behind it and is unseen (`isUnseen`: opacity 0), so that a video does not begin again. A show takes the black away and comes as `.appear`, with a black under it until it is there (`isShownFromBlack`). `clearOutput(thenBlack: true)` is the "clear to black" action, with nothing in between
- **Freeze** keeps `HeldLook` (the whole look, open backgrounds, transposes, zooms). `pm.show…` refuses while frozen; `Cues.show` ends the freeze first, because what the operator shows is to be seen. A sound changes nothing to look at and leaves it. Clocks in boxes go on. A clear ends it
- **Clear** animates out, and only then does the window go back to waiting (`settle()`): hidden on the operator's own display, shown with the background on another. ⌘⎋ (`hideOutputNow()`) takes the window off at once and leaves everything live; `isPutAway` says so (`isHiddenByOperator` keeps it hidden through displays that come and go, until the next show). `OutputState` asks for it before black. "Show again" is `ShowAgainButton` → `pm.showAgain()`, which answers no question about a display; menus choose between it and "Take off the screen" by `pm.isAway`
- **"Hide text" is a clear that can be taken back**: `hidden` keeps what was live, `showHidden()` puts it back (not a video), and what follows is still counted from it. A video, a photo or a page goes too: only the background stays

### What comes next (`Core/Output/Cues.swift`)
- **There is one output, so there is one "next"**, `cues.next`, in every window and on every page. It is the slide after the one on the screen, or the one that was chosen (`choose`). Opening a song, a chapter or a service, scrolling and searching never change it; with an empty screen a page may `offer` its first slide
- **A `CueSource` says which slide it is** (a place in a service, a slide of an arrangement, verses, an own slide, a page of a file) and `cues.cue(_:)` how it looks. A new kind of content is one case there, with `present`, `slide(beside:by:)` and `cue`; the column, the keys and the menus need nothing else
- **Only `cues.show`, `showNext`, `showPreceding` and `toggleHidden` put slides on the output.** A page calls `choose` on a click and `show` on a double click. The runner of a service is asked by `Cues` alone
- `following` after the last slide of a song that was not planned is the place where the service goes on (`due`); after the last one of a service it is nil, and the button says "End the service"
- **A slide is never known by its number alone.** Lines on a slide, the size of the letters and an edit cut a song or a passage into other slides while one of them is on the screen or chosen. What follows is `[SongSlide].following(_:)`: the first slide with a line that was not sung; of a passage, the first with a later verse (`SessionRunner.slides(around:)`). A chosen slide is found by its words (`chosenSlide`) or its first verse (`chosenVerse`, `pm.cutAnew`), in a service too
- **Own slides and files follow the order of their page.** `row` is that of the one on the screen, `chosenRow` of the chosen one: with one list, choosing something elsewhere took the neighbours of the live one away. A page tells of moved, new and removed ones with `cues.reorder(_:was:)`, both times with ALL of them whatever the filter shows: a row that was the whole page becomes the new page, any other only changes its order. A screen that goes round by itself has its row changed the same way (`OutputScreens.reorder`): a deleted slide that it shows or began with stays in the row for its place and is in `gone`, which goes along from slide to slide. Deleted ones and sounds are passed over
- **Black and sounds of a service change no `liveContent`**, so `pm.shows` (goes up with everything that is put on the output) says whether the service was the last to act: `SessionRunner.silentAt`. Without it the verse under the black decided what follows
- The runner knows its item by id (`itemID`). A file that replaces the service keeps the items that are still in it, and an item whose content is gone is refused by `show` with a notice; it returns false and nothing moves
- `cues.exchange(_:)` is `choose` for the same place in another translation: what was only offered stays that
- What it reads from the store is kept (`rows`) and let go of on `.libraryDidChange`: the next slide is asked for many times while a window is drawn

### Files that are only open (`Core/OpenedFiles.swift`, `Views/Main/OpenedPage.swift`)
- A song, a Bible, slides, a PDF or a PowerPoint file from Finder or "Open a file…" (`.openFiles`) is read into **a store of its own** (`OpenedFile.container`, a folder in the temporary directory) with the same importers. The library is not written to until the operator presses a button of the page; then the file goes through `LibraryTaskRunner.startImport` like any other
- Its first slide is `choose`n, never shown. Closing takes it away from "next"; one that is on the screen stays, and its store lives on in `leaving` until its last slide is gone
- `Cues` finds rows in the library first and then in `guests()`. Whatever reads a store for a cue has to take the row's own context (`home(of:)` for verses) and not the one of the library
- The pages of the library are used for them, with `library` and `modelContext` of the file in the environment and `\.isOpenedFile`: what edits, deletes, adds to a service or lists other rows of the library is left out there. A new button of that kind has to ask for it too
- `standing` says what the library has of the file, by the same comparison an import makes (`SongMatch`, `BibleContentDigest`, `contentDigest` of slides). It is asked again on `.libraryDidChange`; reading an opened file must not post that notification
- The pictures of slides lie in `SlideMedia`, for opened files too, under an id that is not the one in the file (`isNew`). `isNew` gives the slides ids of their own too
- Looks, services, pictures, folders and more than `OpenedFiles.most` files go to the import sheet

### The output's window and its display
- `OutputWindow` has the window (`WindowIdentifiers.presentation`): level, frame, showing with `orderFront`, hiding with `orderOut`, never `dismissWindow`, never opaque. macOS may open that of the last time again beside the one opened at launch: `closeDuplicates()`
- The window stays transparent (alpha 0) until `outputWindowOpened(_:)` has placed it on its display, so that it is not seen anywhere else first
- `OutputDisplays` decides where it belongs and has no window: `target` = where it is held > the chosen display > the last one connected. A display is known by its UUID (`OutputDisplay.id`), never by its place in `NSScreen.screens`, which changes with every cable
- **What is drawn or cut for the screen asks `displays.picture`, not `target`**: with no display for the output, `target` is the laptop, and slides made for its proportions stand differently on the projector. `picture` is then the size of the last display there was (`pm_lastOutputSize`), else 1920×1080
- **"On screen" (red) needs somebody who can see it**: `pm.isSeen`, `liveColor` and `liveWords(_:)` give the colour and the words. Without a display for the output a slide is "Shown", in amber
- **A display that goes or comes**: `update(isShowing:)` answers with a `Step`, and `pm.displaysChanged()` does it. macOS announces one change several times; the steps are the same the second time. `ask` hides the output and asks (`prompt`), and moves nothing before the answer: on the display that is left the output would cover the app and the question. The first display for the output takes it without a question, whatever is set (`hadNone`): held on the laptop, the next slide covered the app. A further one never takes a running output by itself, `moveToAvailable` included: only its own display takes it back, or any projector when it had to go to the operator's display. Hiding the words keeps the display (`emptied()`), choosing one lets go of it (`release()`). A change of their order is no new display
- Tests plug displays in and out through `TestDisplays` (`OutputTests.swift`)

### Several screens and layers (`Core/Output/OutputScreens.swift`, `Layers.swift`)
- The Room is the output described above. Every other screen is an `OutputScreen`: a name, a place (nowhere, a display, the stream), a look for each presenter
  (`looks`, by profile key; a missing one means "as in the Room"), and either linked to the service or with content of its own (`OutputScreens.Own`: a cue that goes on by itself every `pace` seconds)
- `pm.screens.shown(on:)` is the only answer to "what does this screen show": the slide, the look, black or not. `ScreenView` (window), `ScreenPicture` (small) and `StreamPainter`
  all draw from it. A linked screen changes with Show, like the Room; looks are taken over with the next slide (`dress()` at once, for a scene)
- `ScreenWindows` makes the windows as `NSPanel`s that never take the keyboard. They are not SwiftUI scenes: SwiftUI opens those again after a start on any display. The hosting view has no
  safe area and no size of its own: after a change of the content the title bar was taken off the picture a second time. It is a subview of the content, never the content itself: there it
  sets the smallest size of the window to nothing
- **Every picture can be in a window of its own**: the Room, a screen, each shape of the stream. That is no place but something it has besides (`OutputScreens.inWindows`, by the id of the screen or
  `Layers.room`), so a screen can be on its display and in a small window too. `PicturePanel` keeps the proportions of the picture, never takes the keyboard, remembers its frame, and has
  buttons only while the pointer is over it. "On top" is one level over the output. `PictureInWindow` draws a stream with `EnginePicture`, what the encoder gets, while the engine runs
- **Where the slides lie** is `pm.position` (`OutputWindow.Level`); nothing sets `window.level` itself, or the windows of the other screens stay where they were. `.floating` is "Just under
  PowerPoint": over other windows, and `SlideShows` puts the output under the slides of PowerPoint, Keynote or Impress while these cover the whole display. It reads the list of windows
  twice a second, which needs no permission as long as nothing asks for their names. `.window` covers no display: the Room is in its window, and `hasScreen` counts it as seen.
  The other screens keep the last position that covers a display (`covering`), and `.floating` has the level of `.alwaysOnTop`: every display has a menu bar, and it lay over the slides
- A `Layer` is one box taken out of a look, with the letters it was made with, and lies over every slide until it is switched off. `Layers.on` says for each screen which ones are on;
  `Layers.room` is the id of the Room in it. Black covers layers
- In a view builder never write `let slide = look.map { $0.withNext(slide) } ?? slide`: the closure reads the name that is being defined. In a function the compiler refuses it, in a view
  builder it compiled and the page of the screens crashed when it was opened. `SlidePicture.filled` does it in a function

### Cameras, sound and the stream (`Core/Stream/`)
- No library: RTMP(S) over `Network.framework` (`RTMPSender`, `RTMPMessages`), H.264 with VideoToolbox (`PictureEncoder`), AAC with `AVAudioConverter` (`SoundEncoder`), pictures laid over each
  other with Core Image on Metal (`PictureComposer`)
- `StreamEngine` has two clocks, one for pictures and one for sound, off the main thread. For every `StreamShape` (wide, tall) there is ONE encode, handed to all destinations and the recording
- **A drawing may never end** (seen with a film that began again: `docs/AUDIT.md`). Everything that draws belongs to one `StreamEngine.Drawer` (queues, clock, what is under way). `startAnewIfStuck`, on a queue of its own, gives a drawing two seconds, then puts another `Drawer` in its place; `PictureComposer.startAnew` takes a new `CIContext` and pool, and `PictureSource.forget()` drops the pictures that were in it. Whatever the watch calls must not take a lock that is held during a drawing. Never wait for the graphics chip on the main actor, and take `PictureComposer.sharedContext` anew each time instead of keeping it
- A panel that is needed during a service ("Open a file…", the folder for recordings) goes through `NSSavePanel.answered()`, never `runModal()`: that keeps "Show" from being pressed until it is answered
- **Films are played by `FilmPlayer` and nothing else** (see "Video"). **Lists of cameras and microphones are asked for off the main thread** (`CaptureDevices.read`): the first time took two seconds.
- **Films are read in the decoder's own format** (`VideoPicture`, 420v; the only place with an `AVPlayerItemVideoOutput`). Asked for BGRA, macOS turns every picture on the thread that asks. What the pages show of the mixer (`levels()`, `masterState()`, `watchedSound()`) is a copy under a lock of its own; the mixer's lock is held for a whole block
- `StreamPainter` (main actor) takes a screen apart into `PicturePiece`s: words are drawn once with `ImageRenderer` and kept until they change; cameras, videos and GIFs are handed on as
  `PictureSource`s that the composer asks for each frame. `ImageRenderer` asked to draw NOTHING gives the picture it drew before (macOS 15): there is always a colour under it that is too faint to be seen. It follows the model with `withObservationTracking`; a clock paints again on the full second or minute
- Secrets (`StreamKeys`): `isThere(_:)` for "has it one", `await secret(_:)` to read. Never `read` on the main thread: after every update macOS asks the person first, and it waits
- `Broadcast` holds destinations and one task for each: connect, send, connect again after 1, 2, 4 … 30 s. A refusal on the first attempt ends it with the platform's words; after it was live
  the same refusal is tried again, because platforms hold an old connection for a while. One destination never waits for another. `changed` is said once for all lines that begin together: the studio stops drawing the shapes nobody is sent.
- **Stream keys are only in the keychain** (`StreamKeys`), never in the settings, never in a log. `Broadcast.hasKey` remembers which exist: every drawing of the page would ask the keychain.
  macOS asks the person before a new version reads an old key, for as long as nobody answers: read with `wanted(_:)`, which ends with the task and joins a question that stands already, and never on the main thread
- `StreamStudio` joins them: it starts drawing when something is sent or recorded and ends it afterwards, keeps the Mac awake, says when nothing was heard for 20 s, and is asked before the app
  quits. The size of a shape that is on the air does not change: platforms end a stream when it does
- `SoundDesk`: the app's own players (`SoundTap` on each `AVPlayerItem`) and microphones. The C callbacks of the tap are written in a function that belongs to no actor: inside a `@MainActor` one they belong to it too, the player calls them on its own thread, and Swift ends the app. **Microphones go only into the stream**, never to the loudspeakers: in the hall they whistle.
  They are heard on this Mac only while "Listen" is on (`SoundMonitor`, meant for headphones). `AudioPlayerManager` plays with `AVPlayer`, because `AVAudioPlayer` cannot be tapped
- Sound and pictures go by the clock of the Mac, never by counting. What a busy Mac did not mix within half a second is silent (`SoundMixer.missed`): mixed late, it falls behind the pictures for the rest of the stream
- The way of a sound: channels and trim → low cut → gate → equalizer → softener → compressor (`ChannelStrip`, one for each input) → pan, fader, lowering while somebody speaks (`SoundMixer`)
  → loudness (LUFS, up to 12 dB slowly), limiter (`MasterChain`). The limiter looks ahead: what comes out is `mixer.delay` older than what went in, and the engine writes that time on it
- The engine reads the mixer 0.12 s behind the clock. A piece that comes later than that is put after its place, and what follows with it (`Source.behind`), until its sound was in time for ten seconds:
  a busy Mac gives the sound of a film later and later, and thrown away it left the stream silent for the rest of the film
- `SoundTap` keeps what the player reads before it plays until the clock of the player runs (`give`): a clock that stands says no time
- The curve on the page of an input is calculated from the same `Biquad.Shape` that filters the sound. `SoundTests` compare both, and the loudness with the tone of EBU Tech 3341
- Two parts of ONE stored tuple cannot be handed to nested `withUnsafeMutableBufferPointer`: it compiles and ends the program (exclusive access). Left and right are properties of their own
- Cameras are `Layer`s (`.camera`), behind the words or over them. `CaptureDevices` reads the list only in `watch()`, and macOS is asked for access only when the operator chooses "Allow cameras…"
- An `OutputScene` is a set of layers, looks, "without words" and places of cameras, put on wide and upright with one click. It belongs to no screen
- **The page "Live" (`LivePage`) is the only place for the state of a stream.** One choice, all platforms or one of them, goes through cards, chat and questions. The output column shows only
  `LiveStrip`: a line with state, viewers and level that opens the page. No second chat or mixer belongs there
- The right side of every page is the output column; the button at the end of the toolbar (⌃⌘I) puts the bar at the foot (`OutputBar`) in its place. The output is never gone. The page Live has the chat as a SECOND
  sidebar before that column (`LiveSide`, `ChatButton` in the toolbar, ⌃⌘C). `RightSide.Room` shares the width: the page keeps 520 (760 with the bar under it: its buttons need them), the chat 280 to 480, and where three do not fit the output goes to the foot. Open or
  closed is kept per window; the stored value is only what a new window begins with
- **What decides over a layout is measured with `onWidthGiven`**, not with `onGeometryChange` on the row itself. That says the width the content TAKES. With the bar at its foot the page of the stream was wider than a
  narrow window, so it put the column in place of the bar, was narrow again, and changed without an end (2026-12-25, found by driving the app; no test had a window)
- **The page Sound is a list of lines** (`SoundLine`): the mix first, then each input, with name, level, volume, headphones and off at the same places. A line opens under itself, one at a time (`MixDetail`, `InputDetail`):
  what it is (`StripStart`), then Tones / Noise and peaks / Input. The page Live has the same lines, shorter (`SoundSummary`). No upright strips: with two inputs they left most of the page empty
- **What is put into the column is put into the bar too.** `RunningLine` over it has the player of a video, the sound and the stream while there is one; `DockButton` opens the lines of the dock; `LiveWords` has "Show again"
  and "Update the screen", `NextWords` the way back, "Too long" and "End the service". The bar and the right side belong to the window and not to the page: inside the page ⌘K and the notices lay over Show and Black
- With the position "In a window" the Room's window IS the output: it is opened and closed by `hideOutputNow()`, `answer(.move)` and `position`, and is not among `OutputScreens.picturesToChoose`
- `StreamTests` record a film with the engine. Sending is tried with `scripts/stream/server.py`, a small RTMP server that writes what it is sent into a file

### Platforms: viewers, chat, questions (`Core/Live/`, `Core/Chat/`)
- `LiveAccounts.rights(_:)` says what a platform allows with what it was given (a key of YouTube only reads). A button for something it does not allow is not drawn; the reason stands there in words.
  Kick gives viewers and title to a program on a Mac, but no chat; Facebook, Instagram, TikTok and Telegram give nothing without an approval of the app
- The operator registers the app at Google, Twitch and Kick and enters its id: this repository is public, and a secret in it would be everybody's. Passes and secrets are only in the keychain
- Sign-in is the device flow: a code, typed on the platform's own page. `PassKeeper` renews a pass once for all that wait: Twitch's renewal can be used a single time
- YouTube has 10,000 units a day. Chat is asked every 5 s, 10 s while it is quiet, viewers every 30 s, and only while the stream runs or somebody looks (`Audience.watch`)
- **No message or question of another platform on a picture that goes to Twitch or TikTok** (`StreamStudio.refusals`): their terms do not allow a joined chat in the picture
- A `Poll` is asked where a platform has polls (`.own`); elsewhere votes are numbers in the chat (`.counted`), one for each author, the last one counts. YouTube's has no end: the app closes it

### Cameras that are moved (`Core/Cameras/`)
- `CameraControl` is what every camera can be asked; `CameraPowers` says what this one can do, and the page draws nothing else. VISCA over UDP, TCP or with Sony's header, ONVIF, and UVC over USB
- A camera without a motor is moved in its picture (`Framing`, `Grade`): the same stick, the same places
- `CameraDesk.pull(_:)` takes what the stick wants at the moment. Commands are sent one after the other, newest first, and letting go is always sent: a lost stop is a camera that keeps turning
- A place (`CameraPreset`) is kept in the app, with a picture, a name and, if wanted, light and colours. It holds a position where the camera tells one, otherwise a number
  in its memory: the lowest one no other place uses, whatever the order of the cards is
- The arrow keys belong to Show and Back everywhere, also on this page
- No camera was attached to the Mac this was written on. `CameraTests` answer as the papers of VISCA, ONVIF and UVC say; a real camera may differ

### Auto-fit font cache: keyed, QUANTISED, and evicted oldest-first
- `VerseFitter.size(…)` binary-searches text layout, so a miss costs a fistful of `boundingRect` calls (each also building an `NSFont` and a paragraph style). It is keyed per request, not a single slot — as one slot, two auto-fit boxes on screen made every call miss and overwrite the other's entry
- **The key is quantised**: box dimensions to **1 pt**, cap and padding to 1/4 pt, line spacing to 1/100. Continuous values made every frame of a gesture a fresh key. Measured: resizing a box **4.4 → 1.6 ms per delta**, a 40-delta resize **177 → 65 ms**, a size-slider drag **160 → 80 ms**, one cold fit **13 → 8.5 ms**. Moving a box was always cheap — `rect(in:).size` depends on width/height, not x/y — so this is about resizing and sliders
- Quantisation is only sound because it rounds in the **safe direction**: box and cap DOWN, padding and line spacing UP, and the search then measures the QUANTISED geometry. A reused fit therefore always belongs to a box at least as tight as the real one, so it can never cause overflow. Keep that direction if you touch it
- The search stops on **precision** (`hi - lo > 0.125`) rather than a fixed 16 iterations — an eighth of a point of font size is invisible and it saves about a third of the measurements per miss
- Eviction drops the **oldest quarter**, never `removeAll`. Clearing wholesale meant one resize gesture's junk keys evicted the entries the live output was using, and the next frame re-measured them (2.17 ms for a key that had been hot moments earlier)
- Locked by `AutoFitCacheTests`: determinism across managers, sub-point requests sharing an answer, monotonicity in box height (the safe-direction property), bounds, and a hot entry surviving 600 new ones
- Counting how many verses fit uses the same measurement: `pm.verseBoxMeasure` (`VerseBoxMeasure`) has the style, the box on the target display and the theme's way of putting verses together

### Bookmarks & security scopes
- `resolveBookmarkRefreshing(_:)` returns the URL **plus a rebuilt bookmark when the stored one was stale** — the caller re-persists it, because only the caller knows where that bookmark lives (a `BackgroundConfig`, a `MediaBox`). `isStale` used to be read into a local and thrown away, so bookmarks were never refreshed and eventually stopped resolving — a blank background with no error anywhere.
- `resolveBookmark(_:)` keeps its scope open on purpose: the media it points at renders continuously. For **one-shot** use (copy/export) use `withScopedBookmark(_:_:)`, which closes the scope — the export path otherwise leaked one open scope per asset.

### Opening the library
- A build writes its number beside the store (`<store>.build`). A store that does not open and was last used by a newer build is left where it is, and the app says which build it needs (`StoreRecovery.Result.madeByNewerBuild`): it used to be moved aside as damaged, and the newer build then opened an empty one
- `SessionService.append` and the like return nil when `saveOrReport` could not save. "Added" is said of what was returned

### SwiftData migration — deliberately NOT wired
`TopPresenterMigrationPlan` exists but is **not** passed to `ModelContainer`, and that is correct, not an oversight: V1→V2 is purely additive and staged `.lightweight`/`.custom` stages cannot express adding new `@Model` entities + relationships — they throw at stage construction. Both `DataMigration.swift` and `TopPresenterApp.swift` say so. If a future change needs a real stage, wiring `migrationPlan:` is part of that work; adding stages alone silently does nothing.

### Destructive actions
- Every irreversible library deletion goes through `.confirmDestructive(_:item:name:perform:)` (`Views/Main/DestructiveConfirmation.swift`) — bind the doomed item, the alert names it, the deletion runs only on confirm. Used by Song / ServiceSchedule / PresentationSlide / MediaItem. Where more goes than what was clicked (a slide's whole section, a collection's songs) it is given a `message` and `isAlwaysAsked: true`, and asks even with „Confirmă înainte de ștergere” off.
- **A question (`.alert`) has at most three answers**: macOS draws no fourth one, and with four none of them has a key (Return, Escape). The question about a lost display had four
- **Nothing in the app undoes a delete** — the undo stack only covers layout boxes. A context-menu mis-click mid-service must never destroy a song or a prepared service outright. Bible modules and song collections keep their own older inline alerts; new destructive actions use the shared modifier.

### Escape and ⌘⎋
- **Escape belongs to the window in front, and to a field that is being typed in.** macOS 15 does not ask the menu for Escape without ⌘ (measured on 15.8 with a small app: ⌘B and a plain letter reach their items, Escape does not), so `OutputKeys` takes it, with nothing typed, no popover open (`Typing.hasPopover`) and something to hide. Where the menu does get the key it has it before the window's `keyDown`, so `PresentationCommandRouter` hands the event back (`key.sendEvent`) when the key window is not a main window, the window of the page Live or the output, or when its first responder is text that can be edited. A sheet with a default button takes it with `.alsoEscape { … }`. Escape, ⌘B and ⌘F that are held down act once (`isHeld`): the menu repeats them, and the words came and went. A sheet whose text would be lost asks first (`TextItemSheet`).
- **Return shows a slide, so nothing that appears by itself may have it for a change of the output**: in the question about a display that goes or comes it stands on the answer that moves nothing (`ScreenChangeAlert`), except where the output is nowhere
- **A field gives the keyboard back when something else is clicked** (`Typing`, below): buttons and slides do not take it on macOS, and Space went on writing into the field. `FilterField` keeps Return to itself: let go, it presses the default button of a sheet
- In the question about a display the answer that moves nothing has Return. A button has one key, so the router gives Escape to the sheet's buttons and answers `.leave` itself when none takes it
- Escape and H → `cues.toggleHidden()`: the words go, the background stays; again, and they are back. ⌘⎋ → `.hideOutput` → `hideOutputNow()`, the window goes, for when Escape is swallowed (a focused text field, a sheet, an alert)

### Video
- `VideoPlayerService` (`@Observable`) is created in `TopPresenterApp.init()`, given to both windows, and known to the manager (`videoService`, weak), which stops it when something else is shown or the output is cleared, after the transition
- A video is shown by `MediaPresenter.present` → `videoService.loadVideo(url:)`, `play()` and `pm.showMedia(.video, url:)`. It is drawn in the media box whose source is "live", like a photo or a page; `OutputVideoView` is the player view there. It stays mounted under black, so that black does not tear the player down
- **Every film goes through `FilmPlayer`** (`Services/Video`): the Room (`VideoPlayerService` is its observable face), what moves behind the words of a stream (`LoopingVideo`), a box of a slide (`MediaBoxVideoView`), a screen of its own (`OutputScreens.Own.video`) and the page of a file. It holds the security scope of the file, and pauses when it is let go. The player is there at once, its item a moment later: **whoever draws it reads `drawn`** (`VideoPlayerService.player` does), which is observed and says when. A look at `player.currentItem` alone is told nothing
- Player views keep out of Control Center (`updatesNowPlayingInfoCenter = false`): the keys for music stopped the film of the hall behind the back of the app
- **`FilmRounds`: the film stands many times in ONE item, one after the other** (three hours, at most 2,000 rounds). A seek at the end cost 130 ms at every round, 400 with the tap of the mixer, 500 beside a camera; two items that take turns are no better with a tap. Time therefore runs on over the rounds: ask `place`, never the player's `currentTime()`. Each track at its own start; where the sound is longer than the picture, the last picture is stretched (an empty piece is black). A film with something to choose (`hasChoice`: several sounds, languages, words under the picture) is played as the file itself, because only then macOS chooses by its settings: it is repeated with a seek, `count` is 1
- **The end of an item that plays is not moved**: that holds a film up for a quarter of a second. Played once, the end is set before it begins; told to repeat, it is lifted when it is reached; told to end while it repeats, a boundary observer pauses it before the last picture is over
- **A film stored on its side** (telephones held upright) or with pixels that are not square gets an `AVVideoComposition`, made for one round and stretched over all: `AVPlayerItemVideoOutput` gives pictures as they are stored, only a player view turns them

### One drawing of a slide
- `LayoutBox` (`SlideBoxes.swift`) draws a box of any kind on the output, the slide cards (`SlideCard`) and the editor (`SlideSurface`), from a `SlideLook` and a `SlideValues`. `MediaBoxContent` draws the media ones and `SlideBackground` the background. Never draw a box anywhere else: three copies had different shrink limits and different values
- **`SlideValues` is everything a box can show of a slide**, and `SlideValues.text(source:…)` the one place that reads a source. A new source is a case there and an entry in `sourceOptions`; `everyOfferedSourceResolves` goes through all of them. The card and the editor fill the same struct as the output (`EditorSample.slide(for:)`, `SlideValues(_:layout:)`, `SlideValues(_:of:version:)`): each used to pass the few values it knew of
- A clock box redraws by itself, aligned to the full second or minute (`PresentationManager.clockTick(source:format:)`); nothing else on the slide is drawn again for it
- The large picture in the output column draws what is live with `outputLook`; the next slide and the cards of a page draw theirs with `previewLook(in:)`

### Uniform Box Styles (BoxTextStyle)
- EVERY text box (4 built-ins + custom) carries the same `BoxTextStyle`. What a box does not say itself follows the theme's text settings and the section defaults (`styleDefaults(for:)`: ref 55%/semibold, translation 35%/0.6 opacity, subtitle 40%/0.6)
- One property at a time (2026-12): `Views/Presentation/ThemeEditor/TextLook.swift` is the only place a look is edited. `change(_ property:of:)` writes that `TextProperty` for a `TextTarget` (all texts, or one box), `reset(_:of:)` gives it back to the theme, `isOwn(_:of:)` says which of the two it is. `TextLookRows` draws the rows for both targets, with one set of limits and steps. A box used to have to stop following the theme in everything to differ in one thing, and the two row sets had different limits
- Render exclusively through a `SlideLook` (`style(of:)`, `style(ofCustom:)`, `chordStyle()`) — never read raw style fields in views
- The old per-section properties (verseFontName, refFontWeight, …) are GONE; translation is a normal box (hidden by default, default frame top-left), subtitle hidden by default

### Per-Presenter Layout Profiles (v7 — THE layout model)
- **EVERYTHING layout-related is per presenter.** `LayoutProfile` (frames, visibility, styles, sources/formats/static texts, custom text boxes, media boxes, boxOrder, background, ContentOptions, transitions) is stored per key in `pm.profiles` (`PresentationManager.profileKeys`: "bible" / "song" / "text" / "media", persisted as ONE JSON blob under `pm_layoutProfiles`; a new `switch` over the key must cover "media"). The old flat per-box UserDefaults keys are LEGACY — read once by the init migration, never written again
- `pm.activeProfileKey` = the profile being EDITED (right bar, preview Edit Mode, Editor de Teme). It follows the sidebar module (`MainControlView.onChange(of: appState.selectedSidebarItem)`) and the editor header has a segmented Biblie/Cântece/Slide-uri picker bound to it (plus a copy-from menu → `copyProfile(from:to:)`, which leaves the text settings of the other presenter: those come with the theme it wears)
- `pm.outputProfileKey` = the presenter of what is live, and of what was last live once it is cleared, so that it goes with its own effect. The output reads `pm.outputLook`, never the edited presenter
- ALL box accessors take a trailing `in key: String? = nil` (nil → activeProfileKey): `boxFrame(for:in:)`, `setSourceRaw(_:for:in:)`, `isSectionVisible(_:in:)`, custom/media CRUD, `orderedBoxTokens(in:)`, … Changes go through `mutateBox` / `mutateChrome` / `mutateProfile`, which register the undo step, tell the views and save. A change that changes nothing is no step
- `relevantSections(for:)` decides which built-in boxes a presenter offers (song = verse+reference+subtitle+**chords**, NO translation; text = verse+reference). `LayoutProfile.tokens(for:)` enforces it, so songs never see Bible-only casete (and bible/text never see the chords box — `default` filters out `.chords`)
- **Chords casetá + transpose (v10)**: `TextBoxSection.chords` is a song-only built-in box (default OFF). It stands in for the words, so until it says something itself it has their frame (`SlideLook.frame(of:)`, while its own is `.defaultChords`) and their style (`BoxTextStyle.over(_:)`), and the letters of the chords have their font and colour at two thirds of their size (`chordStyle`), with the common opacity. ⌘0 resets the size of the words too where the chart follows them. It renders a chord-over-lyric chart, NOT plain text — `LayoutBox` (used by the projector, the preview card and the editor) draws `section == .chords` with `ChordChartText` (monospaced layout so a chord at `pos` lands above lyric char `pos`). Chord data flows: `SongSlide.lines` (rich `[SongLine]`, chunked in lockstep with `text` by `splitToSlides`) → `SlideValues.songLines`; paths that only carry text use `richLines(forSlideText:in:)` to recover chords by line-text match. Transpose/capo are **display-only PM state, per song** (`chordSettings[songKey]`, read with `chordSetting(for:)` and written with `setChordTranspose(semitones:capo:forSongKey:)`, by `Song.chordKey`; never mutate the stored song). `ChordTransposer` (pure, tested) does root/quality/bass parsing, enharmonic spelling per target key, semitone math, capo shapes + suggestions, and `recommendedKeys(fromExtensionsJSON:)`. Operator UI = `SongChordControl` (popover in the song detail header, shown when `songHasChords`): ±transpose, key picker, capo + suggested shapes, recommended-key chips, and an "Arată pe ecran" toggle that flips `.chords` visibility in the song profile. The chart reads `songLines` directly. **No overlap**: when the chords box is active (`SlideLook.chordsReplaceVerse(_:)`) the verse box is suppressed in every render path (the chart already shows the lyrics). **Independent chord font (v10.1)**: the lyrics use the box's main `BoxTextStyle`; the chord LETTERS use a SECOND style stored under the reserved key `chordRow` in `LayoutProfile.styles` (`chordRowStyle`/`setChordRowStyle`/`SlideLook.chordStyle()`). The editor's `selectedBoxStyleGroup` shows TWO `textStyleGroup`s for `.chords` (Versuri + Acorduri litere). `ChordChartText` takes `lyricStyle` + `chordStyle`, **measures** the lyric prefix width (AppKit `NSString.size`) to position each chord, so alignment holds for ANY lyric font + any chord size; it auto-fits via one scale factor
- **Song repeat markers (v10.1) — combinable bracket + count**: `applyRepeatMarker(_:count:bracket:countStyle:)` + `applyRepeatMarkerRich(...)` apply a BRACKET (`song_repeatBracket`: none/slash/bar/pipe — wraps first/last line, shifting first-line chord positions) AND a COUNT (`song_repeatCount`: none/times/bister — `(×N)`/bis/ter appended INLINE to the last line), so they combine: "‖: … :‖ (×2)". Both gate on `section.repeatCount > 1`; line count is unchanged so `text`+`richLines` chunk identically in `splitToSlides`. Count defaults to `times` so a ×N section shows immediately. `resolveRepeat(versionStyle:globalBracket:globalCount:)` maps the single per-version `repeatStyle` override (slash/bar/pipe→bracket, times/bister→count, none→both off, ""→inherit). **All paths** decorate: the filmstrip/`buildSongSlides(…bracket:countStyle:)` and the live verse-navigation path (`SongsPreviewPanel`), which builds its slides through the same `SongSlideCache.slides(for:version:)`. Settings UI = two pickers (Paranteze + Repetări) in the song-options panel
- **Per-profile transitions — THREE phases**: `transitionInRaw` (first appearance), `transitionChangeRaw` (Intermediar — slide → slide), `transitionOutRaw` (clear), + `transitionDurationOverride` (−1 = global duration). `pm.lastChange` (`SlideChange`) decides which of them `SlideLook.transition(of:for:)` builds. Catalog in `transitionOptions` (14: none/fade/zoomIn/zoomOut/slide×4/riseSoft/dropSoft/blur/blurZoom/fall/flip). `LayoutBox` has `.id("\(token)|\(text)")` and the transition. Editor UI lives in the **Tranziții** tab — selecting any effect (or its play button) plays it on the canvas (`TransitionDemo` in `EditorCanvas`)
- **Slide scope ("Afișare")**: every box can show on all/first/last slides (`LayoutProfile.displayOn` per section, `displayOnRaw` on CustomTextBox + MediaBox). `SlideValues` carries `slideIndex`/`slideCount`; `SlideValues.matches(scope:)` says whether a box is on that slide — single-slide content counts as BOTH first and last. Use case: song title only on the first slide, "Amin." only on the last
- **Per-presenter casete naming + sources**: `TextBoxSection.label(for key:)` (Songs: Versuri/Titlu Cântec/Etichetă Strofă; Slides: Conținut/Titlu Slide) and `sourceOptions(for key:)` / `sourceOptionLabel(_:for:)` — song sources have no translation, all keys offer static/date/time/**slideNumber** ("2 / 7", resolved via `SlideValues.slideNumberText`). `CustomTextBox`/`MediaBox` now have resilient `init(from:)` — keep decodeIfPresent when adding box fields
- **Per-box padding/shadow/auto-fit are RESOLVED STYLE fields**: `ResolvedBoxStyle.padding/shadowEnabled/shadowRadius/autoFit` — render paths take them from the style, never from `pm.padding`/`pm.shadowEnabled` directly (there was a parameter for it once); auto-fit applies to ANY box whose style asks (global Auto-fit toggle still means verse box only by default)
- **Text transforms (v8.2) — STYLE-level, not field-level**: `BoxTextStyle.transformRaw` ("" = inherit) resolves into `ResolvedBoxStyle.transformRaw` via `defaultTransform(for:in:)` (profile `options.textTransformRaw` = the Text Global "Transform." picker, applies to ALL boxes; legacy `referenceUppercase` still forces "upper" on the reference section). EVERY render path draws `Text(style.display(text))` — never raw text. `BoxTextStyle` has a resilient `init(from:)` — keep decodeIfPresent when adding fields
- How long an effect takes: the box's own > the phase's > `transitionDurationOverride` > `PresentationDefaults.transitionDuration` (`SlideLook.duration(of:)`)
- **v9 (universal themes + text engine)**: the Teme gallery is UNIVERSAL — every panel shows every theme (a theme carries all presenter profiles); the `format` tag is only the default for newly saved themes + a badge. The gallery click-drag pans (`ScrollPosition` + `onScrollGeometryChange` + `DragGesture(minimumDistance: 12)` so taps/hover survive). Text-engine invariants: `font(at:)` MUST apply `.weight()` to custom fonts too (Greutate was a no-op for any non-System font); `resolve()`'s NOT-customized branch uses `globalVAlignRaw` directly (a stale seeded `vAlignRaw` used to stick after un-customizing); new globals `letterTracking` (pt @1080p, `.tracking(style.tracking * fontScale)` in every render path) and `shadowColorHex` (8-digit RRGGBBAA via `Color.toHexWithAlpha()`, alpha = intensity) — both in ThemePayload/capture/apply/init; per-box `tracking: Double?` (nil = global) + `shadowColorHex` ("" = global). Ranges: font ≤200 (`maxFontSize`), opacity 0–1 step 0.01 (rounded % display), line spacing 0–5 both levels, padding 0–300, shadow radius 0–50. Option order is now: …Opacitate, Spațiere, **Litere**, Transform., Padding, Umbră(color+radius), Auto-fit. Afișare scopes are per key (`displayScopeOptions(for:)`): songs add **Refren/Strofe** (chorus detection = `SlideValues.isChorusSlide`, diacritic/case-insensitive prefix refren/chorus/cor on the subtitle label). Casete list shows 4 rows; the row's drag/tap surface is ONLY the leading label area — eye/trash buttons sit outside it (18×18 hit areas) so clicks are never swallowed
- **v10.15**: EVERY box row has eye + trash, and the trash now DELETES on built-ins too — it used to only hide them, which made the trash a lie. Deletion is safe because it is recoverable: `removedSections` on `LayoutProfile` drops the section from its tokens, `restorableSections(in:)` feeds a "Casetă lipsă" menu under the casete list, and `restoreSection` keeps the frame/style/source so it comes back with its layout rather than reset. Hidden ≠ removed: hidden is still a casetă the eye toggles, removed is not in the presenter's list at all. Removal is per presenter and survives a theme round trip. Held by `RemovableSectionTests` and the same Elimină/Șterge in both context menus. The list color swatch is a `BoxColorSwatch` button (hover ring, popover ColorPicker, "Culoarea implicită" reset) backed by `LayoutProfile.boxColors` token-keyed; `boxColor(for:pm:)` resolves custom-then-default — editor chrome only, never rendered output.  Tranziții UI: group is named "Global", each phase has a DIRECT 0–3 s Durată slider writing the phase override; the per-casetă group mirrors that (direct Durată + Întârziere 0–3 s)
- **Per-box transitions (v8.2)**: `LayoutProfile.boxTransitionOverrides` keyed by z-order TOKEN holds `BoxTransition` (isCustomized gate + own in/change/out effects with "" = inherit, `delay` stagger, `duration` −1 = inherit). Per-PHASE durations: `transitionInDuration`/`transitionChangeDuration`/`transitionOutDuration` (−1 = profile general). A box with its own delay or duration carries its own `.animation(...)` clock. UI: the phases in Tranziții, those of a box in the Casetă tab ("Personalizează tranziția"). Setting a pristine override DELETES the dict entry
- **Theme hover preview**: resting on a `ThemeCard` for 350 ms puts that theme into `pm.themePreview`, which only `previewLook(in:)` reads: the operator's card and the editor. Nothing of the look is touched and the output knows nothing of it. It used to be put on for real for as long as the pointer rested, and a save or a quit in that moment made it final
- **A theme says nothing about a presenter it does not have**, and that one keeps its look; it is not filled with defaults when it is saved, exported, imported or put on. Legacy flat payloads decode via `FlatKeys` into identical per-presenter profiles. `.tptheme` v2 asset slots: "background", "profileBackground:<key>", "mediaBox:<key>:<uuid>" (v1 "contentBackground:<key>" and "mediaBox:<uuid>" still import)

### NEVER enumerate fonts on a render path (v10.15) — this was the real bug
- `NSFontManager.shared.availableFontFamilies` talks to the font server: **268 ms** on the first call in a process, **0.1 ms** on every call after. It sat in a `@State` initialiser on the look editor, so the editor paid 268 ms on the main thread during its first render whether or not anyone opened a font menu
- That is what "the Theme Editor is slow" actually was. The real app reported **867 ms** for the first switch to the Text tab vs 57 ms for later ones, and ~110 ms for the other tabs. Nine synthetic probes all predicted ~150 ms and all missed it, because none of them touched `NSFontManager`. **When a cost appears exactly once, look for one-time framework initialisation, not per-control cost** — that shape (expensive first, cheap after) is the whole diagnosis
- Now `FontFamilies.all` (`Core/Layout/FontFamilies.swift`): a `static let` for run-once thread-safe init, built from `CTFontManagerCopyAvailableFontFamilyNames()` because Core Text is thread-safe where `NSFontManager` is not, filtered of "."-prefixed system families to match what `NSFontManager` returned. `FontFamilies.warm()` runs it on a background queue from `TopPresenterApp.init`, and `FontFamilyPicker` reads it in `menuNeedsUpdate` — so nothing on a render path ever waits for it
- Other one-time costs measured while hunting this, all small enough to ignore: first `ColorPicker` 19 ms then 7 ms, first `Slider` 23 ms then 17 ms, first segmented `Picker` 28 ms, first custom `NSFont(name:)` 5.7 ms. 230 `String(localized:)` lookups cost 0.28 ms total — localisation is NOT a render cost. Keeping four tabs mounted costs 0.16 ms per interaction vs 0.04 ms for one

### NEVER use `Slider(value:in:step:)` — this was THE Theme Editor bug
- On macOS a stepped `Slider` renders an `NSSlider` with **one tick mark per step**, and it is catastrophic. Measured, main-thread CPU, eight sliders: `in: 8...200, step: 2` → **2476 ms**; the same range with no `step:` → **67 ms**. For `in: 0...1, step: 0.01` (a hundred ticks each): **2285 ms vs 41 ms — 56x**
- This alone was the Theme Editor. The app's own bisect put **827 of the Text tab's 868 ms** in the single Text Global group, and that group holds ~8 stepped sliders. Everything else in the tab totalled 41 ms
- Use `Binding<Double>.snapped(_:)` (`Core/Layout/SteppedSlider.swift`) instead: `Slider(value: b.fontSize.snapped(2), in: 8...200)`. It rounds to the nearest multiple in the setter, so behaviour is identical while the control stays continuous — the ticks were never visible at inspector size anyway. It also skips a write when the snapped value is unchanged, which matters because these properties persist in `didSet`
- Locked by `SnappedBindingTests`, including the **-1 "inherit" sentinel** the per-box styles depend on: snapping must not drift it, or a customised box silently stops inheriting
- Why thirteen synthetic probes missed it: they all used `.constant(0.5)` for slider values and a *few* sliders per probe. The same Text Global group measured 136 ms with `.constant` and **1336 ms** with real `Bindable(pm)` bindings — but the binding was never the cause, the `step:` was. **Replicate the real call, not its shape.**

### Dynamic casetes: clock, countdown, elapsed (v10.15)
- Sources `date`, `time`, `countdown` and `elapsed` are offered by EVERY presenter. `countdown` counts towards a target and **clamps at 0:00** rather than going negative; `elapsed` counts away from it. An unconfigured span reads `0:00`, so a box nobody finished setting up says "not started" instead of showing something wrong
- Configuration rides in the box's **existing `sourceFormat` slot**, encoded as `style|tz=<identifier>|target=<ISO8601>` (`PresentationManager.ClockOptions`). That slot exists to configure a source and already flows through themes, `.tptheme` export/import and undo, so a configured countdown survives all of it with **no schema change**. Unknown segments are ignored, so a theme written by a newer build degrades to its style instead of failing to parse. The target is second-precision — a countdown has no use for milliseconds — so a round trip drops any fraction
- Time zone is per box, so one screen can show another city's clock. An unknown identifier falls back to `.current` rather than failing
- **`PresentationManager.clockTick(source:format:)` is the refresh contract**: nil for what does not change by itself, 1 when seconds are shown, 60 otherwise. A countdown formatted `hm` deliberately ticks at 60. Each box has its own; add a time source there, or it will not refresh
- Inspector rows appear only for those four sources (`BoxInspectorTab`), so a verse box does not grow four controls nobody needs
- Held by `ClockOptionsTests` (encoding round trip, legacy bare styles, unknown segments, zone effect, clamping, span widths) and `ClockTickTests` (the cadence)

### The font picker must stay lazy (v10.15)
- `FontFamilyPicker` is an `NSViewRepresentable` over `NSPopUpButton`, **not** a SwiftUI `Picker`, and that is a performance contract rather than a style choice. There are ~200 installed font families and the Text tab holds two pickers over them; a `Picker` builds every `Text` + `NSMenuItem` the moment it appears, which is what made switching to the Text tab lag. Wrapping it in `.equatable()` did nothing — that skips re-evaluations, and the cost is the FIRST build
- The menu carries exactly ONE item (the family the closed control displays) and is filled in `menuNeedsUpdate` — on open. `menuDidClose` collapses it again, asynchronously, so the selection action fires against the full menu first. The coordinator's `owner` is refreshed in `updateNSView` because it holds a struct COPY, and a stale copy writes into a stale binding's setter
- Locked by `FontFamilyPickerTests` (item counts closed vs open, write-through, the `""` inherit sentinel showing "Global"). Don't "simplify" this back to a `Picker`
- Still eager in that tab, and the next suspects if it feels slow again: three `ColorPicker`s in Text Global (each an `NSColorWell`) plus more in the per-box group. `BoxColorSwatch` is the cheap in-repo pattern (button + popover) if they need the same treatment

### Layout observation is MANUAL and TIERED (v10.15) — read this before touching a box accessor
- `pm.profiles` is **`@ObservationIgnored`**. `@Observable` tracks whole stored properties and has no per-key granularity inside a `Dictionary`, so while it was observed, nudging one box invalidated every view that had ever read a layout value — the canvas, the casete list, all four inspector tabs, the preview. Reading `pm.profiles` directly from anything a view can reach subscribes to NOTHING and the view goes stale
- Observation is published by hand in tiers. Every read declares what it depends on, every write declares what it dirties:
  - **coarse** — `profile(_:)` / `mutateProfile(_:_:)`. Bumped by *every* mutation. The safe default: an accessor is coarse unless it deliberately opts into something narrower
  - **chrome** — `readChrome` / `mutateChrome`. `ContentOptions`, transitions, the presenter's own text settings. Profile-level, not per-box
  - **background** — `readBackground` / `mutateBackground`. Apart from chrome: every step of its opacity slider drew every box of the slide again
  - **box** — `readBox(token:)` / `mutateBox(token:)`. One box: frame, style, source/format/static text, visibility, displayOn, per-box transition override, box colour, and one entry of `customTextBoxes`/`mediaBoxes`
  - **structure** — `readStructure`. Box SET + stacking order. Dirtied only by `mutateProfile` (add/remove/reorder), never by `mutateBox`
- Tokens come from `sectionToken(_:)` / `customToken(_:)` / `mediaToken(_:)` — the same strings as the z-order tokens, so observation keys and render order can never drift apart
- **The rule when in doubt: use `mutateProfile`.** It is slower and never wrong. A too-narrow write is a view that never refreshes; a too-narrow READ is the same bug from the other end. Wholesale replacement (undo/redo, applying a theme, `.tptheme` import) must call `allLayoutsChanged()` — `wear(_:)` does
- `LayoutProfile` stays a **struct** on purpose. Reference-type box models were considered and rejected: undo and themes copy it with `currentLook`, and value semantics are what make those snapshots free *and* impossible to alias. Granular observation did not require giving that up
- Tested two ways in `LayoutObservationTests` (tick bookkeeping) and `LayoutObservationDependencyTests` (`withObservationTracking` — what SwiftUI actually sees). The dependency tests are the real contract; they include positive cases (`aBoxStillHearsAboutItsOwnEdits`, `chromeEditsStillReachTheBoxesThatInheritThem`) so they cannot pass by observing nothing. **Add a case there whenever you add a box accessor**
- Watch for inherited reads: the presenter's text transform is in EVERY box's style, so when that read the profile coarsely, one drag delta re-resolved every box's style — the whole canvas, tens of times a second. Anything on a per-box render path must not read coarsely

### Per-Content Backgrounds & Themes
- **Backgrounds support the full media trio** (image / animated GIF / looping muted video) at BOTH levels: global (`pm.background`) and per presenter (`LayoutProfile.background`), both a `BackgroundConfig`; a slot is `commonBackground` or a presenter's key. `SlideLook.background` says which of the two applies and `SlideBackground` draws it. The open files are in `backgroundMedia`; one whose file is gone has none, and the picture before it does not stay up. Whether it is a picture, a GIF or a video is said by the file, not by `mediaTypeRaw`: old themes say "image" of a video
- Bookmarks: ALWAYS use `PresentationManager.makeBookmark(for:)` / `resolveBookmark(_:)` — they try security-scoped first and fall back to plain (app-container files have no scope)
- **What was made of a look stays with it (2026-12-26)**: the editor changes what is worn. `changedLooks` (stored as `pm_changedLooks`) holds, for each look that was changed, its whole payload as it is worn now; `savedTheme(id)` is the look as it was saved or as the app brings it, `theme(id)` and `looks` are with the changes. `keepChanges()` runs when the look is stored and BEFORE another one is put on: call it in every new path that replaces what is worn. `undoChanges(of:)` is the way back, in the menu of the look. A look without a name that somebody changed is saved as "My look" before it is replaced (`keepUnnamed`); so is what was made of a presenter the look that is on has nothing for. Such a presenter follows the common text and background where its own are the same (`take`), and that is not made for it; its text is changed for it alone (`setText`). It must not get them as its own there: `background.enabled` says that somebody chose one for it, and pages of files stand on it instead of on black, and a film behind the stream starts anew. A look that was deleted (`deletedLooks`) is not kept under another name. `applyTheme` of the look that is on goes back to the saved one: a menu or card that only says "this one" must ask first whether it is on already. A saved look that is replaced (import) is put on whoever wears it with `undoChanges(of:)`, or its old state counts as a change. `LookStep` has the changes of all looks. Whoever saves a look anew takes its old changes out of the steps too, and with a look for each presenter only those of that presenter. An export has the look with its changes
- **A presenter without a look of its own keeps `text == nil` and `background.enabled == false`** in its layout: that is how it follows the common ones. `standalone(key)` fills both in and is for a presenter that gets a look of its own, never for one that wears the common one
- **A small picture of a look (`LookPicture`) takes its background from `MediaThumbnailer`**; `held(_:)` opens the files at full size and is for the output and for the one under the pointer
- **The first start wears "Plain"** (`BuiltInLooks.plain`, `wearFirstLook()`): only where the settings hold no `pm_` key yet (`PresentationManager.isNew`, read before the manager is made, which writes some). Whoever has the app keeps what they have
- **A look that is in use is not deleted from a menu or from Settings**: `wearers(of:)` names the Room, the presenters, the single screens and the scenes that have it. `deleteTheme(id:)` itself asks only for the presenters
- Themes (`Theme`; `formatRaw` = the presenter it was saved for, or "all") are a whole look under a name. The line "Look" under the output column opens them as small slides (`pm.looks(for:)`: one's own first, then the `builtInLooks`, which cannot be changed or deleted), the editor has them in its header; both use the menus of `ThemeActions.swift`. With `usesPerPresenterThemes` a theme is put on the edited presenter only; `setUsesPerPresenterThemes(_:)` changes the looks along with the switch, in one undo step, and keeps who had which theme
- **A theme for one presenter leaves the others as they are**, text and background included: `look(with:for:)` gives each of them what it had as its own before the common parts change. Who wears a theme is asked of `presentersUsing(themeID:)`, never of `themeAssignments`: with one theme for all those are only remembered
- **A package is somebody else's file.** `ThemePackage.copyMedia` takes a plain file name out of the package's own `media` folder and nothing else: a name with `..` in it deleted a file of the app before the copy. Every import has a folder of its own under `ThemeMedia/<theme>/`, and `removeUnusedMedia(ofTheme:)` leaves what a look still has that is on or can be undone to
- **Decoding is resilient**: `ThemePayload`/`Theme`/`BackgroundConfig`/`ThemeArchive` use decodeIfPresent with defaults — adding payload fields never breaks stored themes again. Keep this invariant when adding fields
- **`.tptheme` packages come from strangers** (`ThemePackage.swift`): a folder with theme.json and media/. What theme.json calls a file is only ever the plain name of a regular file in media/ (`isPlainName`, no links); anything else is skipped and listed in `lastThemeImportSkippedAssets`. The names used to be appended to the folder as they were, and the file at that place was deleted before the copy: "../../default.store" was the library. Held by `ThemePackageSafetyTests`
- Media go into `themeMediaRoot/<theme id>/` and leave with the theme, unless a look that can still come back uses them. Tests get a root of their own through `makeTestManager()`. Export and import are `async`: `ThemePackage` reads and copies in `@concurrent` functions, for a video of a gigabyte held the main thread. An export is made beside its place (`Draft`) and moved there when it is whole; `exportTheme` returns the names of the files it could not include
- An import is matched by the theme's id. One that only has the name of another theme gets a name of its own (`uniqueThemeName`)
- What the code calls a theme is called a **look** in the interface ("aspect", "aspecto", "aspect", "Aussehen", "вид"), a schedule or session a **service** ("program", "culto", "culte", "Gottesdienst", "служение"). The editor is **"Edit look"** and has a window of its own; it saves as one goes, with ⌘Z
- Editor tabs: **Casetă** (the selected box) · **Text** · **Fundal** · **Tranziții** (the presenter) — NO output/hardware settings in the editor; the display is chosen in the menu "Room", the rest is in Settings. Looks describe the LOOK, settings describe the DEVICE
- **Per-presenter options** (`ContentOptions` keyed "bible"/"song"/"text"/"media", theme-persisted, resilient decoding): text transform (none/upper/lower), uppercase reference/title. Applied at RENDER time (each box runs `ResolvedBoxStyle.display`). Extend ContentOptions (with decodeIfPresent defaults) when a presenter needs a new option
- Media module output prefs (NOT theme): `videoLoopsByDefault`. Fit or fill belongs to the live media box (`liveMediaFillRaw`), which is part of the theme
- **Live Bible anchor**: `pm.bibleLiveAnchor` says which verses are PRESENTED (translation, book, chapter, range, how many on a slide, and where the reading began and ends). Browsing never moves it. `pm.verses(beside:by:in:)` gives the slide after or before it, `pm.slides(of:cut:)` the cuts of a chapter, and the page draws the same ones
- **Black, hidden words and freeze are drawn in the column as what they are**: the picture under "On the screen" shows what the room sees, with the state in words. The next slide is always drawn whole
- **Background stays on Hide (v10.5)**: `pm.backgroundStaysOnHide` (theme-persisted, default ON, toggle in Fundal) keeps the theme background rendered when `liveContent.isLive == false`
- **Personalizează OFF = full reset**: the customize toggle writes a fresh `BoxTextStyle()` (sentinels), never just the flag — stale per-box values must not survive
- **Song versions (v10.5)**: `Song.originalVersionID` picks the ORIGINAL (default) version; `activeVersion` resolves it (else first by order); import auto-sets `overridesMetadata` on versions whose metadata differs from the first and defaults the original to the first WITH a songbook; GOAT round-trips `"original": true`; star button in the detail panel's version picker calls `ImportService.applyOriginalVersionChange` (re-flattens SongVerse cache + re-links songbook)
- **IMPORT IS ONE PATH (v1)**. Every entry point — the menu items, each library's Import button, a window drop — posts `.importFiles` and lands in `UniversalImportSheet`, hosted ONCE in MainControlView. There were five interfaces with different capabilities; do not add a sixth. The pieces, in order:
  - `ImportCatalog` — the ONE answer to "what can we import?", DERIVED from `SupportedBibleFormat`/`SupportedSongFormat`/`MediaKind`. Adding a format here reaches the open panel, the folder walk, the classifier and the in-app format list at once. Never hand-roll an extension list again (there were four, and they disagreed: `.flv` was a video to one and an image to another)
  - `ImportScanner` — expands a selection. Budget, NOT a depth cap: `maxDepth 8`, `maxCandidates 100k`, `maxVisitedEntries 1M`, and every truncation is REPORTED (`Result.truncations`). The old depth-3 cap silently returned half a folder. The beach-ball protection is the extension filter — it never opens a file it cannot use — not refusing to look deep. Extensionless files are probed (OpenSong) via mapped prefix reads. Top-level entries that yielded nothing come back in `Result.rejected`; files found by walking INTO a folder do not (listing a Documents tree one file at a time is noise)
  - `DuplicateResolver` — a pure function over value types, matching by INDEX not `PersistentIdentifier`, so the batch and interactive paths cannot drift apart. Identity ladder per kind (first hit wins, each with a confidence), then a content comparison to grade it. Identical content is ALWAYS skipped, whatever the policy: re-dropping a file you already have is not a conflict. `matchedOn` and `differences` are written for the dialog — an operator can only choose well if they can see what was compared
  - `ImportCoordinator` — runs kinds in `kindOrder`: **media, bible, song, theme, slides, session**. Media BEFORE sessions is a correctness rule, not a preference: `importSession` re-links media against the library as it stands, so a session imported first arrives with everything missing. Its `Summary` distinguishes imported/skipped/replaced/merged/failed/unsupported — a bare count cannot tell "12 imported" from "2 imported, 10 already there", which is how a silent double-import goes unnoticed
- **Native formats own their extensions (v1)**: `.tpbible` `.tpsong` `.tpsongcollection` `.tpslides` `.tpschedule` `.tptheme` — all in `TopPresenterFormat`, all declared in Info.plist with `UTTypeIconFile` + `LSHandlerRank: Owner`. They still ARE JSON (`UTTypeConformsTo: public.json`), so Quick Look, `jq` and git all still work; what the extension buys is the icon, the double-click and an open panel that offers OUR documents. **`.json` is no longer read or written** — a `.json` is refused with an actionable message (rename / re-export), never "unrecognized file". Filenames come from `ExportNaming`: `<Name>[_<Qualifier>].<ext>`, without dots in front (Finder hides such a file) and never without a name
- **Export is TopPresenter-only (v1)**: plain-text and CSV writers are GONE. They were lossy one-way doors — what they wrote could never be read back. Only TopPresenter reads what TopPresenter writes, and everything it writes it reads back whole
- **Performance backbone (v10.6)**: the Songs browser and ⌘K read ONLY `SearchIndex` projections (SongIndexEntry etc.) — NEVER iterate/fault Song models per keystroke or per cell (`collections.flatMap { $0.songs }` is banned). Real @Models are fetched ON DEMAND by id (`ModelContext.currentSong(_:)`). The index rebuilds off-main (SearchIndexBuilder, a plain actor — see "Library work and the main thread"), debounced on `.libraryDidChange` — POST that notification from every song/media/session mutation site or the UI goes stale. Verse full-text search covers the ACTIVE translation only (`indexVerses(moduleID:)`, follows module switch in MainControlView). ⌘K = QuickSearchPalette (Spotlight-style; Enter opens, ⌘Enter presents; reference parser + songs + verses + media + sessions). NO fetch-all to find one row — use a #Predicate (Song has `#Index` on id/title/ccliNumber); SongItemResolver has a ccli fast-path.
- **⌘K palette v2 (v10.7)**: the palette's `body` renders `hits: PaletteHits` STATE only — the search runs ONCE per (120 ms debounced) keystroke in a detached task via `PaletteSearch.run(query, in: index.snapshot())`. NEVER put searching into a computed property the body re-reads (the v1 palette recomputed the full search ~30× per keystroke through its sections). Typo tolerance = `TokenIndex.fuzzyCandidates` (prefix-Levenshtein; `fuzzyDistance`: 0 for ≤3 chars / 1 for 4-6 / 2 for ≥7) — the fuzzy fallback fires per-token only when exact prefix has ZERO hits, and vocabulary scans run OFF-main only. Verses have their own `TokenIndex` (built in `buildVerses`) — no linear `contains` over 31k rows. Recents = `PaletteRecentsStore` (UserDefaults, cap 10, shown on empty query). Matches are highlighted via `paletteHighlight` (`range(of:options:[.caseInsensitive,.diacriticInsensitive])`). RESULT PRIORITY (user-locked, CONTEXT-AWARE since v10.10): section DISPLAY order comes from the pure `paletteSectionOrder(context:)` (SearchIndexService) keyed on `appState.selectedSidebarItem.rawValue` — reference is ALWAYS pinned first (it only exists when the query parses as one); Bible tabs then float verses above songs, Media/Schedule float their own kind, everything else keeps reference → `songsByTitle` → verses → `songsByContent` (lyrics-only matches) → media → sessions. The boosted section (first after ref) gets a collapsed cap of 8. Display-only — ranking INSIDE sections never changes; AppState is per-window so ordering is per-tab. SEARCH LOG: `HistoryStore.recordSearch` fires on COMMIT (open/present with a typed query) and on ABANDONED dismiss (non-empty query, nothing opened, kind "abandoned") — NEVER per keystroke; shown in History ▸ Căutări (`searchSummaries()` groups by folded query). NUMERIC query tokens match EXACTLY (`TokenIndex.candidates(for:)` — "matei 1 2" must never pull songs quoting "Matei 28:19") and never fuzz; single DIGITS are indexed (songbook numbers). Palette rows are identified by RESULT id — never `.id(flatIndex)` (an index-identity override made lazy rows render one result's content under another section's header). VERSE RANKING (v10.8): `buildVerses` sorts chapters/verses (relationship arrays are UNORDERED — index position = canonical Bible order); `PaletteSearch.bookHint` (STRICT name/abbrev prefix, any token position, never the reference parser's fuzzy) scopes „isus fapte" to Faptele Apostolilor — scoped hits rank FIRST, then global phrase-first hits capped 2/book while filling (spread), then relaxed. Songs rank by `presentCounts[songKey]` (HistoryStore.songSummaries, refreshed in rebuildNow) inside each bucket. `PaletteSearch.run` carries 50/category + per-category TOTALS; the palette owns collapsed caps (8/6/6/5/5) + „Arată mai multe" (`expandedSections`, reset per query). AUTOSCROLL: keyboard-only via `scrollTarget` + `anchor: nil` (minimal), hover suppressed ~250 ms after an arrow press — hover/click must NEVER scroll the list. SESSIONS (v10.13): ⌥↩ or row context-menu „Adaugă la sesiune" appends the selected result via `sessionDraft(for:)` → `SessionService.append` (library-linked payloads; target = selectedSchedule → most recent → new). The palette STAYS OPEN on ⌥↩ (stack several items) with a transient footer note; schedules are fetched on demand (FetchDescriptor limit 8), never @Query in the palette.
- **A key in ⌘K acts on what was typed** (`chosenNow`): pressed before those results are there, it searches in the key handler. Do not let it wait for the detached search instead (tried 2026-12-26): the next letter ends that one and the song was not added, a key that waited acted after the palette was closed or over a later click, and one left from an emptied field acted when the same words came again
- **System Spotlight (v10.7)**: `SpotlightIndexer.reindex(songs:sessions:)` replaces a whole domain after a FULL song build or any session change; the incremental apply (≤64 named songs) calls `SpotlightIndexer.update(songs:removing:)` with just those songs, queued behind any push in flight, never cancelling it (a full push stopped between batches leaves the domain half-filled). Domains "songs"/"sessions", ids `song:<uuid>`/`session:<uuid>`; deep links come back as `CSSearchableItemActionType` activities handled in `MainWindowRoot.openFromSpotlight`. New findable entity kinds → extend BOTH the indexer and the parser/handler.
- **Verse index cache (v10.10) — build once, never contend**: `SearchIndex.indexVerses` resolves in-memory LRU (3 modules, `versePayloadLRU`) → `VerseIndexCache.load` on disk (binary plist, `App Support/TopPresenter/VerseIndex/<moduleID>.plist`, decoded in a detached task — pure file IO) → ONE `builder.buildVerses` walk, then `cache.save()`. NEVER reintroduce a SwiftData verse rebuild on module switch or on `.libraryDidChange`/`rebuildNow` — the rebuild storm shares the store coordinator with the main thread's display faults and beachballs version switching (song edits must never touch the verse index; bibles only change via import, which re-selects its module, or delete, which goes through `SearchIndex.moduleDeleted`). Cache invalidation = bump `VerseIndexCache.currentFormat` whenever BookIndexEntry/VerseIndexEntry/TokenIndex change shape (stale files are ignored and rebuilt, never migrated); module delete removes its file + LRU entry; Settings ▸ Avansat ▸ „Reindexează tot" (`reindexEverything`) wipes everything.
- **Colours are `Palette`** (`Views/Design/Palette.swift`), and a view writes no hue of its own: red (`live`) is what people see now, blue (`accent`) is what comes next, everything else is ink. `Palette.chosen` is the ground of an open row, `Palette.secondary` the quiet text. The accent and the colour of open rows are the operator's (`AccentStore`); NEVER `Color.accentColor`, which ignores that choice. Every window is tinted with `Palette.control`, a grey: switches, sliders and menus are no signal. What needs the accent asks for `appAccent`. Red of the system as an accent is turned to blue: it would say "live"
- **⌘K show/hide FX (v10.11)**: the palette owns LAYERED transitions — the dim `Color.black` gets `.transition(.opacity)` (scaling it from the panel's corner read as a black sheet sliding in from the side), the panel gets the scale(0.92, top-right anchor)+opacity. Every `showQuickSearch`/`isPresented` flip goes through `withAnimation(QuickSearchPalette.showHideAnimation)` (capsule button, ⌘K handler, palette dismiss). Container-level `.animation(value: showQuickSearch)` is BANNED — it animated every coincident layout change (the module switch when Enter opens a result) with the palette's spring.
- **Pane dividers**: a drag MUST use `DragGesture(coordinateSpace: .global)` — the divider itself moves while resizing, so a distance measured in its own space feeds back into the drag. `PaneDivider` in `ListParts.swift` is the only one, for the list and for the output column
- **`ListAndStage` = THE layout of a page**: a list (200–420 wide, kept per page) and the stage. `ListColumn` gives every list its filter field, its + and its menu; `ListOrGrid` switches rows and tiles; `StageHeader` is pinned over every stage. A page is built from these and never from frames of its own
- **Media preview + live framing (v10.14)**: `MediaItemPage` previews with its OWN `FilmPlayer` (video muted by default, audio via the local transport) — NEVER the live `VideoPlayerService`/`AudioPlayerManager`: auditioning a clip must not touch what the congregation sees. Images decode at full resolution (bytes off-main, `NSImage` built on the MainActor — NSImage is not Sendable). The preview holds the file's security scope for its lifetime and tears down on selection change/disappear. Zoom and pan are kept per file (`pm.framings`, `MediaFraming`, pan as a FRACTION of the box) and applied by `MediaBoxContent` wherever the file is drawn. Pan is a drag on the preview, active only above 100%.
- **Dynamic slides / token pipeline (v10.13)**: Custom Slides (and session TEXT items via the SessionRunner hook) store TEMPLATES with `{{scheme:argument#field|option}}` tokens (Core/SlideTokens/) resolved at PRESENT time. Grammar lives in `SlideTemplate.parse` (pure, tested — `{{{{` escapes, malformed stays literal, the `|option` may sit on the argument OR after the field). A NEW data source = ONE `SlideDataProvider` registered in `SlideTokenResolver.providers` — never special-case schemes elsewhere. Local providers (bible/song/date/time) resolve over SearchIndex PROJECTIONS (song `ccli`/`slide1` and `|ABBREV`-pinned translations are the only on-demand model fetches, predicate + fetchLimit 1). Remote (url/rss) go through `RemoteContentService`: hard 6s timeout, per-URL cache TTL 5 min, STALE fallback — a token may slow a present by at most the timeout, it can NEVER fail one (unresolved renders "—"). No live-ticking on the output in v1 — resolution happens per present. Editor UI: token WIZARDS („Inserează date” — verse/song/date/API-RSS cu „Testează”), never ask users to hand-write syntax; slide rows show the ⚡ token-count chip.
- **Adding to a service is the search in add mode**: "Add to the service" opens ⌘K, which stays open and adds with ⏎ until it is closed. Songs, verses, files and slides can be dragged onto a service too (`ServiceDrag.swift`). There is no composer
- **Sidebar**: services first (today's, the next two, all of them), then the libraries, then History. Settings are a window
- **Settings are a window of their own** (⌘,), each page a file in `Views/Settings/`. "Advanced" is a page like the others; it used to appear after ten clicks on the version number
- **Bible navigation is by COORDINATE (v1.1)**: `Core/Persistence/BibleNavigator.swift` (app-global `.shared`, invalidated on any `.libraryDidChange` naming Bibles) resolves `(module, book, chapter)` with a targeted `FetchDescriptor` + `relationshipKeyPathsForPrefetching = [\.verses]`, caches resolved passages by coordinate (cap 24) and caches the SPINE separately — `bookNumbers`, `chapterNumbers`, `chapterCounts` — because crossing a boundary needs only integers. NEVER walk `module.books` / `book.chapters` / `chapter.verses` to FIND something: stepping the live passage used to fetch every module, fault all 66 books, sort every chapter and then sort its verses ON EVERY ←/→ PRESS, and `book.chapters.count` in the book list faulted every chapter of every book per render (×3 inside `ViewThatFits`). `adjacentChapter` crosses into the neighbouring book and walks past books with no chapters; `prefetchNeighbours` warms both sides after a present. `LibraryManager.canAdvanceToNextChapter`/`canReturnToPreviousChapter` are STORED and recomputed in `refreshCachedVerses` — the preview panel reads them four times per render, so as computed properties they re-faulted the module spine every frame.
- **MEASURED on a real library (v1.1) — `TopPresenterTests/RealLibraryPerformanceTests.swift`**: the only performance evidence that counts. It opens a COPY of a real store (`TEST_RUNNER_TP_REAL_STORE=…/default.store`, always under the app container's `Data/tmp/` — the sandboxed test host cannot create Core Data's `_EXTERNAL_DATA` beside a store in `/private/tmp`), times the paths a service exercises with the OLD code re-implemented inline against the NEW, and writes a markdown table (`TEST_RUNNER_TP_PERF_OUT`). `RealLibraryScaleUp` imports `.tpsong` files from `TEST_RUNNER_TP_SCALE_SOURCE` until `TEST_RUNNER_TP_SCALE_TARGET` songs (Sunday's 40k came from `ExtraAssets/`). Skipped when unset, so CI never sees it. Every number below is from it, at 40 000 songs / 820 733 verses unless stated. **Do not "optimise" this codebase without running it first** — three of the changes in this section were guesses that measured WORSE before they were fixed.
- **`relationshipKeyPathsForPrefetching` makes SwiftData aggregate loops SLOWER (v1.1)**: `v.song?.id` over 39k verses took 19 s faulting and 25 s prefetched; `ver.song?.id` over 43k versions 24 s → 34 s. SwiftData materialises the full related object per row. Prefetch is right for ONE parent and its children (`BibleNavigator.passage` prefetches `verses` for one chapter); it is wrong for "every row of a table and its parent". Never add it to a loop without the harness.
- **The song index is a file, `SongCatalog` (2026-12)**: an SQLite database beside the store (`fileURL(forStoreAt:)`) with the line of each song, its words (FTS5), the marks a duplicate is told by, and the saved orderings. It is derived: delete it and it is made again. `sync` compares the row version Core Data keeps (`Z_OPT`) of every song with the one it saw last and reads only the songs whose number moved, so it needs nobody to tell it what changed. The store is only ever READ with SQL. `SearchIndexBuilder.songEntriesByWalking` remains for stores in memory, and is what the catalogue is compared with in the tests. `Song.webURL(inExtensionsJSON:)` is the static form both share.
- **What a song has in common with others is a `SongTrait`** (songbook, theme, style, language), a filter over the entries (`LibraryManager.listSongs(with:)`), shown as a chip in the list's header. The words of a song are its titles, authors, numbers and lyrics; a theme typed into the search found nothing. Another field of an entry means another column in `SongCatalog.create` and a higher `schemaVersion`.
- **A song edit updates ONE index entry (v1.1)**: post `Notification.Name.postSongChange([ids])` from anything that knows which songs it touched (editor save, verified toggle, move, create). It makes the change show sooner; what is read again is decided by `SongCatalog.sync`, whoever posted. In-memory stores go through `SongIndexState.applying`, which edits only the postings that changed (`TokenIndex.replacing`, `TokenIndex.removing`); `TokenIndexIncrementalTests` compares that with a full rebuild. Before this, one verified-toggle re-walked the library and contended the store with the next Bible step — the "15 s per verse" on a Sunday.
- **`TokenIndex.build` walks unicode SCALARS and runs chunked across cores (v1.1)**: 13.4 s → 3.1 s over 27 MB of lyrics. `TokenIndex.tokens(in:)` is the ONE tokeniser (build, incremental swap, and `searchTokens` all use its word rule); a `Character` walk on already-folded text paid grapheme segmentation for nothing. Chunks are contiguous ranges so concatenated postings stay ascending, which `match` relies on.
- **Ranking: precomputed, and sort LIGHT keys (v1.1)**: `SearchIndex.rankTable(for:)` packs `priority.rank` for every song once per (generation, rules) — rank is a function of the entry and the rules, never the query — and `PaletteSnapshot.ranks` carries it to the detached palette query. Inside `PaletteSearch.songBuckets` the thing sorted is `(index, rank, popularity, foldedTitle)`, NOT the entry: sorting 17-field entries with ten refcounted Strings retained/released ten Strings per swap, and that — not folding, not ranking, not bridged strings (all three were tried and measured flat) — was most of the 600 ms a 22 000-hit query cost. **3.9 s → 178 ms.** `SongIndexEntry.foldedTitle` is folded once at build time.
- **Chapter counts are the relationship's own COUNT(*) (v1.1)**: `BibleNavigator.chapterCounts` reads `book.chapters.count` per book, once per module, cached. It was rewritten twice on theory before being measured: prefetching every chapter object cost 89 ms cold, a `fetchCount` with a `$0.book?.id == bookID` predicate cost 252 ms (it joins through the UUID column, not the FK) — the original faults cost 22 ms and the cached form costs 16 ms.
- **Update channel is PERSISTED and the feed is immutable per release (v1.1)**: `UpdateChannel` (stable|beta) lives in UserDefaults (`updateChannel`) and seeds the Sparkle delegate; the old beta toggle was a plain `var` on the delegate and forgot itself on every launch. Stable items carry no `<sparkle:channel>`, betas carry `beta`. Every release has its OWN asset URL (`releases/download/v<full-version>/TopPresenter-<full-version>.zip`); the rolling `v<ver>-alpha` tag that overwrote one URL per push left 39 of 40 feed items pointing at bytes that no longer existed ("improperly signed"), all on the beta channel, so a fresh install on the stable default saw NOTHING. `appcast_upsert.py` drops every `-alpha` item (all verified 404), caps items PER CHANNEL (`MAX_ITEMS_PER_CHANNEL`, 10) and writes `sparkle:minimumSystemVersion` from `MIN_OS`.
- **The updater on the developer's Mac fails because the app is AD-HOC SIGNED (v1.1, measured)**: with the installed 0.1.0, every Sparkle check hangs 60 s and fails with `NSURLErrorDomain -1001 "The request timed out"` on the feed URL, while Little Snitch's network extension logs `Could not find app info … No current verdict available` at the same millisecond — it cannot identify a process with `Signature=adhoc, TeamIdentifier=not set`, so it never issues a verdict and the flow is held until the app gives up. The feed, the channel logic and Sparkle were all fine (`curl` fetches it instantly; the EdDSA signature verifies). This reproduces on ANY Mac with a Network-Extension firewall. Fixes: a Developer ID signature (CI does it when the six signing secrets exist — see the workflow) or, per machine, an explicit Little Snitch allow rule for `/Applications/TopPresenter.app`. Diagnosis tools: `/usr/bin/log show --predicate 'process == "TopPresenter" AND subsystem == "org.sparkle-project.Sparkle"'` and `… 'subsystem CONTAINS "obdev"'`. **`log` in this repo's Bash sandbox is zsh's builtin, not `/usr/bin/log` — always use the full path, or every query silently returns nothing.**
- **Release paths (v1.1)**: `main` push / PR = build + tests only. `beta` branch push = `v<MARKETING_VERSION>-beta.N` (N = highest existing + 1), pre-release with immutable assets, feed item on `beta`. Tag `v<MARKETING_VERSION>` (no `-`) = stable release + feed item with no channel; the tag must equal the project's `MARKETING_VERSION` or the build fails. The bundle's `CFBundleShortVersionString` is set to the FULL string (`1.0.1-beta.3`) at build time so the About box, the Versions list and the feed agree; `CFBundleVersion` is the run number, monotonic across every branch and tag, which is what Sparkle compares. The `github-pages` environment must allow the `beta` branch and `v*` tags (both rules are set).
- **Library sweeps never run in `body` (v1.1)**: a filter/sort/group pass over `SearchIndex.songs` belongs in `.task(id: <inputs>)` writing `@State`, never in a computed property `body` reads. `SongListPanel` had `filtered` (computed) read three times per render plus a grouping pass — four sweeps of 40k entries every time anything re-rendered the panel, including selecting a song. The input struct must name EVERY dependency (query, sort key, each filter, `index.generation`, `pinStore.pinnedSongIDs`, `priority.rules`) or the list goes stale. Same rule for `SongSlideFilmstrip.slides` (`buildSongSlides` decodes every section's `linesJSON`) and the per-version chord map (`SongChordIndex`). `SongSlide.id` is derived (`"<sectionKey>#<index>"`), NOT a fresh `UUID()` — a minted id makes `ForEach` treat every slide as new and rebuild every thumbnail.
- **Every library mutation NAMES its kind (v1.1)**: post via `Notification.Name.postLibraryChange(.song)` — never a bare `.libraryDidChange`. An un-named post means "assume everything", and `SearchIndex.rebuildNow` then re-walks the whole song library (three full-table fetches) because a photo was deleted or a session renamed.
- **Songs can be CREATED, not only imported (v1.1)**: `SongFactory.create(title:in:context:)` makes a song with its Original version, one empty verse section and the flattened `SongVerse`, so it is editable AND presentable immediately. New songs land in the collection marked `sourceFormat == SongFactory.manualSourceFormat` ("manual") — matched on the marker, never the localized name, so renaming it does not start a second one. A new song is made in the editor's own context (`SongEditRequest` without a song) and is in the library from „Gata” on; the factory does not save.
- **Section kinds and labels (v1.1)**: `Core/SongSections.swift`. `SongSectionKind.classify` maps whatever an importer wrote (`chorus`/`refren`/`estribillo`/`Pre-Chorus`…) onto a canonical kind — longest-prefix first, so "prechorus" is never read as "chorus", and anything unrecognised stays `.other` (forcing it to `.verse` renumbers the projector). `SongSectionLabeling.names(forTypes:…)` says which part each is (`SongPartName`: kind, number, count, what the song wrote, language), and `text(_:)` writes it: a verse as its place among the verses („2/4"), other kinds by name, numbered only when there is more than one. See "What a part of a song is called". `songTypeColor`/`songTypeLabel` are shims over the enum — do not reintroduce parallel string switches.
- **Result priority is the operator's, and configurable (v1.1)**: `Core/Search/SongPriority.swift` — ordered `SongPriorityBand`s over a fixed set of `SongFacet`s (songbook/author/collection/source/website/language), each with an ordered value list; `restrictedToValues` is what separates "any song with an author" from "songs written here" (a value of a facet every song has). Persisted by `SongPriorityStore` (app-global, UserDefaults). Applied INSIDE the relevance buckets of `PaletteSearch.songBuckets` — relevance still wins, priority breaks ties, and priority outranks popularity because one is configured and the other inferred. Edited in Settings ▸ Cântece, whose value picker is fed from `SearchIndex.songs` so a book name cannot be typed in a form that silently matches nothing.
- **ONE song ranking (v1.1)**: ⌘K and the Songs tab both call `PaletteSearch.songBuckets`/`rankedSongList` — title-prefix, then title-contains, then lyrics/author, with the fuzzy fallback. The Songs tab used to AND-match and render alphabetically, so the same query ranked differently per box and one typo returned nothing. While a query is active the browser shows ONE flat section (A-Z headings would scatter the ranking) and `ScrollViewReader` reveals the selected song — ⌘K selected results the list never scrolled to.
- **List-row perf invariants (v10.7)**: (1) NEVER stack `.onTapGesture(count: 2)` + `.onTapGesture` on a row — AppKit waits out the double-click interval before delivering the single click; use `.gesture(TapGesture(count: 2))` + `.simultaneousGesture(TapGesture())` (see BibleVerseRow). (2) JSON-backed @Model computed vars (`BibleVerse.runs` & friends) must NEVER decode per row render — go through `VerseRunsCache`. (3) Row selection checks read `libraryManager.selectedVerseIDs` (Set, maintained by `didSet` on `selectedVerses`) — never `.contains` over the model array.
- **Values of the window in front reach a menu only when it is opened** (`@FocusedValue`, `@FocusedBinding`): they may choose its words, but an item is never `.disabled` by one, and its shortcut posts a notification that the key window takes (`onKeyWindowNotification`)
- **Toolbar — customizable**: `.toolbar(id: "tp-toolbar-v6")` — the id keys the customization macOS keeps. It holds the sidebar button, the search field that opens ⌘K, the menu "Room" with the display of the output, and at the end the button of the right side; black, freeze and the look editor can be added with Customize. New things are made with the + beside the filter field of their own list. Every item needs a stable `ToolbarItem(id:)`; a second item with the same id is an `NSToolbar` assertion. A new id resets the layouts people made
- **Search**: ⌘K owns global search; there is no second search path. A library's own field filters that library (⌘L). ⏎ makes the result next, ⌘⏎ shows it now, ⌥⏎ adds it to the service, ⌘O opens it. The panel at the right keeps its buttons at one height whatever is chosen; the foot names the service, what was added last, and takes it back (`SessionRunner.remove`). The name of a Bible book alone comes after the songs that are called so, except on the Bible page
- **Bible page**: books and chapters on the left, the open chapter on the right as text with the cuts of its slides drawn in it. A click on a slide makes it next, a double click shows it; ⌘ or ⇧ with a click marks verses, which make one slide. ⌥← ⌥→ go to another chapter, ⌥↑ ⌥↓ to another book
- **Tabs name themselves**: `WindowTitle` derives the title per module (bible: "(RO) EDC100 – ref", songs, media, schedule: session name + date through `WindowTitle.scheduleTabDetail`). There is no rename command
- **Media is a PRESENTABLE module (v10.4)**: MediaView = type tabs (Toate|Foto|Video|Audio) + rich grid (video/audio `durationSeconds` badges, artwork thumbnails via async `MediaThumbnailFactory`) + search on `libraryManager.mediaLibraryQuery`; selection = `libraryManager.selectedMediaItem` (NO notifications). What follows a picture is the one beside it in the grid as it is filtered (`MediaLibrary.filter(...)`, handed to `Cues` as the row). ALL "present media" paths go through `MediaPresenter.present` (fullscreen image = `pm.showMedia(kind:"image")` decodes the NSImage inside the caller's security scope → `LiveContent.mediaImage`; video = shared `VideoPlayerService`; audio = plays only, never claims the output). New media kinds = a `MediaKind` case + classify rule + icon
- **Sessions (v10.4)**: `ScheduleItem.payloadJSON` (= `SessionItemPayload`, resilient Codable) stores STABLE refs — song `HistoryStore.songKey` (+ optional versionID, and versionName with versionPlace: several arrangements can have one name), bible translation-abbrev + book/chapter/verse numbers, media id + name fallback; `title/content/subtitle` remain display SNAPSHOTS. Resolution via `SessionService.resolve` (registry of `SessionItemResolving` per itemType — extend there, don't grow a switch); misses → `.missing` (greyed row + ⚠, runner skips). `SessionRunner` (app-global @Observable) is THE ONLY presenter for schedule items — slide-by-slide next/prev (songs expand via `buildSongSlides` with the CURRENT song options at present time), jump-to-item, `presentOnce` for one-shots. „Adaugă la sesiune" = shared `AddToSessionMenu` fragment in the Bible verse / song / media context menus („Sesiune nouă…" creates instantly, no sheet). `.tpschedule` = FLAT JSON (`SessionArchive`, schemaVersion 1, format "TopPresenter Session" REQUIRED on import) + `requiredMedia` manifest; media re-links by id→name on import — media files are NOT embedded
- **Sidebar destinations**: `SidebarItem.numbered` are ⌘1–⌘5
- **Single output window**: `OutputWindow` has it (see "The output's window and its display"). Its `WindowGroup` is `.restorationBehavior(.disabled)`: macOS opened the one of the last time beside the one opened at launch, and there were two outputs over each other
- **Song verified flag + edit log (v10.2)**: `Song.verified` (Bool, round-trips through GOAT — `songDictV2` writes `"verified"`, `TopPresenterSongImporter` reads it), `Song.modifiedDate` (drives the Recente sort), `Song.editLogJSON`→`editLog: [SongEditEntry]` (coarse change log, INTERNAL — not exported). Library: verified badge, "Doar verificate" filter + `verificat`/✓ search token, sort by `SongSortKey` (A-Z/Artist/Carte/Limbă/Recente). Deleting a slide in the strip removes the section behind it, after a question
- **Song editor (2026-12)**: `Core/SongEditSession.swift` holds what the window (`SongEditorWindow`, one for each song) does: open, save, leave without saving. It keeps a GOAT snapshot taken with a FIXED date (`snapshot()`), so "has anything changed" compares the song and not the moment of the comparison — with the export time in it, opening a song and pressing Gata moved it to the top of Recente. Gata writes the edit log from `ImportService.summarizeChanges(old:new:)`
- **Facts of a song (2026-12)**: `Core/SongFacts.swift`. Author, key, songbook… are kept by each arrangement and, for the library and the search, by the song, which has those of its ORIGINAL arrangement. The editor and the ★ button both go through `SongFacts`; the button used to copy the songbook and leave the rest
- **Sections of an arrangement (2026-12)**: adding, moving, removing, duplicating and the play order are in `Core/SongVersionEditing.swift`, for the editor and the slide strip. Labels are numbered within their kind
- **Song library browse**: the browser's query lives on `LibraryManager.songLibraryQuery`, so the facts of the selected song (artist, songbook, language, style, theme) can set it and find what is alike. Rows are grouped under headings by the active sort (Recente is one flat list), as a list or as cards (`SongListRows.cards(in:)` cuts the same rows into lines of cards). `Song.sourceFile` (file name, stamped at import) + `Song.webURL` (best-effort address out of `_extensions`) are shown with the song
- **Unified z-order for EVERY box** (sections + custom + media interleaved): per-profile `boxOrder` token list ("section:<raw>" / "custom:<uuid>" / "media:<uuid>"), reconciled via `orderedBoxTokens()` (pure — safe in view body; new boxes land on top, media defaults to the back). The output, the preview card and the editor's canvas all draw this order, each box with `LayoutBox` — never hardcode section/media layering again. Reorder by dragging in `BoxList` (front first) or with the menu of a box
- What can be done with a box is ONE menu, `BoxActionsMenu`, on the canvas and in the list: they were two, and "Elimină" hid the box in one and deleted it in the other
- Hidden boxes are COMPLETELY invisible everywhere — cards AND editor canvas pass `showsHiddenBoxes: false`; the only place a hidden box appears is the list of boxes (dimmed, eye to re-enable)
- The GLOBAL text palette includes weight (`globalWeightRaw` — inherited by every section whose design default is regular), vertical alignment (`globalVAlignRaw` — inherited when a box's `vAlignRaw` is empty), and opacity (`globalTextOpacity` — multiplied into non-customized boxes). Every option must exist at BOTH levels — never add a per-box style control without its global counterpart
- The Fundal tab shows the global background + the EDITED profile's own background only — switch profiles in the editor header to set the others

### Multi-Window Tabs
- Each main window/tab owns its OWN `AppState` + `LibraryManager` (created in `MainWindowRoot`) — different tabs can browse different modules with different Bible sources. `PresentationManager`/audio/video are app-global: ONE output, whichever tab presses Show drives it
- File ▸ Filă Nouă (⌘T) opens a new window that joins as a native tab (`tabbingMode = .preferred` set in `WindowReader`); capped at 10 main windows
- **Notification handlers in window-hosted views MUST use `.onKeyWindowNotification(_:perform:)`** (WindowNotifications.swift), never raw `.onReceive` — otherwise every tab reacts to every menu command. Output-wide commands (black/freeze/clear/font size) are handled ONCE by `PresentationCommandRouter` (created in App.init), never per window With another window in front (Settings, an editor) the frontmost main window comes forward and answers (`MainWindows.front`); with none, `OpenFileRouter.openWindow(for:)` makes one and gives it the command.
- No `Spacer` in the label of a `ToolbarItem(id:)`: SwiftUI takes the whole item for a flexible space and shows nothing. `.frame(maxWidth: .infinity, alignment: .leading)` stretches it
- `.navigationSplitViewColumnWidth` is the LAST modifier of the sidebar's content; under `.toolbar(removing:)` it is not seen and the column is 140 wide
- Every window is given `.windowGrounds()` (grey for switches and menus, the title bar on `Palette.panel` before macOS 26)
- `ToolbarItem(id:)` everywhere in the main toolbar, and nothing may add a second sidebar toggle (see the Toolbar bullet above)

### Layout Undo / Redo
- `registerLayoutUndo()` keeps a copy of the look and of which theme it is (`LookStep`) before a change; changes less than 0.8 s apart are one step, so a drag is one. `mutate…`, `commonText`, `background` and putting on a theme call it. `withoutUndo { }` is for changes that are none of the operator's (a renewed bookmark)

### Fixed Text Box Layout (the layout system)
- Four FIXED built-in text boxes — verse content, reference/title, translation name, subtitle — each a `PresentationManager.TextBoxFrame` (normalized 0…1 x/y/width/height of the target screen), plus user-created `CustomTextBox`es (own text + style, stored in each profile)
- **Boxes never move or resize with their content.** Text is laid out INSIDE its box (horizontal alignment from text settings, per-box vertical alignment `BoxTextStyle.vAlignRaw`, falling back to `globalVAlignRaw`); `padding` is the inner horizontal inset
- Persisted inside the profile blob (`pm_layoutProfiles`); always go through `boxFrame(for:)` / `setBoxFrame(_:for:)` — overloads take `TextBoxSection` or `BoxIdentity` (`.section(...)` / `.custom(UUID)`) and clamp via `TextBoxFrame.clamped()`; a freeze keeps them with the rest of the look
- **Resolution adaptivity:** font sizes are authored at a 1080-point reference height (`PresentationManager.referenceScreenHeight`) and multiplied by `fontScale(forHeight:)` at render time (`BoxCanvas`). Normalized boxes + scaled fonts = the layout adapts automatically to any resolution / aspect ratio / PPI.
- `VerseFitter.size(…)` expects screen-scaled size and padding; boxes without auto-fit use `minimumScaleFactor`
- Bible auto-fill: `library.autoFillVerses(in: pm.verseBoxMeasure)`, `versesThatFit(_:)`. When the measure changes the selection is filled again; what is live is laid out again in place and never shown anew
- Do not reintroduce box geometry that follows the content (offset, scale or padding of a section, a frame around the text's bounds)

### Look editor (`Views/Presentation/ThemeEditor/`)
- `LookEditor` is THE home of styling: `EditorCanvas` on the left (drag, resize, select, right-click, arrow keys 1%/⇧5%), the inspector on the right. What is chosen at the left decides what the inspector shows: a box (`BoxInspectorTab`: place, source, look, effects), or background, all texts, transitions (`PresenterTabs`). The inspector has no tabs of its own: two of them were called "Text", and "Background" was on both sides. Rows of the panel are `LayerRow`, groups that fold are `FoldingSection`, with the heading over the frame. The look and the effects of a box used to be in the tabs of the whole presenter
- `EditorSample` is what the boxes hold while editing: what is live when it belongs to the edited presenter, else what is chosen in its module, else an example
- One window for the app. The dock, the toolbar and the Presentation menu open it with `EditLookButton`, directly and not by a notification: that was heard only by a main window in front
- The canvas draws with `LayoutBox`, like the output and the cards (see "One drawing of a slide")
- Every box shows its DATA SOURCE. Built-in sections can be hidden (per-profile `visibility`) or removed (`removedSections`); custom boxes can be duplicated
- **Sources are configurable on EVERY text box**: built-in sections default to `"auto"` (their natural field — keep that default) but can be overridden via `pm.sourceRaw(for:)` / `setSourceRaw` to any live field (mainText/reference/translation/subtitle), static text (`pm.staticText(for:)`), or date. Custom boxes default to `"static"`. All of them are read by `SlideValues.text(source:…)`
- **Media boxes** (`PresentationManager.MediaBox`, stored per profile): image/GIF/video overlays with opacity, corner radius, edge feather, fit/fill, and `showOnRaw` content filters (always/bible/song/text). The one with the source "live" (`isLive`, one per layout, in Media from the start) shows the photo, video or page that is live. `MediaBoxViews.swift`: videos of a box loop muted via AVQueuePlayer+AVPlayerLooper and PLAY ONLY on the real output (cards and editor show a still)
- The cost of an inspector tab is AppKit control creation, about linear in the controls on screen (debug build, main-thread CPU: segmented `Picker` ~10 ms, menu `Picker` ~8.6 ms, `Slider` and `Toggle` ~5.8 ms, `ColorPicker` ~3 ms). Only the open tab is built: a `ZStack` of all of them measured 462 ms against 95 ms, because a parent that needs its children's size defeats lazy containers inside it
- Over the slide only the chosen box has a strong line, its name and corners (`ChosenBox`, drawn over all others); a hidden one is there only while its row is chosen. The frames are an overlay outside the clip of the slide, so that corners at its edge stay whole
- Never attach `.help()` (or other modifiers) to tagged segmented-picker items — it breaks tag matching and the tabs stop switching
- Box drag/resize gestures MUST measure in the overlay's named coordinate space (`TextBoxEditOverlay.canvasSpace`) — measuring in the moving view's own space feeds back into the gesture and the box shakes

### The interface: one way for each thing (2026-12, drawn anew)
`docs/DESIGN.md` is the design language (measures, colours, words, states, keys) and `docs/MASTER-PLAN.md` where it goes: scenes with layers, several screens, streaming. `docs/FEATURES.md` says where everything the released version could do is now. Before adding a control, look for the one there is:
- **A window is** sidebar · page (list and stage) · output column. The column is the same on every page: what the room sees, what comes next, Back and Show, Black, Hide text and Freeze. Under them is the dock: lines that say what is set (`DockLine`), one open at a time, none at first. Something new in the column is such a line or it does not belong there: nine blocks had come together, all open at once. Nothing on a page shows a slide by a button of its own
- **A click never changes the screen.** On a row it opens, on a slide it makes it next; a double click shows. The single click does not wait for the double-click interval
- **The way back** is `PlaceButton`: the live picture and the next one open the page their slide is on (`CueSource` → `LibraryManager`, `serviceItemToOpen` for a service). It changes neither of them
- **Black, Hide text and Freeze** print their keys only where the words leave room for them (`ViewThatFits`); the words of a language are kept short instead of being shrunk
- **Buttons are the styles in `Buttons.swift`**: `.primary` (one in a view: what it is for), `.tile` and `.smallTile` (a word on a ground), `.quiet` (a word or a sign with a ground only under the pointer). "Add a …" is a `.smallTile` on every page (the header of a page makes everything `.quiet` that has no style of its own), `.inkMenu()` for a menu of values. A sign alone inside a field or a row is `.borderless` in ink. The large ones of the output column are the same styles with a height. A sign alone always has a tooltip and a label for VoiceOver. A button with another shape is a mistake
- **Slides are drawn by `SlideCard`** with the look they will have, chequered where a look has no background. Large grids and lists of songs go through `VirtualList`
- **The id of a row in a wall of slides carries its part** (`SlideWall.Row`). With `ForEach(…, id: \.self)` over places inside several sections, rows with the same number were taken for each other: a song's cards stood under a passage, and the song opened before stayed on the page
- **Measures and motion**: `Surface.swift`. `Corner.small/control/slide/card/panel/floating`, `Motion.quick` (answers the pointer) and `Motion.standard` (arrives, leaves, resizes), `.motion(_:value:)`, which does nothing with Reduce Motion on, `.floatingSurface(in:)` (Liquid Glass from macOS 26, material before)
- **A line round something is `shape.edge(colour, lineWidth:)`**, never `.strokeBorder` in an `.overlay`, and a button's `contentShape` is `.rect`. Drawn as a line, 7 % of the rounded shapes between 24×20 and 300×120 count their exact middle as their own (macOS 15.8, `Path.contains`), and a click there went to the line and not to the button or field under it; filled ones have a gap there at a few heights (24 with a radius of 9, 29 with 10, 44 and 48 with 18 or a capsule). `edge` takes no clicks.
- **Sheets with a list** are a `SheetFrame`: title, a line about it, the list, the buttons at the foot. Editors (song, look) and Settings are windows, so that a service can go on beside them
- **Deleting** goes through `confirmDestructive`, which names the thing. Its menu item has no "…": that is for an item that asks for something more than a yes (a name, a file, a window)
- **Text of several lines** is a `MultilineField`. `TextField(axis: .vertical)` takes Return as "done" on the Mac
- **A failure the operator can do something about** says so in the notice itself (`AppNotices.failed(_:_:action:)`): with the media box hidden, "Show the Box". It stays until it is closed; a click that could not be followed is `refused(_:_:)`, which leaves by itself
- **Looks**: `ThemeActions.swift` has the one menu for a look and the one for all of them, for the dock and the editor
- **⌘K**: a result and a recent item lead to the same `PaletteTarget`; making it next, showing, opening and adding are asked of the target. A recent verse belongs to the translation it was found in
- **Import** has one sheet (`UniversalImportSheet`) and one plan; the choices appear when there is something to decide
- An empty page is an `EmptyStage` that says what it is for and offers the action; a filter without a hit is `NothingFound`

### Sandbox Persistence
- The app is sandboxed (`com.apple.security.app-sandbox`); any user-chosen file that must survive relaunch needs a **security-scoped bookmark**, not a raw path
- Background image: bookmark stored under `pm_backgroundImageBookmark` (set in `setBackgroundMedia`, removed in `removeBackgroundMedia(for:)`)
- Media files: `MediaItem.bookmarkData` / `resolvedURL`

### Import Pipeline Rules
- **NEVER spawn child processes (ditto, unzip, …) to read user-selected files** — children of a sandboxed app do NOT inherit the user's file-access grant, so extraction fails. PowerPoint files are read in-process, `.pptx` via `ZipArchiveReader` (Services/Import) — central directory + stored/deflate entries through the Compression framework (`COMPRESSION_ZLIB` == raw DEFLATE)
- Import file pickers (Bible + Songs) are intentionally UNRESTRICTED (no allowedContentTypes) — the selected format decides parsing; restricting types made .pptx unselectable. Keep them unrestricted

### Bible format = the GOAT superset (schemaVersion 1.0.0)
- **TopPresenter Bible JSON** (`schemaVersion: "1.0.0"`) is the superset of every format. All rich fields are OPTIONAL (empty when a source lacks them); `text` is always present for display/search. Decoding is version-agnostic + resilient (decodeIfPresent) — the importer keys on field presence, never on `schemaVersion`, so older/plainer files still import.
- Per-verse: `text`, `runs?[]` (`{text, kind, strong?, morph?, gloss?}`, kind = `plain|woc|add|divineName|quote` — carries red-letter + italics + Strong's + interlinear gloss at sub-verse granularity, concatenation reproduces `text`), `footnotes?[]`, `crossReferences?[]` (`{label?, targets[]}`; legacy `{references[]}` still decodes), `hasWordsOfChrist`, `gloss` (verse-level interlinear reading). Per-chapter: `headings?[]` (`{beforeVerse, level, text}`). Per-book: `nameEnglish`, `abbreviation`, `introduction`. Per-translation: `versification`, `canon`, `nameLocal`, `languageName`, `copyright`, `about` (foreword essays), `source`, `year`, `direction`, `hasWordsOfChrist`, `hasStrongs`, `incomplete`. Every level also carries `_extensions` (stored as `extensionsJSON`) so unknown/future fields round-trip. **The SwiftData model stores the COMPLETE superset losslessly** (BibleModule/Book/Chapter/Verse extended 2026-06-16; all additive optionals → lightweight migration); rich arrays as JSON strings (`runsJSON`/`footnotesJSON`/`crossRefsJSON`/`headingsJSON`); shared Codable types (`VerseRun`/`BibleHeading`/`BibleFootnote`/`BibleCrossRef`) in `BibleImportProtocol.swift`; `BibleRichData.encode` stashes them. Import → store → re-export is fully lossless; other formats (OSIS/USFM/MySword/Zefania) import/merge into the same DB and re-export as `toppresenter_json`.
- **Casete (box) Bible sources** (`PresentationManager.sourceOptions` "bible" case → `SlideValues.text(source:)`): beyond `mainText`/`reference`/`translation`/`subtitle`, the Bible profile offers `heading`, `footnote`, `crossReference`, `gloss`, `strongs`. `LiveContent` carries these (populated by `showBibleVerse(...)`); `LibraryManager.selectedVerses{Footnotes,CrossRefs,Heading,Gloss,Strongs}` derive them for the live selection.
- **Format feature matrix** (importers now CAPTURE these instead of stripping): headings (OSIS `<title>`, USFM `\s`, eBiblia `headings`); red-letter, italics, divine names, Strong's, notes and cross-references from every format that has them, through `BibleChapterBuilder`. `ExportService.exportToTopPresenterJSON` emits the full v2 schema — import any format, re-export the GOAT.
- **eBiblia data layer (reverse-engineered live, 2026-06-16)**: verses `eb<code>:BB:CCC:VVV`; extras `eb<code>-res:…` with key suffixes `t`(heading)/`x`(cross-ref)/`f`(footnote); front matter/foreword in the single `ebart:b:<code>` article (no separate book-intro keys); name in `ebart:b:t:<code>`. Verse markup `scrapers/lib/bible-text.mjs` reads: `<span class='Isus'>`→woc, `<em>`→add, inline `word<sr>G..</sr>`→Strong's (KJV), interlinear `<i><wd>W</wd><sr>S</sr><mf>M</mf></i>` (astl) and `<i><wd>W</wd><sr>S</sr><en>gloss</en></i>` (enint)→runs with `strong`/`morph`/`gloss`. `<sr>`/`<mf>` strong+morph exist in KJV and the whole interlinear family, not just interlinears.
- **Red-letter theme** (`PresentationManager.wocStyleEnabled` + `wocColorHex`, theme-persisted, Bible profile only): the output verse box composes `SlideValues.mainRuns` and colors `kind == "woc"` runs; the verse-show path threads `runs:` from the selected `BibleVerse` (single-verse only; multi-verse blocks render plain). Editor row in Text tab. Populated by OSIS/USFM **and** the eBiblia scraper (`<span class='Isus'>`→woc, `<sr>`→strong, `<mf>`→morph, `<en>`→gloss).
- **Duplicate-on-import** (`ImportService`): `DuplicateResolver` (contentID, then abbreviation + language) + `BibleConflictResolution` (ask/replace/merge/keepBoth/cancel). `.ask` throws `BibleConflict` (with stats) for the UI dialog; `.merge` fills only missing books/chapters/verses (existing verses win); `.keepBoth` disambiguates the name. BibleView shows the dialog; batch/drag-drop default to `.keepBoth` (non-destructive).

### Adding a Bible Importer
1. Create `Services/Import/MyFormatImporter.swift`
2. Conform to `BibleImporter` — implement `format` and `parse(fileURL:) async throws -> BibleImportResult` (populate the optional rich fields where the format provides them)
3. Add the format case to `SupportedBibleFormat` in `Constants.swift`
4. Add a case to the switch in `ImportService.makeBibleImporter(for:)` (a fresh importer per import; there is no shared registry). `ImportCatalog` derives the open panel, the folder walk and the classifier from the `Supported*Format` enums

### Adding a Song Importer
Same pattern — conform to `SongImporter`, add to `SupportedSongFormat`, add a case to `ImportService.makeSongImporter(for:)`.

---

### Testing Gotchas
- When inserting a declaration above an existing one, check the line ABOVE the anchor: `@discardableResult`, `@ViewBuilder` and friends sit on their own line, and anchoring on the `func` slides the new code between the attribute and its function. It compiles as a duplicate attribute on YOUR declaration, which reads as if your code is wrong. This has cost time three times
- **Tests must build managers with `makeTestManager()`, never `PresentationManager()`.** The test host runs inside the REAL app bundle, so a manager on `UserDefaults.standard` reads and writes the operator's actual saved layouts, themes and settings — running the suite used to overwrite real data, and left every test depending on whatever the previous run happened to persist. `makeTestManager()` gives the manager a throwaway store, displays of its own (`TestDisplays`) and a theme media folder in the temporary directory. Pass the SAME `makeTestDefaults()` store to two managers only when the point is that a setting survives a relaunch (`whatToDoIsKept`). Guarded by `TestIsolationTests`
- **Commits made with git plumbing SKIP the pre-commit hook.** `git commit` porcelain hangs in the sandbox, so commits go through `write-tree`/`commit-tree`/`update-ref` — which bypasses `scripts/hooks/pre-commit` and therefore the README i18n table it regenerates. CI's `i18n_coverage.py --check` then fails on a stale table. **Run `python3 scripts/i18n_coverage.py` before committing whenever you added a `String(localized:)`**, and fill the new keys in `Localizable.xcstrings`. The script now exits 1 when any key lacks an `en` entry — English is the base language every other one falls back to, so a gap there shows the raw key text (often Romanian) in EVERY locale. See "English is the base language" under Localization
- A hermetic manager starts from DEFAULTS, not from whatever is on disk — a test that needs a stored value must write it through the manager (or seed its store) first
- Run unit tests with `-only-testing:TopPresenterTests` — the UI test target launches the real app and needs Accessibility permissions (it fails/hangs headless)
- **After a push to `main` look at its run on GitHub** (`gh run list`): the same tests are the gate of a release. On 2026-12-25 six pushes in a row had failed there, unseen, on tests that allowed ten seconds for something and waited 36 for their turn. A wait in a test is a loop that ends when it is so, with a minute as its limit
- **Run the unit tests in ONE host** (`-parallel-testing-enabled NO`, in the workflow too). With several, Xcode's summary said "0 failed" while one host had crashed: look at the exit code, not only at the summary
- **A library on disk in a test belongs into `libraryFolder(_:)`, which is emptied at the next run, never into a folder that the test deletes at its end.** A SwiftData context saves itself a moment later, from a timer. With its folder gone Core Data throws there, outside of any test, and the whole host ends in the name of whichever test runs by then
- A picture made by `ImageRenderer` lies on a surface that macOS takes back. Core Image then draws nothing ("volatile backing surface"), and only inside the app, not in a small program. `CIImage.copied(_:most:)` copies it into a buffer of our own first; without it the stream and its recordings were black
- `TopPresenterTests/UISmokeTests.swift` is the UI driver (`docs/UI-DRIVER.md`), not a test of anything: it runs only when `TP_UI_DIR` is set
- A macOS permission dialog waiting for an answer stops the test host from launching ("The test runner hung before establishing connection"). One is raised by launching a differently signed build under `com.robyrew.TopPresenter`; never do that
- Test targets MUST carry `DEVELOPMENT_TEAM = FJHAUWNNBH` like the app target; without it the xctest bundle is ad-hoc signed and dlopen rejects it ("different Team IDs")
- If results look stale (old failures at shifted line numbers, missing new tests), `touch` the test file and rebuild — Xcode occasionally reuses a stale test bundle
- **`-only-testing` at the individual Swift Testing function level silently matches NOTHING and still reports `** TEST SUCCEEDED **`.** Filter at the SUITE level (`-only-testing:TopPresenterTests/PresentationManagerTests`) and confirm the run actually printed `Test case …` lines before believing a green result
- **`await writer.finishWriting()` and `AVAssetExportSession.export(to:as:)` do not go into one module** (Swift 6.2.4). For both the compiler makes the helper "completion handler block implementation … () -> ()",
  one with a checked continuation and one without, under one name; the linker keeps one, and the caller of the other ends in `swift_continuation_resumeImpl`. It is called with its completion handler
- **`makeTestManager()` is headless, and that is load-bearing.** The output window is found through `NSApplication.shared.windows` — process-global — so every test manager used to drive the test host's REAL presentation window. When that window exists and is hidden, a show comes 60 ms late, and any test asserting right after a show reads stale content. Tests that hide it (`hideOutputNow`, an `ask` disconnect) therefore changed the behaviour of every test running in PARALLEL with them, and `liveContentCarriesVerseRuns` failed about one run in five with nothing in its own body to explain it. The windows are injected now: `makeTestManager()` passes none, and the tests that are genuinely about staging use `makeStagingTestManager()`, which owns its window. Guarded by `atestManagerIsHeadlessSoEveryShowAppliesImmediately`
- **A flake like that will not reproduce under `-only-testing`.** Cross-test interference through process-global state only shows in a full parallel run, and only sometimes — so "passes in isolation" is evidence of a race, not of correctness. Confirm a fix with at least five consecutive full runs

## Release & Versioning

### DMG installer UI (v10.13)
The CI DMG is the classic drag-to-Applications window: committed background `Packaging/dmg-background.tiff` (hi-dpi; regenerate via `swift Packaging/generate-dmg-background.swift` + the `tiffutil -cathidpicheck` line in its header) + `create-dmg` with window 660×420, icon size 128, app at (165,190), `--app-drop-link` at (495,190), volume icon from the app bundle. Geometry in the workflow and the generator MUST stay in sync. create-dmg is AppleScript/Finder-driven → the workflow retries 3× and falls back to a plain `hdiutil` DMG (release never dies over cosmetics); a mount-verify step asserts app + Applications link + `.background`.

### Versions (v1.1)
- `MARKETING_VERSION` in `project.pbxproj` is the version being worked on. The line is `1.0.x`: after each stable release bump the patch (`1.0.0` → `1.0.1`) on `main` and merge `main` into `beta`.
- There is NO alpha. A push to `main` builds and tests and publishes nothing. The rolling `v<ver>-alpha` release is history (see the measured section above for what it did to the update feed).

A publishing run (the `beta` branch, a version tag) is never cancelled by a later push: it queues (`concurrency.cancel-in-progress` is false for those refs).

### Betas — push the `beta` branch
- `git push origin beta` → CI derives `N` = highest existing `v<MARKETING_VERSION>-beta.N` + 1, builds with `MARKETING_VERSION=<ver>-beta.N`, creates the tag, publishes a GitHub pre-release with assets named by the full version, and adds a feed item on the `beta` channel.
- Never create a `-beta.` tag by hand: the workflow refuses tags containing `-`.

### Stable releases — tag `main`
1. `MARKETING_VERSION` must already be the version you are releasing (the build fails if the tag disagrees).
2. `git tag v1.0.0 && git push origin v1.0.0`
3. The `release` job publishes the GitHub release (marked latest) and a feed item with no channel, which every install sees.
4. Then bump `MARKETING_VERSION` to the next patch on `main`.

### Build (unsigned, for CI)
```bash
xcodebuild \
  -scheme TopPresenter \
  -project TopPresenter.xcodeproj \
  -configuration Release \
  -derivedDataPath build \
  -destination 'platform=macOS' \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=YES \
  DEVELOPMENT_TEAM="" \
  clean build
```
`CODE_SIGNING_ALLOWED=YES` with the ad-hoc identity is what applies the entitlements (sandbox, Sparkle's mach lookups); a bundle built with `NO` has none. CI also passes `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` (the workflow's Build step is the reference). Ad-hoc builds require users to right-click → Open, or run `xattr -cr TopPresenter.app`.

### Signing invariant (DYLD Team-ID crash)
CI re-signs the packaged app UNIFORMLY, inside-out (Sparkle XPCs → Autoupdate →
Updater.app → Sparkle.framework → the .app, `--preserve-metadata=entitlements`) and then
`codesign --verify --deep --strict`. Two modes, chosen by the secrets: ad-hoc (`-`, NO
`--options runtime`: hardened runtime with team-less signatures fails library validation), or
Developer ID (`MACOS_CERTIFICATE_P12` + `MACOS_SIGNING_IDENTITY`: `--options runtime --timestamp`,
then notarised; the sign step sets `DEVELOPER_ID_SIGNED`, which gates the notarise step). Mixed
signatures (e.g. a dev-team app with ad-hoc Sparkle, or vice versa) crash at launch with
"different Team IDs" — never ship a bundle whose nested binaries differ from the outer app.

### Swift 6 patterns (established during the migration — follow them)
- Pure data layers (Constants enums, JSON helpers, Color hex, the whole Bible import
  parse layer) are `nonisolated` — new pure helpers must be too, or @Model accessors
  (nonisolated under Swift 6) can't call them.
- MainActor classes that clean up isolated state on teardown use SE-0371
  `isolated deinit` (AudioPlayerManager, FilmPlayer, PresentationManager,
  PresentationCommandRouter).
- Bible importers are created FRESH per import (`makeBibleImporter`) — the XML parsers
  hold mutable state; never share importer instances.
- **Batch imports run on `BackgroundImportActor` (a PLAIN actor, a fresh `ModelContext` per import — never `@ModelActor`, see "Library work and the main thread")** with chunked per-book
  saves inside `autoreleasepool`; `ImportService.importBible` is nonisolated(nonsending)
  — call it with a context that BELONGS to the calling isolation, never across.
- **Never pass a function as a value to a binding**: `Binding(get: …, set: choose)` passes
  the type check and crashes `swift-frontend` while it generates code (Swift 6.2.4). Write
  `set: { choose($0) }`.
- `performAndWait` takes a `@Sendable` block. Inside a context's own queue use
  `context.sync { … }` (end of `Core/Persistence/SwiftDataModelBridge.swift`).
- `JSONEncoder` without `.sortedKeys` writes the keys in another order from one run to
  the next. Never hash or compare stored JSON byte by byte: the digest of a Bible did,
  and importing the same file twice made a second module now and then
  (`BibleContentDigest.unordered`).

---

## Keyboard Shortcuts (do not change without updating `KeyboardShortcutsSheet.swift`)

| Shortcut | Action |
|----------|--------|
| `Space` `→` `Return` `Page Down` | Show the next slide |
| `←` `Page Up` | Back to the slide before |
| `B` `H` `F` | Black, hide the text, freeze |
| `Escape` | Hide the text; again: it is back. In a field, a sheet or another window it closes or empties that |
| `⌘Escape` | Take the output off the screen at once |
| `1`–`9` `C` `P` `G` | The next slide is that verse, the chorus, the pre-chorus, the bridge |
| `⌘→` | Skip to the next item of the service, or return to what follows |
| `↑` `↓` | The row above or below |
| `⌥←` `⌥→` / `⌥↑` `⌥↓` | Another chapter / another book |
| `⌘Click`, `⇧Click`, `⇧↑ ⇧↓` | Mark verses |
| `⌘K` | Search everything (`⏎` next, `⌘⏎` show now, `⌥⏎` add to the service, `⌘O` open) |
| `⌘L` | The filter field of the page; without one, the search over everything |
| `⌘B` `⌘F` | Black, freeze, also while a field is typed in |
| `⇧⌘P` | Put the output on the screen |
| `⌘1`–`⌘5`, `⌘Y`, `⌘,` | The pages, the history, the settings |
| `⌘+` `⌘-` `⌘0` | Larger or smaller slides on the page; the letters of the chapter in the Bible |
| `⌥⌘+` `⌥⌘-` `⌥⌘0` | Larger or smaller letters on the output |
| `⌘N` `⌘T` | New service, new tab |
| `⇧⌘O` | Open a file without importing it |
| `⌘I` `⇧⌘I` / `⌘E` `⇧⌘E` | Import a Bible, songs / export Bibles, all songs |
| `⇧⌘K` | The list of all of these |

Keys without ⌘ are read in `OutputKeys.swift`, and only while no field is typed in and no sheet or editor is in front. A popover that belongs to the output (the lines of the bar, its player) has `OutputKeys` of its own: once something in it was clicked, the keyboard is there.

---

## Localization

- All user-visible strings use `String(localized: "...", comment: "...")` — never raw string literals. This discipline IS followed: there are no raw `Text("literal")` calls with UI copy.
- Catalog: **`TopPresenter/Localizable.xcstrings`**, `sourceLanguage: en`, with `ro` and `es` registered in `knownRegions`. There is no `i18n/locales/` directory — earlier revisions of this document claimed one; it never existed.
- Alert strings in `AppNotices` must be localized

### English is the base language — this is not a preference

`CFBundleDevelopmentRegion = en` and the catalog's `sourceLanguage` is `en`. **Every other language falls back to English**, and English falls back to nothing: a key with no `en` entry resolves to the raw key TEXT.

That matters because roughly 44% of the ~1400 `String(localized:)` **keys are written in Romanian**. A key is not a source language — it is an identifier that happens to be spelled in Romanian. So an empty `en` slot does not show "the Romanian version", it shows an identifier, to a German user, an English user, everyone.

> An earlier revision of this file claimed *"a Romanian key needs no `ro` entry (it falls back to itself, correctly), so only English-authored keys need translating."* **That is wrong, and it cost 53 strings.** It reasons about `ro` and never asks what `en` does. A Romanian-spelled key with no `en` entry is exactly the failure above — the Media source picker shipped half in Romanian on an English Mac because of it.

**Every translatable key needs an `en` entry. No exceptions.** `scripts/i18n_coverage.py` exits 1 when one is missing, in both `--check` and rewrite mode, and names the offenders. New strings: fill `en`, `ro` and `es` when you add them.

**Fixing the mixed keys is additive, not a rewrite.** The literal stays the key; the catalog supplies every language including `en`. This is safe at every intermediate state, which a mass rename of 615 literals would not be.

**Adding translations:** the catalog is plain JSON and can be hand-edited (`{"KEY": {"comment": …, "localizations": {"ro": {"stringUnit": {"state": "translated", "value": …}}}}}`); Xcode's String Catalog editor reconciles it against the extracted `.stringsdata` on the next build.

**Write it back the way Xcode does, or the next build reformats the whole file** into a 20k-line diff. Xcode uses a space before the colon (`"key" : value`), 2-space indent, no trailing newline — reproduce it exactly with `json.dumps(d, ensure_ascii=False, indent=2, separators=(',', ' : '))`. Build once after hand-editing and re-check `git diff`: Xcode also MERGES the `comment` fields of a key used from more than one call site, and that edit is its to make, not yours to fight. Verify with `ls …/TopPresenter.app/Contents/Resources | grep lproj` and `plutil -p …/ro.lproj/Localizable.strings` — an empty catalog silently produces NO `.lproj` at all, so a green build proves nothing on its own.

Normalizing the Romanian keys to English is optional cleanup, worth doing module by module — never as one sweep.

### "theme.json is missing" — what it is NOT

A report that some `.tptheme` packages failed to import while others succeeded,
with diacritics as the apparent pattern. Investigated and **not reproduced**.
Eliminated, with evidence, so nobody spends the day again:

* **Diacritics are not the cause.** A theme, its package and its media file all
  named with `ă` — precomposed (NFC), decomposed (NFD) and with emoji — export
  and re-import intact. Pinned by `diacriticsInEveryNameRoundTrip`.
* **The published archives are correct.** All 21 packages in `themes-1` contain
  `theme.json` and `media/`, and both `unzip` and `ditto` extract them with the
  file in place.
* **The scanner does not walk into packages.** `ImportScanner` adds a `.tptheme`
  as a leaf (`ImportCatalog.directoryExtensions`), so its parts are never offered
  as loose files.

What was actually wrong was the **message**: `.invalidPackage` said only "it is
missing", which is the one thing every cause shares. A `.zip` renamed to
`.tptheme`, a folder the sandbox refuses, an empty or truncated download, and a
double-wrapped package all produced the same sentence.
`PresentationManager.diagnosePackage` now says which, and
`ThemePackageDiagnosisTests` pins each case. **The likeliest explanation is the
first one** — the release ships `.tptheme.zip`, and an unextracted or
flattened package is a file where a folder is expected.

One real wart found on the way, deliberately not fixed: the published theme zips
carry UTF-8 filename bytes **without the UTF-8 flag** (bit 11), because they were
made with Info-ZIP's `zip`, which does not set it. Both macOS extractors get the
names right anyway, and the app is macOS-only, so it costs nothing today — it
would only bite a tool that honours the flag, which nothing in this pipeline is.

### Re-reading the library per file is quadratic — it was in ALL FIVE importers

Every importer answered "is this already here?" by reading the library and
mapping it to identities. Done once that is nothing. Done once per FILE, inside a
loop over files, it is O(n²) — and the per-file cost only becomes visible at
scale, which is why none of it was noticed:

| importer | before | after | what it re-read per file |
|---|---|---|---|
| songs | 4m48s / 5 000 | **14.8s** | a `Songbook` fetch **per song** |
| slides | 50.3s / 400 decks | **1.05s** | every slide, re-digested |
| sessions | 44.5s / 400 files | **0.68s** | every session **and the whole media library** |
| themes | 14.1s / 200 files | **0.38s** | every theme's payload, digested — plus the gallery re-encoded to `UserDefaults` on every append |
| media | 6.9s / 2 000 | **4.7s** | a linear scan of everything imported so far |

`ImportRun` holds that work once per batch and is threaded through by
`ImportCoordinator`. Each importer takes `run: ImportRun? = nil` and behaves
exactly as before without one, so a single import is unchanged and the fast path
never becomes a second implementation of the rules.

**Two things it is easy to get wrong, both guarded by `BatchImportRunTests`:**

1. **A cache must be updated when the run inserts something.** Otherwise file two
   compares against a library that predates file one, and the duplicate check
   that exists to stop double-imports waves them through. Removing the
   maintenance turns three of those tests red — check that it still does before
   trusting a change here.
2. **`suspendThemePersistence()` must be paired with `defer { flushThemes() }`.**
   Suspended and never flushed means the gallery is in memory and gone on the
   next launch.

The `themes` `didSet` is worth calling out separately: it re-encodes **every**
theme's full payload to `UserDefaults` on any mutation, so it is O(n) per append
for anything that adds themes in bulk — not only import.

### Importing songs (2026-12)

`files → parsed on several cores → compared with the library → written`, in
batches of 400 (`SongImport`). A batch is one transaction and nothing of it is kept
afterwards, so neither memory nor the time per song grows with the import or with
the library.

- **`SongRecord`** is a parsed song as the rows it becomes. The ONLY place where a
  file's fields are mapped to the library's: batch import, the editor's revert and
  the tests go through it.
- **`SongMatch`** says whether a song is there already, by its WORDS, arrangement by
  arrangement: `new`, or `known` with the arrangements the library has not (`missing`) and
  those that bring chords for words that are there (`chords`). Title plus first line is not
  enough (in hymn books the title IS the first line), nor is a line of fewer than three different words
  ("Aleluia, aleluia", `Version.telling`), and one digest of the whole
  song is not either (a song that holds two arrangements equalled neither file, and
  each import of the same folder added them again).
- **Of several songs that match, the one the file is most alike** (`fit`) is taken, those of the target
  collection first. By the share of the shorter text, a short song that is all in it came before.
- **Two arrangements with the same words** (G and D, or from two sites) are told apart by `Version.kinship`: the
  web page both are from (`page(of:)`; under "Replace" it also comes before a closer text), then the chords,
  the key, the name.
- **"Replace" corrects, and takes nothing away.** An arrangement from another known web page is no place for a file
  (`isOfAnotherPage`), nor is then the next best (`KnownSong.places`): what is new in the file is added beside that one,
  its chords too, and the same words are skipped. Only for one song that somebody opened (`isChosen`: one file, of no
  folder) it is. Such files are written last, read a second time (`Later`), when the files of those pages have been.
  The song of the file's page is looked for by that page too (`lookalikes(byPage:)`, a table read once per run) and
  comes before one that has the corrected words already.
- What a file does not say stays (`SongKeeping.swift`: author, notes, themes beside the folder's name, and the chords
  with their key and capo when it has none; `SongLineEditing.moving` where words were corrected). The facts of the
  original go to the song and not to the arrangement: there they hid what the file corrects. A name is written only when
  the file gives one (`SongVersion.isGiven`). Whoever adds a field to a song adds it there.
- **Under Replace, a file that is only like a song here waits** until all others are written
  (`SongImport.run`, `later`), and the most alike go first. In turn, or batch by batch, a short
  arrangement took the place of the long one whose own file was further on.
- **A `.tpsong` states its collection in the head** (`"collection"`, empty for none), and the import can
  put the song back there (`keepsCollections`). Only a file that does not state it gets its folder as
  theme and tag. `overridesMetadata` is written either way; it is guessed only where a file has no such key.
- **`KnownSong.places(of:written:)`** says which arrangement each one of a file is: the one it is
  most alike, or none; of two with the same lines the one with its parts in the same order. The next best is another text: a second copy of a short arrangement took the
  place of the long one, which has all of its lines. Replace writes over the ones it finds, adds the
  others and leaves the rest: a translation that had been merged in went with every corrected file.
  `written` are the arrangements earlier files of the same run were written over, with the words they
  had: the policy is about what was in the library, arrangement by arrangement.
- **Chords for words that are there** (`SongChange.setChords`) bring nothing else but their key,
  capo, tempo and time signature. Spelling, line breaks and translations stay those of the library.
- **`SongPlace`** is the book and number a file gives for words that are there already. The first
  book becomes the song's; another one is kept as a theme, "Imnuri Crestine 682", and is searched
  (`Song.makeSearchText`). 1 990 of 7 655 texts in a sample stand in more than one book. It is kept
  whatever else is taken from the file (words, chords, an arrangement, nothing), and
  `SongPlace.keep` carries over what the song has when a file is written over it.
- **Writing over a song** goes by `places`, never by number: the ids of the song and of its
  arrangements stay with their words, for sessions name both. `isSong`: the file's facts go with it,
  when its first arrangement is the one the library calls the original or the file covers them all.
- **The flattened copy and the search text** of a stored song are made from its rows (`flatten`), as
  `Song.rebuildFlattenedCache` makes them. An added arrangement, number or theme only appends.
- **`SongLibrary`** writes. On disk through Core Data over the same file
  (`StoredSongLibrary`), in memory through the `ModelContext` (`ModelSongLibrary`).
  Candidates come from `SongCatalog.lookalikes`.
- **`.replace` keeps the song's id**, and with it its place in sessions and history.
- **Before a batch deletes rows it says so** (`.songsWillBeReplaced`, with the ids, then `.songsWereReplaced`): `LibraryManager.songsWillBeReplaced` lets go of the song, and `songsWereReplaced` takes the same arrangement and slide again. A deleted row that a view still reads ends the app.
- **The extension of a file is `ImportCatalog.fileExtension(of:)`.** `pathExtension` of „12.Aleluia” is "Aleluia", and OpenSong files have none.
- `SongImportReport` has one entry per file: its songs, why it failed, or that it was
  not reached (Stop, a full disk). Files not reached stay pending in the sheet.

**Never fetch inside a loop that is also inserting.** A fetch must merge the
context's pending inserts before it can answer, so it slows down with every row the
loop has added. This was 4m48s for 5 000 songs, invisible at test scale.

### Romanian letters (2026-12)

ș and ț are written with a comma. Older files have ş and ţ, with a cedilla, or ã, ǎ, º and þ from a wrong
code page. `RomanianLetters(language:sample:)` is the one place with the rules:

- ş, ţ and s or t with a combining mark are changed in every language but the Turkic ones (`isLeft`).
- ã, ǎ, þ, º and ª only in Romanian text, and not when the sample has "ão" or "õ": many Portuguese songs are
  marked "ro".
- One letter for one letter, so the places of chords and the runs of a verse stay as they are.

It is called where a song or a Bible becomes a record (`SongRecord.init`, `BibleImport.importBible`), when the
editor saves, and by `LetterCorrection` for a library that is there already (`LibraryTaskRunner.correctLetters`).
The same run repairs the songs earlier versions read from PowerPoint: lines run together, the text of a
template (`TemplateText`), all stanzas in one part (`StanzaSplit`, only for numbers without a gap).
That one finds its rows with GLOB in SQL, joins a songbook that exists under both spellings, and sets a changed
Bible's `importDate`, which is what its verse index goes by. `scrapers/lib/text.mjs` (`romanian`, `letters`)
has the same rules, and a few more for what only pages hold (ṭ and ṣ, words a page lost letters of). Change both.

### Lines that are not sung (2027-01)

Files have them among the words, and they were projected: in the library of 54,047 songs, 8,500 of 78,500
arrangements. `SongRecord.Version.takeOutWhatIsNotSung(title:isDeck:)` is the one way in, and it goes through
these readers in this order:

- **`PartNames.ofDeck`** (only `isDeck`, songs that an earlier version read from PowerPoint): the number of the
  stanza, of the hymn and "R" from the corners of a slide, its title on every slide, two lines left in a
  template. `SlideDeckSong` leaves them out by itself today. Bare numbers in other files stay: people count.
  Slides in front that carry the number of the hymn before go too, when that number does not come back.
- **`WebCode`**: what a web page left. Known tags and signs ("<br />", "&#259;") leave the words, other "<…>" stays;
  "G]<div class="chord">D" in the name of a chord is two chords, and `joined` gives a chord that was cut in two
  ("As", with "us4" behind the last word) its other half back; where the letters there may be words, they stay: what
  stands behind a space or begins the line ("Amin"), and "Isus". A line break inside a line comes from a page that
  was read to its end into one stanza: what is behind it goes where the stanza has a program in it, or where all of
  it stands in the song (in a song with a program: whatever it is) and it holds the whole of another part. A part of
  one line proves that only with another directly behind it: a stanza may end with the words of a short chorus. It runs before the other readers and once more after them: a tag round the name of a part is what tells
  `PartNames` that it is one. The fields go through `name(_:)` (everything up to the last `">` is the end of a
  link, and "Theme(s):", "Tempo:", "Key:" at the end the name of the next field) and `words(_:)`, in `SongRecord.init` and in `LetterCorrection.correct(song:)`. What only the stored lines
  show (`marksInJSON`) is looked for there, since `plainText` has no chords.
- **`ChordSheet.head`**: a first part that is the title and who wrote it. A line in capitals, or "By Your side",
  is sung.
- **`SheetLetters`**: what one letter says in Romanian sheets. "[C4]", "[T]" are names; under "[S]" stands a text
  from the Bible, which becomes a part of kind `other`. "I:" is about the song, until the words begin. "O: 1 R 2 R"
  is the play order: it is used when every step finds its part and every part is sung, and goes to the notes
  otherwise. "B:" is the bridge, and "C:" the coda, or the chorus where the song has no other.
- **`ChordSheet`**: chords go over the line under them, those between bars or after "Intro" stay as a line
  without words, "Capo" and "Key" go to their fields, credits to the copyright, other remarks to the notes.
  A line that is unsure (one letter, a small minor, "A e") is a chord only in a song that has a sure one.
  "Amin" is Amen. Solfège needs two lines of it. Chords that a part ends with go over the first line of the
  next one, when that has none and has chords further down: a blank line had cut them apart. Fingerings, tabs
  and "Original +2" are remarks. "Key: F (Capo 1)" is how it sounds and not what is played: the capo is taken and
  the key goes to the notes. A line with an address, a site, "youtube" or "tabbed by" is never sung, wherever it stands, and a
  line above an address that ends in ":" goes with it. A song that
  is tablature and nothing else stays as it is. A key or a capo that the song has already stays, and the line that says
  another goes to the notes.
- **A part that is only "|2x|"**: the one sung before it once more. As the part of a chorus it is the chorus.
- **`PartNames.read`**: "Refren:" or "[Chorus]" begins a part, and where the words of that part are there
  already, it asks for them again. One letter is a name as "R" and "V2", and "B:", "C:", "S2:" through
  `SheetLetters.named`, which leaves them alone where "S:", "F:" or "A." stand too: there they say who sings, or
  count.
  - A stanza that no blank line kept apart from the chorus before it is cut off (`endChorus`): where the chorus
    comes again after that and is shorter (not a "Half-Chorus", nor one that breaks off with "…"; the longest copy
    that is in it whole decides, or else one whose last lines are nearly the same, `goOn`), before words that a
    stanza has, before "2." after the first stanza, at a drawn rule, or as its chords tell (`stanzaInside`). Written out again it is sung again; where the order repeats the same part it is not.
    "2.", "2:" and "2 Text" count in a chorus or a bridge also in a song that names no part among its words
    (`mayHoldStanza`), and there a copy cuts only where it is in the longer one whole, where no other copy goes on
    as that one does, and where what follows is no line of the chorus. The number has to follow the last one written
    in the stanza before (`Before`, kept by the key of the chorus: it ends at the same line each time it is sung),
    no later stanza may have it, and without a sign ("2 Pești") the stanza before has to have its own written so too.
    Where that stanza holds "1" and "2", and the chorus goes on with "3", `apart` makes each a part, and likewise where
    the number of the next stanza is the only one inside a stanza (`holdsNext`).
  - The same request twice is meant twice, and "|2x|" counts against the repeats that the part has itself.
  - "Repeat Chorus", "REPITEN CORO 2" (`isAgain`) is always a request and keeps its number, which is the one in
    the file: `counted` finds the new one. A request for a verse that was not sung yet asks for nothing.
  - Half, alt, down, post and the like (`isVariant`) are parts of their own, and "Chorus" alone is not them.
  - The same words in another key are another part (`isMoved`): their chords are nowhere else. Other small
    differences in the chords are not one.
  - Names of what is played ("Giro", "Turnaround") are taken out, and their chords stay as they are sung.
  - The chorus that the order has after a verse is left out only where that verse ended in the same chorus. After
    "Half-Chorus" or other words it is sung.
- **`SongRepeats`** (last, `countRepeats`): how often something is sung. Marks around all of a part are its
  `repeatCount`, which the setting for repeats shows; around some lines they stay, written one way: "/: … :/ x3".
  "(: … :)", "x2/ … /x2" and "( … ) x3" are such marks too, where both halves are there. The rules are those of `repeats` in `scrapers/lib/song-text.mjs` (change both), and also: a line that says "x2" is
  written with marks; "(Coro) x2", a part of marks only, bars, chords and lines with a translation stay. What opens
  in one part and closes in a later one stays in both, so the parts are read together (`read([[SongLine]], counts:)`),
  here, in `ofDeck` and in `StanzaSplit`. Where a mark stood before a number or a name, all readers go over the song
  once more. What nobody can know stays as it is written, and is no count: ":/" that nothing opens, "/: … /: … :/",
  and "x3" in the last line of a part whose count is 2 already. Whoever divides by the count of a part (`again`,
  `repeatMarked`) asks `SongRepeats` for it, as its marks are still in its words then.
  A rule is a regular expression and slow: `Signs` and `Oddities` ask the bytes of a line first whether there is
  anything for it. A library has 41,000 lines that are written right already.
- **`takeNumbersOff`**: "1." before the first words of a stanza or a chorus (`stanza` has the spellings: "1:",
  "1}", "1 Text", "1Text", "1 /:", "1|", and "1A.", "1B." for halves). Earlier versions read them from PowerPoint, and
  today's `SlideDeckSong` leaves them out by itself: there each one with a sign goes, in any line. In other files
  two parts have to count on, or the number has to be the stanza's own place; one without a sign may be sung ("12
  Ucenici"), so the number before or after it has to be there, and without a sign too. A part with more than one number is a psalm with its
  verses, "1 R 2 R C" an order, and "1 Ioan 4" a place in the Bible.
- **Parts are taken out by their key**, and some files have two parts of one: the later ones get a key of their
  own first.
- **Taking a part out of the order** goes through `remove(_:)`: the chorus that stood after it goes with it
  where it would follow itself.

The signs of a name as `ChordSheet` keeps it ("Intro:", "x2") are symbols of chords: `ChordTransposer` leaves
them as they are, and `ChordLine.isPlayed` says that a line has nothing else to sing.

The original arrangement is read first. What it says is the song's (`Told`), and another arrangement with another
key, capo or copyright gets facts of its own, filled from the original as `SongFacts.setOwn` does.

Called in `SongRecord.init` (every import; set `sourceFile` before it, `isDeck` is told by it), in
`LetterCorrection` (Settings ▸ Files ▸ Correct), and on what the library has before a file is compared with it (`songs(_:)` and `.setChords` of both libraries), or the same file
would be a second song there. `maySayMore` is the quick look at each line that finds the songs for it, and
`PartNames.mayHoldStanza` the one at the choruses of an arrangement together: what the readers change, one of them
has to find. `asWritten` has the digests of the words before, by which the catalogue finds a
song that is stored with them. `LetterCorrection` tells of the songs it rewrites with `.songsWillBeReplaced` and
`.songsWereReplaced`, as an import does. Before changing a rule, run it over a whole library: read what is gone,
and run it over its own result, which has to stay as it is.

### Reading files (2026-12)

- **`SongOutline`** is the one place that reads a heading (`SongHeading`), names the
  sections and keeps the order they are sung in. Importers hand it blocks.
- **`BibleChapterBuilder`** puts every Bible together, whatever the format: a heading,
  a verse number, words, a note, more words. A verse's text IS its runs joined.
  `BibleXMLReader` is the common part of OSIS and Zefania: a stack that undoes at the
  end of an element what its start did. Do not add flags and counters per element.
- **A bridged verse ("3-5") is one row with `verseEnd`** in `_extensions`; read it
  through `VerseSpan`, and passages through `BiblePassage`.
- **PowerPoint**: `.ppt` is read by `CompoundFile` + `BinaryPowerPoint` and `.pptx` by
  the zip reader, both into a `Deck` (`BinaryDeck`, `OpenXMLDeck`): places, letters,
  colours, pictures, notes and clicks. There is ONE reader for each format, and three
  uses of what it reads: `DeckPainter` draws it, `DeckSlides` makes slides of the app
  of it, `SlideDeckSong` a song. Its rules are at the top of the file, with what they
  were written against. `DeckSlides` takes no text that lies behind an opaque shape:
  many decks have the old title of their template there.
- **`.json` is not a TopPresenter format**: the extensions are `.tpsong` and `.tpbible`.

### PowerPoint files (2026-12)

- **As it was made** (`DeckPainter`): Core Graphics and Core Text, nothing of another
  program. Not drawn, and said on the page: charts, films, sounds, drawings of Windows
  (EMF, WMF) made of lines, movement between slides. A slide's clicks are `DeckBuild`s,
  one step each. PowerPoint's own shapes are in `DeckOutlines` and `DeckShapes`.
- **A page of a file stands on black** (`SlideLook.background(behind:)`): the common
  background showed at the sides of a 4:3 slide. A background that the look has for media
  alone is drawn. Everything that draws a slide asks there, not `look.background`.
- **An `.emf` or `.wmf` that holds nothing but one bitmap** is a screenshot somebody
  pasted: `MetafilePicture` takes the bitmap out. As soon as another record draws, it
  gives nil, and the page says that a drawing is missing.
- **Pictures stay in the file until they are drawn** (`DeckBytes`), and what the file does
  to their colours (`DeckPicture.Change`: grey, two colours of the theme, one colour
  transparent, lighter) is done then. Theme backgrounds are often a grey picture that gets
  its colour this way.
- **Tables** take fills, borders and letters from `ppt/tableStyles.xml`, the more special
  region over the more general one. A row may say it has no height: it is as high as its
  text.
- **What a file leaves out has the default of the FORMAT.** In `.ppt` the defaults in the
  document's drawing group are for NEW shapes; a shape without a fill is white, without
  a line black and 0.75 pt. A colour with 0x10 in its last byte is made from another
  colour of the same shape.
- **Tints and shades of a theme are mixed as light is** (`DeckColor.mixedAsLight`), and by
  the numbers only between `gamma` and `invGamma`. No number of a colour change is taken
  over without its limits: `limited`.
- **An angle in a shape of the file is one of the box, stretched**: 45 degrees is not where
  a circle has it (`seen` in `DeckShapes`). Stars and polygons are stretched until they
  touch their box. What a shape draws without filling it (`DeckOutlines.Drawing.lines`),
  and its lighter and darker sides (`tones`), are apart from its outline.
- **Ids of shapes are read with `id(_:)`**, not `number(_:)`: they go up to four billion.
- **In a `.ppt` a paragraph sign at the very end stands before one more paragraph**, an
  empty one. It moves what is in the middle or at the bottom of its box.
- **WordArt stretches the ink of its letters to the box**, not their line height.
- **Lines that fitted in PowerPoint may be up to 1.024 of the box here** (`slack`):
  letters are measured a little differently, and one word on a line of its own changes
  a whole slide.
- **Signs of Wingdings, Webdings and Symbol** keep their font (`DeckSigns`): a run is cut
  where one stands. `DeckRun.text` is for drawing, `DeckRun.words` for everything that is
  read, searched, sung or edited.
- **Never ask Core Text for a line of no characters**: `CTTypesetterCreateLine` with a
  length of 0 sets ALL the rest of the text. An empty line is an empty `CTLine`.
- **As slides of the app** (`DeckSlides`, `SlideDecks`): one row of `PresentationSlide`
  for each, with `deckID`, `deckName` and `deckSource` (the digest of the file). Its look
  is `designData`, a `LayoutProfile` that goes over the one of the presenter while
  `wearsDesign` is on. A box has one style; what needs more (turned letters, WordArt,
  drawings) is painted into the background, and all clicks are shown at once.
- **Pictures of slides** are files in `SlideMedia`, a folder for each presentation, named
  after what is in them. Only plain names are read from a file, never a path. Nothing
  deletes them while the app runs: a slide may still be on a screen, hidden, in the steps
  back of the look editor or open from a file. Whatever takes a picture off a slide calls
  `SlideMedia.lookLater(at:)`, and `SlideDecks.removeUnusedMedia` goes through those
  folders at the next start.
- **A new version of a presentation** keeps the ids of the slides that are in both
  (`SlideDecks.kept`): by id, by title and words, by title, and only then by number.
  Services and the screen name a slide by its id, and a `.tpslides` file carries it.

### Scrapers (`scrapers/`)

`node scrapers/scrape.mjs <site>` and `<site>.user.js` are the same code: `lib/` has
no dependencies and nothing from Node, `sites/` has one reader per website, and
`build-userscripts.mjs` puts them together (`--check` compares; run it after every
change, `scrapers/test/userscripts.test.mjs` compares too).

- A reader says so when a page is not in the shape it knows. It does not save half
  of a song, or markup as words: an earlier one stored 436 bars as lyrics.
- `_completeness.json` says what the site has, what was read and what was not.
- `song-text.mjs` and `SongOutline.swift` follow the same rules for headings and
  orders. Change both. The websites need more of them (drawn headings, reversed
  marks, credits among the words); those are only in `song-text.mjs`.
- A song that is no longer listed is named (`notListed`), never deleted.
- melodia.ro and worshiptogether.com turn programs away. Their userscripts save the
  song a person has open (`userscript/visits*.mjs`): they open no page, send no request, and save only what was
  read twice alike. A page that shows less than 60 % of the lines in the file does not replace it. The command
  stops at the site's refusal. Do not work around it.
- `--cache <folder>` keeps the pages as they came, and `--offline` makes the files again from them. After a
  change to a reader run it that way; a run over all of resursecrestine.ro is some 32 000 requests.
- The folders are those of the library that exists: `folder` and `within` of a site. A song is known by the id in
  its `_extensions`, never by its name.
- `tidy.mjs <folder>` takes files of an earlier version through today's reading without the site: songs that are
  no longer listed, and the two sites above. They keep their exporter version, so a page still replaces them.
- ebiblia.ro: words of the original that have none in the translation are in `_extensions.untranslated`, and the
  signs an edition puts beside words are left out.
- How to run them is in `scrapers/README.md`.
- Tests use invented texts only. Lyrics belong to somebody.

### Bibles are imported through Core Data, not SwiftData

Measured, not assumed. `ManagedObjectModelBridgeTests` and `BibleBulkWriterTests`
pin all of it.

A SwiftData store **is** a Core Data store, and Core Data is the faster way to
write into it. Measured on a real 22 MB Bible (EDC100, 66 books, 31 102 verses),
start to finish including parsing the JSON:

| path | into an empty store | into the real 500 MB library |
|---|---|---|
| SwiftData | 7.09s | 7.68s |
| Core Data (`BibleBulkWriter`) | **1.67s** | **2.47s** |

The second column is the one that matters — 820 733 verses already present, which
is what index maintenance and the uniqueness check actually cost. Seventy Bibles
go from roughly nine minutes to three.

Where the 1.67s goes: **0.47s** parsing the JSON, **0.18s** re-encoding rich data
(cross-references, on 20 774 of the verses), **1.19s** in the database. The write
still dominates; parsing does not.

**`SwiftDataModelBridge` derives the `NSManagedObjectModel` from SwiftData's own
`Schema`.** `Schema` is public and complete — entity names, stored properties,
value types, optionality, relationship destinations, cardinality, delete rules,
uniqueness constraints — and it is the same value the app hands `ModelContainer`.
Deriving from it rather than hand-writing an `.xcdatamodeld` is what stops the
two drifting: add a property to a `@Model` and the bridge picks it up.

Every stored property in this app's schema is a plain scalar (`String`, `Int`,
`Bool`, `Double`, `Date`, `UUID`, `Data` and their optionals) — rich values are
already encoded into `…JSON: String` columns and the SwiftUI types are
`@Transient`. The bridge maps that closed list and **throws** on anything else
rather than guessing.

Traps, all of which cost a day each:

* **Version hashes are compared across every entity, and they are strict.**
  Uniqueness constraints count: dropping them to speed up saves makes the store
  refuse the model outright (`NSCocoaErrorDomain 134100`). So does missing
  `@Attribute(.externalStorage)` — that one is invisible in the value type and is
  the only thing that separated `MediaItem` from the other 14 entities.
* **Persistent history tracking is mandatory.** SwiftData turns it on for every
  store it creates, and a second connection that opens without
  `NSPersistentHistoryTrackingKey` gets a **read-only** store:
  `NSCocoaErrorDomain 513 — "File is in Read Only mode due to Persistent History
  being detected"`. It is invisible on a store nothing has written yet, so it
  survives a spike and appears on the first real import.
* **A `@Query` hears of these writes only by the store's announcement**
  (`NSPersistentStoreRemoteChangeNotificationPostOptionKey` in the bridge): new
  and renamed rows were there about 20 ms after the write, without any SwiftData
  save (measured on macOS 15.8; `aPageOfSongsHearsOfAnImport`). Written here
  before: "`@Query` does not notice". Rows that a view holds are not read again.
* **A list is told only of what is done to the list.** `child.parent = x` and
  `context.delete(child)` change `parent.children`, and no view that reads it is
  drawn again (tried in a small program, macOS 15.8). Append to the list, and take
  out of the list before deleting: `ServiceSchedule.add` and `.remove`,
  `SongVersion.addSection`. What another context saves is not told either:
  `LibraryManager.songRevision` and `.bibleRevision` (raised when the open song or
  translation is another one than this window read), and `Cues.revision` (raised by
  each change of the library) for what comes next and the page of a service.
  What is drawn again for it (`.id(revision)`) is the text, never the column with
  its field or the scroll view: a field that is made again has lost the keyboard,
  and the next letter is a command for the output. `Cues.offer` stays outside of
  it, and a page that is told of a change offers with `Cues.offerAgain`: only while nothing is on screen, and only over
  what it offered itself.
* **A materialised object keeps its stale relationship.** `rollback()` does not
  clear it and neither does re-fetching on the same context — only a different
  `ModelContext` does. That is why the module row is written by the bulk writer
  too, so the importing context meets it for the first time afterwards.

**Why not `NSBatchInsertRequest`,** which is faster again (87 000 rows/s):
Core Data's batch operations **cannot write relationships**. Batch insert accepts
one in the dictionary, reports success, and writes a null foreign key — every
verse an orphan. Batch update refuses outright with
`NSInvalidArgumentException: Invalid relationship (… name chapter …) passed to
propertiesToUpdate`, which is an ObjC exception, so it **aborts the process** and
cannot be pinned by a test. Do not try. The silent one is pinned in
`batchInsertSilentlyDropsRelationships`.

Two things measured and rejected, so nobody re-measures them:

* **Sharing one `JSONEncoder`** instead of allocating per call: 0.159s → 0.150s
  over 20 774 payloads. Not worth a shared-mutable-state problem.
* **Caching the coordinator** between imports: opening one costs **1.7 ms**, which
  is 0.12s across the whole library, against a stale-cache risk on every store
  that gets deleted and recreated.

One that worked: attaching a chapter's verses as **one `NSSet`** rather than
setting `verse.chapter` thirty times took a real Bible from 1.31s to 1.19s, all
of it out of the save — Core Data maintains the inverse incrementally and
re-dirties the chapter on every single link.

The whole Bible is **one transaction**. That is not only faster than chunked
saves — every save past CoreData's prune threshold drags a TRUNCATE checkpoint
and its EXCLUSIVE lock behind it — it is what makes the fallback safe: if
anything throws, nothing was committed.

**The SwiftData path is still there and still correct.** Every reason the fast
path might not work — an in-memory store (every test), a schema the bridge cannot
map, a model the store rejects — throws, and `ImportService` imports the old way.
`ImportService.usesBulkBibleWriter` switches it off outright. A decline is
recorded in `BibleBulkWriter.lastDeclineReason`, because an import that is seven
times slower for an invisible reason is exactly what goes unnoticed for a year.

Two tests are load-bearing and must not be weakened:
`theDerivedModelIsTheOneTheStoreWasCreatedWith` fails the moment the bridge stops
reproducing an entity — usually a new property type or `@Attribute` option — and
`bothWritePathsProduceTheSameBible` imports the same file down both paths and
compares the result whole, so a field the writer forgets is a red test rather
than data quietly lost.

### Library work and the main thread (2026-11)

The operator's report: with ~40 000 songs and all 70 Bibles imported, saving,
editing, searching, importing and exporting all lagged, and switching between
Bibles and Songs lagged more each time until the app crashed. What was found,
and the rules that came out of it:

**`@ModelActor` runs on the MAIN thread on this OS — do not use it for heavy
work.** Measured 2026-11-27 (macOS 15.6, standalone SwiftData program): a
`@ModelActor` doing 1.5 s of work let the main actor tick ONCE, whether the
actor was created on the main actor or inside `Task.detached`. A plain `actor`
or a `Task.detached` that opens `ModelContext(container)` on its own executor
runs on the cooperative pool and the main actor keeps ticking. The song index
build (8 s at 40 000 songs), the song import, the bulk deletes and the batch
Bible export were all `@ModelActor` work — all of it on the main thread.
`SearchIndexBuilder`, `BackgroundImportActor` and `LibraryMaintenanceActor` are
plain actors now; each job makes its own context (`makeContext()`), never stored —
a long-lived context keeps every object it ever fetched. Each has
`executesOnMainThread()`, pinned false by `LibraryActorThreadTests`.
`MainActor.assumeIsolated` inside such an actor only held because it was on the
main thread; hop with `Task { @MainActor in … }` instead.

**`fetchIdentifiers` with a `sortBy` throws** (`sortingPendingChangesWithIdentifiers`) unless the
descriptor has `includePendingChanges = false`, also in a context with nothing pending (macOS 15.8.2,
standalone program). The export of song folders wrote nothing because of it.

**`delete(model:)` is refused for songs that are in a songbook** (`NSBatchDeleteRequest`, "mandatory
OTO nullify inverse on Song/songbook"), and for a collection that cascades to them. Songs go through
`StoredSongLibrary.delete(songsOf:in:next:)`, 400 to a context, and only then their collection and the
songbooks, which are empty by then, with `delete(model:)`. Bibles have no such relationship.

**`.task` and `.onAppear` do not run on a view with nothing in it**, a `Group` or `@ViewBuilder` whose
branch is empty included. What the task fetches is what the view would show, so it stays empty for
good: put a `ZStack` around it (`MediaBoxContent`, `BackgroundMediaView`).

**Other SwiftData facts measured the same day (do not re-derive):** a background
context's re-fetch returns fresh values; the MAIN context does not see another
context's save on objects it already holds until it re-fetches them; two
contexts saving the same object resolve last-writer-wins, no throw; editing a
row a batch delete removed does not throw either.

**The search index is ONE serialized loop, published atomically.**
`SearchIndex.scheduleRebuild` records into `PendingIndexChanges` (which can only
widen: "everything" stays everything) and debounces; ONE `loopTask` drains it.
Two `rebuildNow` runs used to overlap, so an older full payload could be
published over a newer incremental one. The song side — entries, tokens, the
five orderings, languages, collection counts — is a `SongIndexState` value
built off-main and assigned at once in `publish`. It used to be
published in pieces with an `await` in between, and a render in that window
indexed the new, shorter `songs` with the old orderings: an out-of-range crash
after a delete (`SearchIndexPublishTests`). Orderings are built off-main
(`SongOrdering.allOrders`, one key per core) and kept incrementally (binary
insertion with an index tie-break, so they equal a stable full sort —
`SongIndexStateTests`); they were a 600 000-comparison sort on the main actor
after every edit. **`songsGeneration` counts the songs only** —
one shared counter made every Bible switch throw away the song ranks and
re-sweep 40 000 songs. Key song-sized caches on `songsGeneration`.

**The Songs list sweep runs off-main** (`SongSweep.run` on a value snapshot,
cancelled through `SweepCancellation`, 120 ms debounce while typing). Collection
counts come from `SearchIndex.collectionCounts` — `collection.songs` in a view
faults every song of the collection.

**Verse index:** one detached walk at a time (`verseWork`, cancelled explicitly —
cancelling the awaiting task never reached a detached walk, so fast switching
stacked 31 000-verse walks); a finished walk is saved even if the operator moved
on; the disk cache carries a `stamp` (`BibleModule.importDate`) and merges stamp
a new `importDate`, so a merged module is re-indexed; `revalidateVerseCaches()`
runs on every Bible change. **Never count or walk a whole module on the main
context** — relationship arrays on objects the UI holds (`@Query` keeps every
module) pin what they load for the session (the export sheet counted every verse
of every module while drawing).

**Song editor:** it has a context of its own (see „Song editor” below); „Gata” reports a failed
save instead of closing. "The original" is `song.activeVersion` (honours
`originalVersionID`) everywhere — never `sortedVersions.first`.
`Song.rebuildFlattenedCache(in:)` is the ONE flatten (the original's sections →
`verses`; every version's lyrics → `searchText`). Section add/duplicate/delete/
reorder go through `SongArrangementEditing` — an arranged version plays its
arrangement, not its sections. `SongSlideCache` keys on a content hash, not
`modifiedDate`.

**Song import:** see "Importing songs" below. `DuplicatePolicy.batchDefault(for:)`
is the ONE default — the picker and the coordinator used to disagree — and `.ask`
is not offered for songs or Bibles (no dialog exists in a batch).

**Bible import:** `.replace` writes the new edition FIRST and deletes the old one
after. The new one then takes over the old one's `id`: schedule items and the live
passage find a Bible by it. `.bibleWillBeReplaced` is posted while both exist, so a
window can move its selection. `.keepBoth` gives the copy a fresh `contentID`; a
name-only (`.probable`) match is imported beside, never replaced or merged into.
Whether two Bibles are the same is told by `BibleContentDigest`, from every word:
counts and three sampled verses called a corrected edition "already here".

**`StoreRecovery`** retries once after 0.5 s before touching sidecars, and moves
them BACK before quarantining so the quarantined store keeps its WAL. A folder
that was made after the store was last opened by a build that leaves a mark is the
work of an older build, which told nobody: the app says so at the next start.

**`#Index` reaches new stores only.** SwiftData does not count it as a change of the
schema, and a store from before it was declared never gets one (tried in a small
program). `HistoryStore.addIndex(to:)` makes it, by the name SwiftData gives it, and
`SlideDecks.addIndexes(to:)` those of the slides. The name of one over two columns has both
(`…OnBinarydeckIDorder`): read it out of a new store with `.schema`.

**Sessions** store `songID`; resolvers use id / indexed predicates — the page of a service
resolves every row it draws, and title keys used to fetch all songs.

**Verse index from COLUMNS:** `SearchIndexBuilder.buildVersesFromColumns`
reads books, chapters and verses as dictionary rows over the Core Data bridge
(like the song index); the relationship walk remains for in-memory stores.
Measured 2026-11-29 on a 74 484-song, 129-module store: the walk took 7.4–8.9 s
per 31 000-verse module on first open. An incremental song edit reuses every
unchanged rank (`SearchIndex.ranks(for:…)`) — recomputing all of them was 1.06 s
of that edit at 74 000 songs. The in-memory verse LRU holds 5 modules (a
dropped one costs 1.4–2 s of plist decode to come back).

**Real-library harness:** `RealLibraryScaleTests.swift` adds a Bible scale-up
and `RealLibraryLagTests` (index build with a main-actor tick count, one edit,
the list sweep, Bible switching with RSS). The sandboxed test host only reads
inside `~/Library/Containers/com.robyrew.TopPresenter/Data`, so the store and
corpus go there (APFS clones: `cp -c`). Pass `-parallel-testing-enabled NO`
(parallel clones ran each scale-up twice, into one store), build the store in
one run and measure in a second.

### Songs as slides

- **`SongSlideCache.slides(for:version:)` is the only list of slides**: the pages, `Cues`, ⌘K, services and the output take it from there. The settings they are cut and labelled by, and the language of the names of the books, are read through `TextSettings.defaults`: whoever does that while a view is drawn is told when one changes. A new setting of that kind goes into `TextSettings.keys`.
- **A part with nothing to show is no slide** (`SlidePart.shown`): a heading without words, and an intro of chords alone unless the chord box is on (`SlideLook.showsChords`). It stays in the editor and in exports.
- **A slide is found again with `[SongSlide].place(of:)`** after an edit or another cut: by its `SlidePlace`, the key of its part, the key of the part sung before it, how many times each of the two was sung before (a chorus comes back) and the lines before it. Number, label and words each led to another verse: they change with an edit, or are there twice. After an import the keys are the file's, so whoever keeps a slide calls `place.forgetPart()` on `.songsWereReplaced`, and it is found by its words, a chorus by the words sung after it. When its part was deleted, it is what is sung now after the part before it. Whoever makes a `SongSlide` or a song's `SlideValues` gives it its place. The settings the slides are cut by go to the output at once (`LiveSongSplit`): with 2 lines on it and 4 to a slide from then on, → went to the fifth.

### Handing the live output over (2026-12)

Rules that came out of the second audit; each one replaced a way the projector showed the wrong thing.

- **A panel follows live only for ITS content.** Bible panel: `bibleLiveAnchor != nil`. Songs panel: `pm.liveSongID == song.id` (and version). Custom Slides panel: `pm.liveCustomSlideID` is one of its slides. `liveContent.isLive` alone is never the test.
- **The anchor names its module by id** (`BibleLiveAnchor.moduleID`, `BibleNavigator.module(id:)`); the abbreviation is the fallback for anchors without one. It also carries `block` (verses per step), kept apart from the range so a short last block does not shrink later steps. Backward steps clamp to the chapter's first verse before crossing.
- **Transpose and capo are per song** (`chordSetting(for: songKey)`), not one slot.
- **Letters on a slide come from `SlideFont`**, for drawing (`style.font(at:)`, `Font.onSlide(_:scale:weight:)`) and for measuring (`style.nsFont(at:)`): never `.system(size: x * scale)` or `NSFont(name:size:)`. Apple's typefaces change their width with the size, so a font has the size it is drawn in and the size it is cut for (`cut`: what is set for 1080 points). A named font takes the face of its family for the weight, as SwiftUI does.
- **Auto-fit: the caller decides, the measurement matches the drawing.** `VerseFitter` knows no switch (callers pass through `style.autoFit`), and it takes `style.display(text)`, `weight`, `tracking` and `cut` (`style.fontSize`).
- **`chordsReplaceVerse`** also requires the chord box to exist and its display scope to match the slide.
- **⌘K verses belong to one module.** `SearchIndex.publishedVerseModuleID` lags `activeVerseModuleID` during a switch; `snapshot(verseModule:)` returns nothing for another module. Return searches synchronously when the results lag the query.

### Books, references and file formats (2026-12)

- **Identify a book by name**: `BibleBook.canonicalNumber` / `canonOrder` (switching translation, OT/NT/DC grouping, colours). The raw `bookNumber` is only the fallback. To find a book in another translation: `BibleModule.book(canon:number:)`.
- **Verses are `VerseNumbers`** (`Core/VerseNumbers.swift`), never a first and a last number: "16-18,20" keeps its gap in a reference, in ⌘K and its recents (`PaletteRecent.verses`) and in a session (`SessionItemPayload.verses`).
- **⌘K finds a passage in the library** (`BibleModule.passage(in:chapter:verses:)`), in the translation its window shows. The verse index only searches: it may still hold the translation before.
- **Books outside the 66** have one numbering, `DeuterocanonicalBooks` (67+, testament "DC"); `OSISCanon.number(of:)` and `canonTestament(forBookNumber:)` go with it. OSIS, USFM, Unbound and Zefania all use them; never number by file position.
- **Reference parser**: candidates are filtered by `hasChapter` BEFORE any shortest-name tie-break; an exact curated abbreviation beats a name prefix; digit-led keys compare without spaces (`compact`); `normalize` turns I/II/III and first/second/third into digits. One-chapter books accept „Iuda 3".
- **OSIS**: milestone verses and chapters (sID/eID) are supported; a book ends only at the end of its `type="book"` div or at the next book.
- **USFM**: notes are stripped whole before any marker stripping; `\v` may start mid-line; unknown markers inside a verse keep their text; front/back matter codes are skipped.
- **Text song files** decode through `TextFileDecoding.decode` (BOMs, UTF-16, CP1250 before Latin-1) and split with `TextFileDecoding.lines` (CRLF-safe).
- **Sessions**: `SessionService.isMissing` / the song match are memoised per row until `.libraryDidChange`; there is no whole-library scan. A Bible item stores `moduleID` and falls back to its saved text when the passage cannot be resolved. `importSession(policy:)` returns an outcome; an edited session with the same id is a different content, not a duplicate.
- **Song editor**: `SongEditSession` edits in a `ModelContext` of its own. Nothing reaches the library before „Gata”; leaving is letting go of the session. It used the app's main context with `rollback()`: that puts back the song's values but not the words, sections and arrangements an object holds, and after a stored arrangement was removed it is a fatal error in SwiftData. Done stores the whole song, so nobody else may write to it meanwhile: ask `SongEditing.refusesChange(of:)` / `refusesDeletion(of:)` first. After Done the main context reads the song again (`currentSong`), and every window follows `postSongChange`.

### Sheets, jobs and the editor (2026-12-04)

- **`onKeyWindowNotification` does not deliver under a sheet** unless the caller passes `underSheet: true`. A menu command reaching the main window while the song editor or the import sheet was up switched module underneath it (tearing the editor down and undoing its edits) or rebuilt the sheet empty. A popover of the window still counts as the window.
- **The edited profile is resynced only when focus MOVES between main windows** (`MainControlView.lastProfileWindow`) and when the Theme Editor closes. Regaining key after an alert or a file panel leaves it alone.
- **One library job at a time, and it says so.** `LibraryTaskRunner` answers a job asked for while another runs with `AppNotices.shared.busy()`, and says what a finished job did through `AppNotices` (done goes by itself, a failure stays until it is closed). `startImport` returns the run's serial, or nil when it did not start; the import sheet adopts only the summary with its own serial. Never add a start method that returns silently while busy.
- **The app does not quit in the middle of an export, nor of a job of the library.** Every job of `LibraryTaskRunner` begins with its `begin(…)` and ends with `end()`, which hold the quit; one that can be stopped asks first (`mayQuit`). That is the last question on quitting: its answer stops the job at once, so nothing after it may keep the app open. A job looks at `isCancelled` before each file it reads, not once per group: quitting waits for it. What a job has to tell others about its rows is told with each batch, not at its end. Work that writes a file the user asked for goes through `RunningExports`; `applicationShouldTerminate` answers `.terminateLater` until it is done (`RunningExports.finished()`), after the platforms of a stream were told that it is over (three seconds at most) and the recording is closed (`StreamStudio.close()`).
- **Duplicate choices are read for every kind**: `importTheme(policy:)` (outcome in `lastThemeImportOutcome`), `importDeck(keepDuplicates:)`, `importSession(policy:)`. `.ask` is offered for no kind: nothing asks.
- **Lyric edits go through `SongLineEditing.merging`**, so a section's lines keep their translations (and their chords while inline chords are hidden). Never rebuild `section.lines` from bare text.
- **Settings that exist are read**: `startupSection` in `AppState.init`, `confirmBeforeDelete` in `DestructiveConfirmation` (also the Account toggle). A control nothing reads is removed, not kept.
- **A Bible file's language**: `BibleLanguageDetection.normalize` folds declared codes into the app's own; an undeclared one is inferred from the book names (`BibleBookLocalization.language(ofBookNames:)`) before the duplicate check.

### Media, freeze, displays and progress (2026-12-04, pass 4)

- **`MediaPresenter.present` returns whether it presented.** A file that cannot be opened (moved, deleted, bookmark gone) returns false and the caller calls `MediaPresenter.reportUnavailable`. `MediaItemResolver` resolves a media row whose file cannot be opened to `.missing`, so a session shows it as missing before the service, not at the click.
- **Task progress is weighted**: `LibraryTaskProgress.startItem(_:weight:)` — a group of N files is one item of weight N, and starting an item closes the open one. Pass the group's file count; an unweighted group made the bar jump.
- **Media thumbnails are built off the main thread** by `MediaThumbnailFactory` (ImageIO downsample to 640 px, JPEG or PNG) through the item's bookmark, with one save after all land. Never decode a full image on main to make a thumbnail.
- **`DocumentPages` keeps the live document open** between page turns instead of reopening the file per page, for PDFs and for PowerPoint files. Its lock is held while a page is drawn: what only needs the number of pages, titles or notes asks `known(_:)`, which has a lock of its own
- **Chord rows are laid out by `ChordChartText.placedChords`**: a chord sits at its syllable or just after the previous chord, whichever is further right. `fitScale` measures the same placement.

### What the pre-release review changed (2026-12-05, pass 5)

A review of everything changed since `v1.0.1-beta.1` found that passes 2 to 4 had introduced regressions of their own. The rules that came out of it:

- **`TextFileDecoding.ansiEncoding(of:)` picks the code page from the bytes** (1250 Romanian, 1252 Western, 1251 Cyrillic). Never try one ANSI page for every non-UTF-8 file: 1250 accepts Spanish bytes and returns wrong letters.
- **A plain-text heading is a label word, an optional number and an optional repeat marker** („Refren x2", „Chorus (bis)"), nothing else on the line. A prefix test eats real first lines; the bare word leaves marked headings in the lyrics.
- **OpenSong lines are kept in file order** (`entries`); digit-led lines are numbered verses only when a section's numbers are 1…k, k ≥ 2. `lyric(_:chords:)` remaps chord columns through removed `_`, trimmed indentation and `|` breaks.
- **USFM: a marker that carries no verse text has to be listed as such.** Unknown markers keep their text in the open verse, which is what put `\qa` acrostic letters into Psalm 119. Unknown book codes are numbered 200, 201… across the whole import.
- **OSIS: a `<q eID>` ends the quote whose `sID` it names** with or without `who`.
- **The reference parser lets a one-chapter book answer „Name N" only when it is the best match among ALL books** („Ioan 22" is not 2 Ioan).
- **A Bible import can be stopped after the file is read, before anything is written** (`isCancelled` in `importBible`), and nowhere later: a `.replace` has deleted the old edition by then.
- **Files found by walking a folder are passed as `folderTagged`** so the batch import tags songs with the folder name as the direct folder import does.
- **`SessionRunner.isBetweenItems`**: after the live item is deleted the runner stands before the item that took its place; → shows that item from its first slide. A session's imported items take `order` = their position in the file.
- **Media rows are never remembered as missing** (`SessionService.isMissing`): the answer depends on a file, which no library change announces.
- **`pushSpotlight` cancels the push in flight only when it replaces both domains.** A partial push queues behind a full one.
- **`SongPriorityRules.ranksLike`** decides whether the rank table is rebuilt; a band's name is not part of it. Popularity counts are re-read on every index apply.
- **`OpenFileRouter` posts `.openFiles` only when a main window is key with no sheet over it**; otherwise the files wait for the next `didBecomeKey`. With another window of the app in front (song editor, Settings, the stream) it brings the main window forward, or nothing seemed to happen.
- **A window with a `dismissalConfirmationDialog` is not closed in the button that saves**: what it was told last is that there are changes, and `dismiss()` comes to nothing. Close it after `onChange`, a turn later (`SongEditor.isSaved`).
- **⌘L has one target per module**: `LibrarySearchField(answersFocusCommand:)` (false for the Schedule composer), nothing while ⌘K is open (`\.isQuickSearchOpen`). A field that takes it says so in the `SearchRequest` that comes with the command; untaken, ⌘K opens.
- **A setting that starts being read needs its old stored values dealt with.** `confirmBeforeDelete` was written and ignored through 1.0.1-beta.1; `DeleteConfirmationSetting.dropValuesFromBuildsThatIgnoredIt` removes those values once so an update does not silently turn delete confirmations off.
- **A `String(localized:)` key is one line with single spaces.** A multi-line literal keeps the indentation of its joined lines in the key, which then matches no catalog entry (the store-recovery alerts showed raw Romanian in every language).
- **The Keyboard Shortcuts sheet uses the menu item's own key** for every row that is also a menu item.
- **`UpdateController.install(versionString:channel:)`** allows the item's own channel for that one check and treats the running build's own item as an update (reinstall). Sparkle's installer refuses a LOWER build number after downloading it, so `VersionsView` opens the release page for older versions. Not tried against the live feed.
- **`DocumentPages`** keeps documents by path and modification date, and draws thumbnails on a document of their own.
- **`PresentationManager.holdScope(of:)`** opens a bookmark's security scope once per file.

### Opening a page, and pressing a key (2026-12-26)

Measured in the Release build with 53,715 songs and 70 Bibles, a page at a time.

- **A `@Query` is asked every time the view that holds it is made**, also when only `isEmpty` or a popover that is
  closed needs it. It belongs into the view that shows its rows, with a predicate for those rows. The page of the
  Bible read all 70 translations four times each time it was opened, and each has a foreword of several pages in its
  row. Where a name is enough, `propertiesToFetch`.
- **`Filling`** (`Views/Design/Stage.swift`) takes the place it is offered without asking what is in it. A stack asks
  every child for its least and its greatest size, and a lazy list makes rows to answer that. `Stage`, `ListColumn`
  and both sides of `ListAndStage` lie in one. `Stage` begins with the width the last one had (`StageWidth`): with a
  fixed first guess every page was laid out twice.
- **`CurrentRows` (`Core/Persistence/`) reads a song or a translation of a service once for each change of the
  library.** `SessionService.resolve` is asked by every row, slide, menu and fact of the page of a service, and read the
  whole song again each time: four fetches, 2.5 s at each opening of a service with 19 items. It forgets with
  `.libraryDidChange` (all songs, or those that are named), and remembers nothing from the notice that rows will go
  (`.libraryWillDelete`, `.songsWillBeReplaced`, `.bibleWillBeReplaced`) until the one that they are gone. Whoever writes
  behind the main context has to post those, or call `CurrentRows.startsWriting` where no rows can be named ("Correct").
  Importing into the library of an opened file is no change of the library (`isLibrary: false`): its notice ended that
  time for a deletion that was still at its work. `ModelContext.currentSong(_:)` still reads each time.
- **A list of the translations shows `BibleNavigator.translations(in:)`**: name, short name, language and date of each, read once
  for each change of the Bibles; it tells the views that show it. A job that adds several calls `forgetTranslations()` after each,
  since its notice comes when all are there. The rows themselves are fetched for the one that is chosen, exported or deleted. How much of the
  Bible one has is counted by the database (`BibleScope`), not read off its books.
- **A text field gives the keyboard back** (`Views/Design/Typing.swift`). macOS leaves it in the field that had it last, and
  buttons do not take it: Space then writes there instead of showing the next slide. In every window with `OutputKeys` a click
  elsewhere, Return and Escape end the typing; no field needs a `@FocusState` for that. What belongs to a field, so that a click
  on it does not end it, and what answers one of the two keys itself, gets `.typingArea(answers:)`: `FilterField`, the search,
  the writer of the chat (Return sends, and one message follows another), the words of a slide with the buttons that put
  something in. `.click` is for the search alone: the screens beside it are used while it is open, and it answers no key without
  the keyboard. A box that is drawn larger than its field gets the area around the box, and a tap that puts the cursor in. The
  area goes around the button that belongs to the field too ("Send"). A click that comes back from another program and
  presses nothing, or moves the window by its bar, ends nothing; from one window of the app to another it does. In a window without `OutputKeys` an area makes clicks elsewhere end the typing: do not put one into a
  component that forms use (`MultilineField`). A popover lets go of the keyboard before it closes; else the first field of the
  window behind has it. While a popover is open, the window behind says that the text in the popover is its first responder, and
  the keys come to that window: compare `text.window`. `visibleRect` can be larger than the view since macOS 14.
- **What a slide is called** is `SlideTemplate.name(title:content:)`: `slide.displayTitle` and `item.displayTitle` in lists,
  questions and file names, `cues.title(of:)` where the slide itself is seen (the same line, with the date read into it). `slide.title` is a template and may be empty.
- **`FilledSlides.words` answers at once, and may answer with words that are a minute old or not read yet.** Good for what is drawn
  again; whoever keeps a copy waits for `FilledSlides.reading(_:)` first, as `OutputScreens.show` does.
- **What is on its way to a screen (`OutputScreens.waiting`) belongs to the person who asked for it.** The screen's own timer
  (`isByItself`) neither replaces it nor takes off "Black" or "Hide text"; these two drop it. Every end of the wait starts the
  timer again (`turnLater`). The views treat a screen that waits as one on its own.
- **Tens of thousands of files are read with `concurrentMap`** (`Core/ConcurrentMap.swift`), on a task that can be cancelled. A
  file is told by its first 64 KB: read them once and hand them on (`head:`), and answer from the first sign before searching.
- **Return in a popover belongs to its field** (`.onSubmit`, `FilterField(submit:)`): a button with `.defaultAction` does not hear
  it there.
- **A `Layout` that is asked for its alignments places all that is in it** unless it answers `explicitAlignment` itself.
- **A view never waits for a file, and a key always gets the right answer.** `SessionRunner.contents(of:)` gives an
  unread document no pages and tells the view when it was read. What answers a key or a click asks inside
  `runner.answering { … }`, which reads it there and then: otherwise ← into a document nobody has read would show its
  first page and not its last. That goes for everything that decides by a number of pages: a step on a screen of its
  own (`OutputScreens.following`), ⌘→, and `choose`, which compares with what follows. Whether an item has anything to
  show is `hasSlides`, which counts nothing. A screen that turns by itself is no key: it reads first, off the main thread.
- **What comes next is read before Show** (`Cues.prepareNext`): the page of a document is drawn, a photo is read and
  unpacked (`Photos`, 6144 pixels at most: it can be zoomed). A new kind of slide with a file goes in there. It begins
  after 80 ms and is cancelled when something else is next: drawings wait for one lock, and Show waits behind them.
- **The date of a file is `URL.lastWritten`**, never `resourceValues`: read once away from the main thread, that stays in
  the URL (tried in a small program), and the library keeps one URL for each file. A photo exported again under its name
  was then taken for the old one.
- **Pictures**: on the output `Photos`, on cards `PagePictures.picture(ofFile:)` (240 MB in all, they stay after their
  page was closed; one that is still being made is never let go of: its card looks at it), in lists `MediaThumbnailer`. Backgrounds are opened five at a time (`BackgroundMedia.open`), seen or
  not: never unpack them there. No
  `NSImage(contentsOf:)` in a view or in the task of one: a wall of slides read the whole logo once for each card.
- **The first `AVAudioConverter` of a process waits for macOS** to list its parts for sound: a second and more. It is
  made on the queue of the encoders (`StreamEngine.voice`), and so is everything a recording begins with
  (`Broadcast.begin`, `beginning`).
- `isolated deinit` needs `@MainActor` written on the class. By default isolation alone the optimised, testable build
  is refused ("containing class is not isolated to an actor"), and the Debug build is not.

### Lists, pickers and anything sized by the library (2026-12-05, pass 6)

Found by USING the app with the real corpus (`ExtraAssets`, 42 840 songs and 32 Bibles
loaded) through the UI driver, after five passes of reading code and running the unit
suite had not seen any of it. Times are a debug build; the shape is the same in release.

- **Use the app before saying anything about how it behaves.** `docs/UI-DRIVER.md`:
  `scripts/ui/build.sh`, `start.sh`, `send.sh` run a copy of the app, take pictures of
  its windows and click in it, and print how long the window was busy after each
  action. A change to a view that shows library-sized data is tried there, on the
  real corpus, before it is committed.
- **A library-sized list is a `VirtualList`** (`Views/Main/VirtualList.swift`: an
  `NSTableView` that builds the rows in view), never a SwiftUI `List`, `LazyVStack` or
  `LazyVGrid`. SwiftUI's `List` re-derives the identity of EVERY row on every update, a
  selection change included, and applies a change of rows by a quadratic diff. Measured
  in a RELEASE build on 42 840 songs: 0.3–0.5 s of frozen window per arrow key and
  0.5–2.4 s per typed letter of a search — after pass 6 had already removed the per-row
  `.id(…)` (142 s per selection) and made the list rebuild instead of diff (83 s). The
  song list and the song grid (rows of cells, a row named by its place in its group) are
  both `VirtualList`s; a new one starts from `SongListPanel.listView`.
- **A `VirtualList` reloads on a new `serial` and never compares rows**; the selection
  is put back by id; row heights are fixed, so a far row is placed exactly.
  `topSerial` shows it from the top (a new search, sort or filter), `revealSerial`
  brings the selected row into view.
- **Rows of a `VirtualList` are hosted views with the list's environment handed in**
  (`.environment(\.self, …)`); a row that needs an environment object gets it that way.
  A row is built inside its own body, so what it reads (a hover, a pin) redraws it.
- A `VirtualList` refuses an EMPTY selection while a row is selected, opens a newly
  made table on the selected row, and asks for the row to reveal through a closure,
  only when a reveal is due. Header rows float: a run of rows after the pinned group
  needs a header of its own (`SongListPanel.heading(of:at:in:)`).
- `DeferredRow { … }` stays for the SwiftUI lists that are still there (the import
  sheet, the songbook chooser): the closure handed to `ForEach` only wraps the row.
- **No menu `Picker`/`Menu` whose items are a library-sized collection**, and no
  `@Query` over one in a view that redraws while the operator types. The editor's
  songbook picker (a book per scraped album) made opening the editor 47 s and saving
  23 s; it is `SongbookChooser`, a popover that fetches names when opened.
- **A per-item callback never scans the list it reports on**
  (`ImportPlanModel.run`: a position table). 27 000 files × 27 000 rows froze the
  window for 140 s as an import finished.
- **Files from Finder are taken by `OpenFileRouter` as the Apple event they come
  in** (`applicationWillFinishLaunching`), before SwiftUI sees them. SwiftUI answers
  the event with a new main window for every file, and `.handlesExternalEvents` on
  the window's content did not keep it from that: two files made two hidden windows
  and the app stood still for 5.9 s. The buffered files are handed over 200 ms
  after a window is ready or becomes key (`flushSoon`), not at that instant: a window
  listens only once `WindowReader` has told it which window it is.
- **The task strip sits under the split view in a `VStack`**, not in a bottom
  `safeAreaInset`, which lay over the sidebar's last rows.

### What the freeze recorder found (2026-12-13, pass 7)

beta.3 was reported as still showing the colour wheel all the time. The driver got a
recorder that logs EVERY stretch the main thread did not run (`ui/stalls.log`), a
release configuration, and the whole corpus: 53 714 songs, 70 Bibles (1.7 M verses).

- **Time a RELEASE copy with the recorder on, through a whole session**
  (`TP_UI_CONFIG=Release scripts/ui/build.sh`). Pass 6 timed the actions it tried, in
  a debug build, and missed that every selection and every typed letter still froze
  the window.
- **A protocol whose conformers do heavy work is declared `nonisolated`.** The target's
  default isolation is the main actor, and it applies to a protocol too: `BibleImporter`
  was not marked, so a call through `any BibleImporter` ran each parse of a Bible import
  on the main thread although every importer class is nonisolated (1–2.4 s per file).
  Helper classes of such a type (`BibleXMLReader`) carry the word as well.
- **A request that arrives before `configure` is kept, not dropped with its state half
  set.** `SearchIndex.indexVerses` marked the module active and returned for want of a
  container; every later request for that module was skipped as "already active", and
  the open Bible had no verses in ⌘K (no reference, no text match) until another Bible
  was selected. "Already active" also has to mean published or on its way.
- **The song index of the last run is shown at launch** (`SongCatalog.load`), then
  brought up to date. The Songs screen sat on "Indexing the library…" for about 20 s
  at each launch.
- **`SongOrdering.order` sorts by a cheap key first**, then by `precedes`: the
  locale-aware comparison alone took about 4 s per key at 53 714 songs.
- An `isolated deinit` needs its class to SAY `@MainActor` (`SearchIndex`): a release
  build with testability rejected it on the default isolation alone.

### Building when iCloud holds the project (2026-11-30)

The repo lives under iCloud-synced Documents. While `fileproviderd` is busy, `xcodebuild` blocks in `NSFileCoordinator` opening the project and prints nothing after its invocation line (0 % CPU). `sample <pid>` shows `_blockOnAccessClaim`. Either wait for the provider to settle or build from an `rsync` copy outside iCloud; the source stays where it is.

### Bible book names have THREE forms — pick the right one

`BibleBook.name` is whatever the source file said, and it is very often not the
language you want. The published KJV module carries **Romanian** book names, so it
used to read „Geneza" in an English UI *and* project „Geneza 1:6" over English
verses. `BibleBookLocalization` (66 books × en/ro/es/fr/de/ru) resolves all three
forms:

| Use | Property | Language |
|---|---|---|
| Library UI the OPERATOR reads — book lists, grids, chapter headers, ⌘K rows, history, schedule labels, window titles | `book.displayName`, `localizedReference(_:)` | as set in Settings ▸ Bible (`NameMode`): the **translation's**, or the **app's** |
| The reference on the LIVE OUTPUT, and anything saved that will be projected (`displayReference`, session items, slide tokens) | `book.presentationName` | the **translation's** (`module.language`) |
| Exports and stored payloads (`.tpbible`, `.tpsong`, history rows) | `book.name` | the **file's**, untouched, so documents round-trip |

`BibleBookLocalization.localizedReference(_:)` restates a stored reference string
("Geneza 1:1" → "Genesis 1:1") for the operator without rewriting what was saved.

Three rules that are load-bearing, each with a test that fails if they are broken:

1. **Identify by NAME, never by `bookNumber`.** `OSISBibleImporter` numbers books
   with a running counter, so an NT-only file has Matthew at **1**. The number is
   a last resort and only when `testament` agrees with it.
2. **A book that cannot be positively identified keeps its own name.** No fuzzy
   matching, no near misses. Deuterocanonical books and languages with no table
   (Dutch, Hungarian, Greek — 11 of the 17 in the library) fall through untouched.
3. **Ambiguous names stay out of the table.** Romanian „1 Regi" is 1 Samuel in
   Orthodox editions and 1 Kings in others; Douay-Rheims calls 1 Samuel
   "1 Kings". Guessing puts the wrong book on the screen, so `displayName` keeps
   the file's wording when a resolved name contradicts a trustworthy number.

Book names are **data, not UI copy** — hardcoded tables, not `String(localized:)`.
That is deliberate: fr/de/ru sit at 16% catalog coverage, and a Bible book list
must be complete in every language regardless.

---

### What a part of a song is called (2026-12-26)

- `Core/SongPartName.swift` is the only place that writes "2/4", "Refren 2" or "Chorus:". `SongPartWords` (Settings ▸ Songs, `song_partWords`) says in whose words: the song's language (default), the app's, or as the song wrote them. The switch of before (`song_sectionLabelsInAppLanguage` off) still counts while nothing was chosen.
- The language is that of the original arrangement, else of the song, else what `SongLanguage.guess` says of its words, else the app's. Another arrangement may be a translation: it says its language only with facts of its own (`overridesMetadata`), else its words are asked before the song is.
- The history gets `SongPartName.recorded`, in the app's words whatever the slide says: it counts by that text.
- `written` is filled only where it is shown, and the language is never empty in a slide: two slides that look alike have to be equal, or "Update the screen" is offered for nothing. The words for the thirteen languages are a table in the code, in the order of `SongSectionKind.allCases`, and not in the catalogue: a slide is not in the language of the app.
- How a box writes it (`SongPartName.Style`) is kept in the format of the box, where a clock has its own. `SongSlide.part` goes along with the slide, so that a look can change it on the screen.
- `SongSlide.partName` and `SongPartName.spoken` are for whoever operates, in the app's language.

### Short names of the books (2026-12-26)

- `BibleBook.displayAbbreviation` is in the language `displayName` is in. The file's own counts when it reads as a short form of that name; else the table `shortNames` of the language, 66 different ones each; else one made from the name. A new language needs both tables.
- What the short names mean without doubt can be typed too (`searchKeysByNumber`). A short name that is also that of another book must be written longer ("Judas"): what is on the button has to open that book when it is typed.
- `BibleReferenceMatch.language` is that of the translation; with it the rows of ⌘K have the names the list of books has.

### Two things SwiftUI does on macOS (measured 2026-12-26 on 15.8)

- **`.labelStyle(.iconOnly)` on a `Menu` reaches the items of the menu**: they were signs without names. Put it on the label (`label: { Label(…).labelStyle(.iconOnly) }`), never on the menu.
- **`defaultMinListRowHeight` is what a `List` takes a new row for.** With 1, rows put in at the top were laid out above the edge and seen only after scrolling. Give it the height of the lowest row there is.
- `.onDisappear` and `.onAppear` on a `Group` around an `if` belong to each of its branches: they run at every change from one to the other. A task that must outlive the change is ended in the row that leaves with the sheet (`SignInRow`).

## What NOT To Do

- Do not add `@AppStorage` or `@State` for presentation display settings — they belong to the look, or to a stored property of `PresentationManager`
- Do not use `dismissWindow` — window visibility is managed by `orderOut`/`orderFront` directly
- Do not make the presentation output window opaque
- Do not create release tags by hand for pre-releases: CI tags `v<ver>-beta.N` from a push to the `beta` branch. There is no alpha and no rolling tag
- Do not use `@EnvironmentObject` — use `@Environment` with `@Observable`. The one exception is Sparkle's `UpdateController`, an `ObservableObject` by necessity
- Do not add `NSPersistentContainer` or new Core Data code. Core Data is used in exactly two places, both over the SwiftData store: `SwiftDataModelBridge` (column fetches) and `BibleBulkWriter` (bulk Bible writes)
- Do not keep a display by its place in `NSScreen.screens` — use `OutputDisplay.id`
- Do not skip `security-scoped bookmark` handling for media files — `MediaItem.resolvedURL` handles this
- Do not give toolbar/panel buttons keyboard shortcuts already owned by a menu command — the menu always wins and the button shortcut is silently dead (this is why Edit Mode has no ⇧⌘E)
- Do not call `NSApp.sendAction(Selector(("showSettingsWindow:")))` and do not use `@Environment(\.openSettings)`: the app declares no `Settings` scene, so both do nothing. Post `Notification.Name.openSettings` (handled by the key window in `MainControlView`)

---

## File Format Identifiers (for import auto-detection)

| Export type | JSON field | Value |
|-------------|-----------|-------|
| Bible | `"format"` | `"TopPresenter Bible"` |
| Songs | `"format"` | `"TopPresenter Songs"` |
| Session (.tpschedule) | `"format"` | `"TopPresenter Session"` |

All TopPresenter exports embed this identifier so importers can reliably distinguish them from generic JSON. Import MUST check the field is PRESENT (strict probe) — resilient decoders default it, which would accept foreign JSON. UTIs: `com.robyrew.toppresenter.theme` (package) + `com.robyrew.toppresenter.schedule` (public.json).

---

## Keeping This File Up To Date

**This file must be updated whenever any of the following change:**

- A new architectural pattern is introduced or an existing one is changed (e.g. a new observable class, a new notification name, a new persistence model)
- A new importer/exporter format is added (update the File Format Identifiers table + the Importer section)
- A new keyboard shortcut is added or an existing one is remapped
- A new `@Model` type is added to the SwiftData schema (update `DataMigration.swift` section + models list)
- A new screen management rule is established
- A "What NOT To Do" rule is discovered (e.g. after a painful bug or regression)
- The deployment target, Xcode version, or Swift version changes
- The versioning or release process changes
- A new localization locale is added
- Any important constraint or behaviour is explained verbally in a chat — **if it's worth saying once, write it here so it doesn't need to be said again**

When in doubt: add it. Future agents and contributors will thank you.
