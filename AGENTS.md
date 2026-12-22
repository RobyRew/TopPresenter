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
├── Core/
│   ├── AppState.swift          @Observable — global navigation + alert state
│   ├── AppCommands.swift       SwiftUI Commands (menu bar) + all Notification.Name constants
│   ├── Constants.swift         WindowIdentifiers, SupportedBibleFormat, SupportedExportFormat,
│   │                           USFMBookIDs, BibleBookCategory, PresentationDefaults
│   ├── DataMigration.swift     SchemaV1 + TopPresenterMigrationPlan (SchemaMigrationPlan)
│   ├── LibraryManager.swift    @Observable — Bible & Song navigation, search, verse caching,
│   │                           selectedMediaItem/selectedSchedule mirrors (drive tab title + panels)
│   ├── PinStore.swift          @Observable — session-only song pins („Fixează sus"); APP-GLOBAL
│   │                           (one per app, injected beside historyStore), in-memory only
│   ├── Search/
│   │   ├── SearchIndexService.swift  SearchIndex (@Observable, APP-GLOBAL) + SearchIndexBuilder
│   │   │                       (PLAIN actor, never @ModelActor): off-main-built Sendable PROJECTIONS (SongIndexEntry…)
│   │   ├── SongIndexState.swift  the song side, published as ONE value + PendingIndexChanges
│   │   ├── SongOrdering.swift    the five browse orderings, built off-main, kept incrementally
│   │   │                       + token inverted index — the browse/search backbone at 30-60k songs
│   │   └── BibleReferenceParser.swift  pure "ioan 3:16"/"1 cor 13 4-7" parser (unit-tested)
│   └── PresentationManager.swift @Observable — live output state, screen management,
│                               freeze/black/clear, all display settings (UserDefaults)
│
├── Models/                     All @Model (SwiftData)
│   ├── BibleModels.swift       BibleModule → BibleBook → BibleChapter → BibleVerse
│   ├── SongModels.swift        SongCollection → Song → SongVerse
│   └── PresentationModels.swift MediaItem, PresentationSlide, ServiceSchedule, ScheduleItem,
│                               PresentationStyle, LiveContent
│
├── Services/
│   ├── Import/
│   │   ├── BibleImportProtocol.swift   protocol BibleImporter + BibleImportResult structs
│   │   ├── SongImportProtocol.swift    protocol SongImporter + SongImportResult structs
│   │   ├── ImportService.swift         central coordinator — importer registry pattern
│   │   ├── DragDropImportHandler.swift classifies dropped files → .bible/.song/.media/.unknown
│   │   ├── TopPresenterBibleImporter.swift
│   │   ├── OSISBibleImporter.swift
│   │   ├── ZefaniaBibleImporter.swift
│   │   ├── MySwordBibleImporter.swift  (SQLite via libsqlite3)
│   │   ├── USFMBibleImporter.swift     (directory of .usfm files)
│   │   ├── UnboundBibleImporter.swift
│   │   ├── OpenSongImporter.swift
│   │   ├── OpenLyricsImporter.swift
│   │   └── PowerPointSongImporter.swift (native Swift ZIP/XML parser)
│   ├── Export/
│   │   └── ExportService.swift         Bible + Song, TopPresenter formats only
│   ├── Media/
│   │   └── MediaPresenter.swift        THE one way a MediaItem goes live (grid, panel, runner)
│   ├── Sessions/
│   │   ├── SessionModels.swift         SessionItemPayload (stable refs) + Draft + Resolution
│   │   ├── SessionService.swift        resolver REGISTRY (SessionItemResolving per itemType),
│   │   │                               append/create; new item kinds plug in here
│   │   ├── SessionRunner.swift         @Observable APP-GLOBAL runner — THE one presenter for
│   │   │                               schedule items (ScheduleView + panel never call pm.show*)
│   │   └── SessionArchive.swift        .tpschedule flat-JSON import/export + requiredMedia manifest
│   ├── Audio/
│   │   └── AudioPlayerManager.swift    @Observable — AVAudioPlayer wrapper
│   └── Video/
│       └── VideoPlayerService.swift    @Observable — AVPlayer wrapper
│
├── Views/
│   ├── Main/
│   │   ├── MainControlView.swift       root window: sidebar + content + preview panel
│   │   ├── SidebarView.swift
│   │   ├── ContentAreaView.swift       routes to the active module view
│   │   ├── PreviewPanelView.swift      routes to the active preview panel
│   │   ├── QuickSearchPalette.swift    ⌘K global search
│   │   └── Panels/
│   │       ├── BiblePreviewPanel.swift
│   │       ├── SongsPreviewPanel.swift
│   │       ├── MediaPreviewPanel.swift
│   │       ├── SchedulePreviewPanel.swift
│   │       └── CustomSlidesPreviewPanel.swift
│   ├── Bible/         BibleView.swift, BibleExportSheet.swift
│   ├── Songs/         SongsView.swift
│   ├── Media/         MediaView.swift (presentable grid), MediaLibrary.swift (MediaKind + filter)
│   ├── Schedule/      ScheduleView.swift, AddToSessionMenu.swift (shared right-click fragment)
│   ├── CustomSlides/  CustomSlidesView.swift
│   ├── Presentation/  PresentationOutputView.swift, TextBoxLayout.swift
│   ├── Import/        UniversalImportSheet.swift, ImportPlanModel.swift, BatchExportSheet.swift
│   └── Settings/      SettingsView.swift, KeyboardShortcutsSheet.swift
│
└── TopPresenterApp.swift   @main — two WindowGroups (main + presentation-output), menu commands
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

### Display Settings Persistence
- Every `PresentationManager` display property uses `didSet { UserDefaults.standard.set(..., forKey: "pm_\(property)") }`
- Keys are all prefixed `pm_` to avoid collisions
- Do not use `AppStorage` or `@AppStorage` for presentation settings — stick to the `didSet` pattern

### Presentation Output Window
- `WindowIdentifiers.presentation = "presentation-output"` — a plain, borderless, transparent `WindowGroup`
- Window is configured in `TransparentWindowConfigurator` (NSViewRepresentable inside `PresentationOutputView`)
- `PresentationManager.movePresentationWindow(to:)` finds the window by `NSUserInterfaceItemIdentifier(WindowIdentifiers.presentation)`
- **The window must never be made opaque** — background transparency is intentional for projector overlays
- Window auto-opens on app launch (0.3 s delay in `MainControlView.onAppear`)

### Staged shows must never outlive their request (v10.14)
- `presentContent` defers the content mount by 60 ms when the output window was hidden. `orderFront` flips `isVisible` **synchronously**, so a second Show milliseconds later takes the immediate path and lands FIRST — the deferred one would then overwrite the projector with stale content after the operator already moved on.
- Two guards, both required: `presentGeneration` is bumped by every show **and every clear**, and a staged apply bails unless its captured generation is still current; the staged work is also held as a `DispatchWorkItem` in `stagedShow` and cancelled outright by the next show or clear. `hasStagedShow` exposes that state — tests assert it as a precondition so they can never pass vacuously.
- `clearOutput()` MUST bump the generation and cancel: Show-while-hidden followed immediately by Escape otherwise re-mounts the content 60 ms after the clear.
- `SessionRunner` has the same hazard with a longer fuse: a `{{url:…}}`/`{{rss:…}}` TEXT item resolves asynchronously (up to `RemoteContentService`'s 6 s timeout) while nothing is on screen, so the operator very plausibly hits `next()` first. `present(item:slide:)` bumps its own `presentGeneration`, cancels `dynamicSlideTask`, and the resolution checks the generation before touching `pm`. `stop()` strands in-flight work the same way. `isResolvingSlide` drives the "resolving" affordance.

### Layout profile persistence is DEBOUNCED (v10.14)
- `profiles.didSet` no longer writes. It schedules `persistProfilesNow()` 0.3 s later, cancelling any pending write. Every profile mutation reassigns `profiles`, and the hot paths are brutal: a box drag calls `setBoxFrame` per reported delta and the static-text field calls `setStaticText` per keystroke — each previously JSON-encoded ALL three profiles and wrote the blob to UserDefaults.
- **The debounce is only safe because of the flush points.** `persistProfilesNow()` is called at the end of both editor drag gestures, from `startPersistenceGuards()` on `willTerminate`/`didResignActive` (wired in `MainControlView.onAppear`), and from `isolated deinit`. Add a flush anywhere else the app can vanish mid-edit.
- Tests that read `pm_layoutProfiles` back must call `pm.persistProfilesNow()` first.

### Auto-fit font cache: keyed, QUANTISED, and evicted oldest-first
- `fittedVerseFontSize` binary-searches text layout, so a miss costs a fistful of `boundingRect` calls (each also building an `NSFont` and a paragraph style). It is keyed per request, not a single slot — as one slot, two auto-fit boxes on screen made every call miss and overwrite the other's entry
- **The key is quantised**: box dimensions to **1 pt**, cap and padding to 1/4 pt, line spacing to 1/100. Continuous values made every frame of a gesture a fresh key. Measured: resizing a box **4.4 → 1.6 ms per delta**, a 40-delta resize **177 → 65 ms**, a size-slider drag **160 → 80 ms**, one cold fit **13 → 8.5 ms**. Moving a box was always cheap — `rect(in:).size` depends on width/height, not x/y — so this is about resizing and sliders
- Quantisation is only sound because it rounds in the **safe direction**: box and cap DOWN, padding and line spacing UP, and the search then measures the QUANTISED geometry. A reused fit therefore always belongs to a box at least as tight as the real one, so it can never cause overflow. Keep that direction if you touch it
- The search stops on **precision** (`hi - lo > 0.125`) rather than a fixed 16 iterations — an eighth of a point of font size is invisible and it saves about a third of the measurements per miss
- Eviction drops the **oldest quarter**, never `removeAll`. Clearing wholesale meant one resize gesture's junk keys evicted the entries the live output was using, and the next frame re-measured them (2.17 ms for a key that had been hot moments earlier)
- Locked by `AutoFitCacheTests`: determinism across managers, sub-point requests sharing an answer, monotonicity in box height (the safe-direction property), bounds, the pass-through when auto-fit is off, and a hot entry surviving 600 new ones

### Bookmarks & security scopes
- `resolveBookmarkRefreshing(_:)` returns the URL **plus a rebuilt bookmark when the stored one was stale** — the caller re-persists it, because only the caller knows where that bookmark lives (`Self.backgroundBookmarkKey`, a `BackgroundConfig`, a `MediaBox`). `isStale` used to be read into a local and thrown away, so bookmarks were never refreshed and eventually stopped resolving — a blank background with no error anywhere.
- `resolveBookmark(_:)` keeps its scope open on purpose: the media it points at renders continuously. For **one-shot** use (copy/export) use `withScopedBookmark(_:_:)`, which closes the scope — the export path otherwise leaked one open scope per asset.
- The global background bookmark key is `PresentationManager.backgroundBookmarkKey`, never a literal.

### SwiftData migration — deliberately NOT wired
`TopPresenterMigrationPlan` exists but is **not** passed to `ModelContainer`, and that is correct, not an oversight: V1→V2 is purely additive and staged `.lightweight`/`.custom` stages cannot express adding new `@Model` entities + relationships — they throw at stage construction. Both `DataMigration.swift` and `TopPresenterApp.swift` say so. If a future change needs a real stage, wiring `migrationPlan:` is part of that work; adding stages alone silently does nothing.

### Destructive actions
- Every irreversible library deletion goes through `.confirmDestructive(_:item:name:perform:)` (`Views/Main/DestructiveConfirmation.swift`) — bind the doomed item, the alert names it, the deletion runs only on confirm. Used by Song / ServiceSchedule / PresentationSlide / MediaItem.
- **Nothing in the app undoes a delete** — the undo stack only covers layout boxes. A context-menu mis-click mid-service must never destroy a song or a prepared service outright. Bible modules and song collections keep their own older inline alerts; new destructive actions use the shared modifier.

### Escape / Clear Behavior
- Escape → posts `.clearOutput` notification → `clearOutput()` on `PresentationManager`
- `clearOutput()` calls `hidePresentationWindow()` when **`isOutputOnOperatorScreen == true`** — NOT `isSingleScreenMode`. With a second display connected but the output aimed at the display the app window is on, the operator is just as blind while `screens.count == 2`
- ⌘⎋ → posts `.hideOutput` → `hideOutputNow()`: the panic hatch. Orders the window out immediately — no exit transition, no conditions — and stops video, but leaves `liveContent` live so the next Show resumes. Escape can be swallowed (focused text field, a presented sheet/alert); ⌘⎋ is the guaranteed way to get the screen back
- `hidePresentationWindow()` uses `window.orderOut(nil)` — **not** `dismissWindow`
- `showPresentationWindow()` uses `window.orderFront(nil)` and is called at the start of `showBibleVerse`, `showSongVerse`, `showCustomText`, and when `toggleBlack()` turns black on

### Screen Management
- Built-in screen = `NSScreen.screens.first`
- External (target) screen = `NSScreen.screens.last` when more than one screen is available
- `isSingleScreenMode = NSScreen.screens.count <= 1`
- `operatorScreen` = the screen of the window whose identifier starts with `WindowIdentifiers.main` (falls back to `NSScreen.main`)
- `isOutputOnOperatorScreen` = single display, OR output and app UI resolve to the same `CGDirectDisplayID`. Compare display **IDs**, never `NSScreen` identity — the instances are recreated on every configuration change
- On screen disconnect: configurable action (`doNothing` / `moveToAvailable` / `goBlack` / `ask`)
- **`ask` must ask BEFORE it acts** — it calls `hidePresentationWindow()` and prompts, and does not touch `presentationScreenIndex`. Moving the output onto the remaining display first buries the app *and the prompt itself* under a full-screen always-on-top overlay (`windowLevel` defaults to `alwaysOnTop` = `.statusBar`), leaving the operator with a projection they cannot see past and a question they cannot read
- A display **appearing** while the output is open also prompts (`pendingScreenChange == .connected`, `pendingConnectedScreenIndex`) — accepted via `movePresentationToPendingScreen()`. Never retarget a running output silently
- The prompt is one `.alert` in `MainControlView` with two button sets, switched on `pendingScreenChange`
- Monitoring started in `MainControlView.onAppear` via `presentationManager.startScreenMonitoring()`

### Video Output
- `VideoPlayerService` (`@Observable`) is created in `TopPresenterApp.init()`, injected via `.environment(...)` into both windows, and linked back via `PresentationManager.videoService` (weak) so `clearOutput()` stops playback
- "Play Video" in `MediaPreviewPanel` → `MediaPresenter.present` → `videoService.loadVideo(url:)` + `play()` + `pm.showMedia(kind: "video", url:)` (sets `LiveContent.contentType = .media`)
- The output window renders `OutputVideoView` (AVKit `AVPlayerView`, `controlsStyle = .none`) when `contentType == .media`; it stays mounted under the black-screen overlay so toggling black doesn't tear down the player
- `VideoPlayerService` holds `startAccessingSecurityScopedResource()` for the whole playback; released in `stop()`

### Preview Card Parity
- `PresentationPreviewCard` previews the **Bible verse selection** by default
- Non-Bible panels (Songs / Schedule / Custom Slides) must pass `pendingContent:` (`PendingContent(text:reference:subtitle:)`) so the card previews their selection before it goes live — never rely on the Bible-selection fallback there
- The preview card and `PresentationOutputView` must stay layout-identical: both render every section inside the same normalized `TextBoxFrame`s

### Uniform Box Styles (BoxTextStyle)
- EVERY text box (4 built-ins + custom) carries the same `BoxTextStyle`: `isCustomized == false` (default) inherits global text settings + section defaults (`styleDefaults(for:)` — ref 55%/semibold, translation 35%/0.6 opacity, subtitle 40%/0.6); the UI "Personalizează textul" toggle calls `enableStyleCustomization(for:)` which SEEDS fields with current resolved values
- Render exclusively through `resolvedStyle(for:)` / `outputStyle(for:)` (frozen-aware) / `resolvedCustomStyle(_:)` — never read raw style fields in views
- The old per-section properties (verseFontName, refFontWeight, showTranslationName, translationNameSizeRatio, …) are GONE; translation is a normal box (hidden by default, default frame top-left), subtitle hidden by default
- Sources support `date`/`time` with per-box formats (`formattedClock`); output wraps content in a TimelineView driven by `pm.clockTickInterval` so clocks tick live

### Per-Presenter Layout Profiles (v7 — THE layout model)
- **EVERYTHING layout-related is per presenter.** `LayoutProfile` (frames, visibility, styles, sources/formats/static texts, custom text boxes, media boxes, boxOrder, background, ContentOptions, transitions) is stored per key in `pm.profiles` (`PresentationManager.profileKeys`: "bible" / "song" / "text" / "media", persisted as ONE JSON blob under `pm_layoutProfiles`; a new `switch` over the key must cover "media"). The old flat per-box UserDefaults keys are LEGACY — read once by the init migration, never written again
- `pm.activeProfileKey` = the profile being EDITED (right bar, preview Edit Mode, Editor de Teme). It follows the sidebar module (`MainControlView.onChange(of: appState.selectedSidebarItem)`) and the editor header has a segmented Biblie/Cântece/Slide-uri picker bound to it (plus a copy-from menu → `copyProfile(from:to:)`)
- `pm.outputProfileKey` = the LIVE content's profile; output render paths use `outputOrderedBoxTokens()` / `outputBoxFrame` / `outputStyle` / `outputSectionVisible` — never the active-profile accessors
- ALL box accessors take a trailing `in key: String? = nil` (nil → activeProfileKey): `boxFrame(for:in:)`, `setSourceRaw(_:for:in:)`, `isSectionVisible(_:in:)`, custom/media CRUD, `orderedBoxTokens(in:)`, … Mutations route through `mutateProfile(_:_:)` which registers undo + persists. The flat compat properties (`verseBoxFrame`, `customTextBoxes`, `boxOrder`, `contentBackgrounds`, `contentOptions`, …) are computed views over the ACTIVE profile — fine in operator UI, NEVER in output render paths
- `relevantSections(for:)` decides which built-in boxes a presenter offers (song = verse+reference+subtitle+**chords**, NO translation; text = verse+reference). `canonicalTokens`/`orderedBoxTokens` enforce it, so songs never see Bible-only casete (and bible/text never see the chords box — `default` filters out `.chords`)
- **Chords casetá + transpose (v10)**: `TextBoxSection.chords` is a song-only built-in box (default OFF, default frame = `.defaultChords` = the verse area, so it's "tied to the verse"). It renders a chord-over-lyric chart, NOT plain text — `PresentationOutputView.sectionBox`, the editor `sampleContent`, and the preview card all special-case `section == .chords` → `ChordChartText(lines: pm.transposedSongLines(), …)` (monospaced layout so a chord at `pos` lands above lyric char `pos`). Chord data flows: `SongSlide.lines` (rich `[SongLine]`, chunked in lockstep with `text` by `splitToSlides`) → `showSongVerse(…, lines:)` → `LiveContent.songLines`; paths that only carry text use `richLines(forSlideText:in:)` to recover chords by line-text match. Transpose/capo are **display-only PM state, per song** (`chordSettings[songKey]`, read with `chordSetting(for:)` and written with `setChordTranspose(semitones:capo:forSongKey:)`; `showSongVerse` calls `syncChordTranspose`, which only records which song is live in `liveChordSongKey`; never mutate the stored song). `ChordTransposer` (pure, tested) does root/quality/bass parsing, enharmonic spelling per target key, semitone math, capo shapes + suggestions, and `recommendedKeys(fromExtensionsJSON:)`. Operator UI = `SongChordControl` (popover in the song detail header, shown when `songHasChords`): ±transpose, key picker, capo + suggested shapes, recommended-key chips, and an "Arată pe ecran" toggle that flips `.chords` visibility in the song profile. `sectionText(.chords)` returns the lyrics only to GATE mounting (non-empty == there's a chord slide); the chart reads `songLines` directly. **No overlap**: when the chords box is active (`chordsReplaceVerse(in:hasChartLines:)`) the verse box is suppressed in every render path (the chart already shows the lyrics). **Independent chord font (v10.1)**: the lyrics use the box's main `BoxTextStyle`; the chord LETTERS use a SECOND style stored under the reserved key `chordRow` in `LayoutProfile.styles` (`chordRowStyle`/`setChordRowStyle`/`resolvedChordRowStyle`/`outputChordRowStyle`). The editor's `selectedBoxStyleGroup` shows TWO `textStyleGroup`s for `.chords` (Versuri + Acorduri litere). `ChordChartText` takes `lyricStyle` + `chordStyle`, **measures** the lyric prefix width (AppKit `NSString.size`) to position each chord, so alignment holds for ANY lyric font + any chord size; it auto-fits via one scale factor
- **Song repeat markers (v10.1) — combinable bracket + count**: `applyRepeatMarker(_:count:bracket:countStyle:)` + `applyRepeatMarkerRich(...)` apply a BRACKET (`song_repeatBracket`: none/slash/bar/pipe — wraps first/last line, shifting first-line chord positions) AND a COUNT (`song_repeatCount`: none/times/bister — `(×N)`/bis/ter appended INLINE to the last line), so they combine: "‖: … :‖ (×2)". Both gate on `section.repeatCount > 1`; line count is unchanged so `text`+`richLines` chunk identically in `splitToSlides`. Count defaults to `times` so a ×N section shows immediately. `resolveRepeat(versionStyle:globalBracket:globalCount:)` maps the single per-version `repeatStyle` override (slash/bar/pipe→bracket, times/bister→count, none→both off, ""→inherit). **All paths** decorate: the filmstrip/`buildSongSlides(…bracket:countStyle:)` and the live verse-navigation path (`SongsPreviewPanel`), which builds its slides through the same `SongSlideCache.slides(for:version:)`. Settings UI = two pickers (Paranteze + Repetări) in the song-options panel
- The preview card (`PresentationPreviewCard`) renders with the explicit key `activeContentKey` (live key when live, else the panel's `formatHint`) — pass `in: key` everywhere there
- **Per-profile transitions — THREE phases**: `transitionInRaw` (first appearance), `transitionChangeRaw` (Intermediar — slide → slide), `transitionOutRaw` (clear), + `transitionDurationOverride` (−1 = global duration). `pm.contentChangeKind` ("appear"/"change"/"clear", set by `registerContentChange()` in the show* methods and `clearOutput`) decides which phase `boxTransition(in:)` builds. Catalog in `transitionOptions` (14: none/fade/zoomIn/zoomOut/slide×4/riseSoft/dropSoft/blur/blurZoom/fall/flip). Output applies `.id("\(token)|\(text)")` + `.transition(...)` per box inside `.animation(..., value: liveFingerprint)`. Editor UI lives in the **Tranziții** tab — selecting any effect (or its play button) demos it on the canvas via `playTransitionPreview` (`.id(transitionPreviewTick)` + the chosen `.transition`; commit the raw async-first or the removal plays the old effect)
- **Slide scope ("Afișare")**: every box can show on all/first/last slides (`LayoutProfile.displayOn` per section, `displayOnRaw` on CustomTextBox + MediaBox). `LiveContent` carries `slideIndex`/`slideCount` (every show* caller passes them: song verse position, slide deck position, schedule item position); gate rendering with `pm.scopeMatchesLiveSlide(_:)` — single-slide content counts as BOTH first and last. Use case: song title only on the first slide, "Amin." only on the last
- **Per-presenter casete naming + sources**: `TextBoxSection.label(for key:)` (Songs: Versuri/Titlu Cântec/Etichetă Strofă; Slides: Conținut/Titlu Slide) and `sourceOptions(for key:)` / `sourceOptionLabel(_:for:)` — song sources have no translation, all keys offer static/date/time/**slideNumber** ("2 / 7", resolved via `LiveContent.slideNumberText`). `CustomTextBox`/`MediaBox` now have resilient `init(from:)` — keep decodeIfPresent when adding box fields
- **Editor tab layout (v8/v8.2/v8.3)**: Layout tab = position/content/Afișare only; the per-box "Personalizează textul" style group lives in the **Text** tab (`selectedBoxStyleGroup`) under Text Global, and BOTH lists have the SAME 12 options in the SAME order: Font, Mărime, Greutate, Culoare, Aliniere, Vertical, Opacitate, Spațiere, Transform.(menu picker, NOT segmented — 4 segments overflow the 310pt inspector and center-clip the group), Padding, Umbră, Auto-fit — keep that parity when adding options. Per-box inherit sentinels: padding −1, shadowMode ""(global)/"on"/"off" + shadowRadius −1, autoFitMode ""/"on"/"off". Group inner VStacks carry `.frame(maxWidth: .infinity, alignment: .leading)` so an over-wide row can't center-clip the content
- **Per-box padding/shadow/auto-fit are RESOLVED STYLE fields**: `ResolvedBoxStyle.padding/shadowEnabled/shadowRadius/autoFit` — render paths take them from the style, never from `pm.padding`/`pm.shadowEnabled` directly (the old `scaledPadding` parameter is gone); auto-fit applies to ANY box whose style asks (global Auto-fit toggle still means verse box only by default)
- **Text transforms (v8.2) — STYLE-level, not field-level**: `displayFields` is GONE. `BoxTextStyle.transformRaw` ("" = inherit) resolves into `ResolvedBoxStyle.transformRaw` via `defaultTransform(for:in:)` (profile `options.textTransformRaw` = the Text Global "Transform." picker, applies to ALL boxes; legacy `referenceUppercase` still forces "upper" on the reference section). EVERY render path draws `Text(style.display(text))` — never raw text. `resolvedCustomStyle(_:in:)` needs the profile key. `BoxTextStyle` has a resilient `init(from:)` — keep decodeIfPresent when adding fields
- **Inspector structure (v8.1/v8.2) — NO quick-actions bar**: the `caseteGroup` (z-order list + add buttons + undo/redo) is PINNED above the inspector tab picker; the ROWS scroll inside the group (~3.5 visible, `rowHeight 27`, no dead space below); quick-align toggle buttons live inside Layout ▸ Poziție și Dimensiune; "Resetează Layout" sits at the bottom of the Layout tab. Don't reintroduce a toolbar row above the canvas
- **Show/Hide staging (v8.5) — transitions must actually RENDER**: `presentContent(_:)` wraps every show*: if the output window was hidden (single-screen idle) it orders the window front and mounts the content 60 ms LATER inside `withAnimation(easeInOut(phaseDuration))` — otherwise Intrare pops fully formed (a nil window, e.g. unit tests, applies immediately). `clearOutput` animates the clear with the Ieșire duration and, in single-screen mode, hides the window only AFTER `exitDuration + 0.15s` (guarded on still-not-live) — hiding immediately cut the exit animation AND left stale boxes that made the next Show crossfade like an Intermediar. The output's backgroundLayer is gated on `liveContent.isLive` with `.transition(.opacity)` so the background fades from/to transparency with Intrare/Ieșire (idle output = fully transparent)
- **The global `transitionDuration` has NO UI anymore** (removed from right bar ▸ Ieșire and Settings ▸ Comportament) — it survives only as the stored fallback base under the per-phase sliders. Don't resurface it; durations are edited per phase in Editor de Teme ▸ Tranziții
- **v9 (universal themes + text engine)**: the Teme gallery is UNIVERSAL — every panel shows every theme (a theme carries all presenter profiles); the `format` tag is only the default for newly saved themes + a badge. The gallery click-drag pans (`ScrollPosition` + `onScrollGeometryChange` + `DragGesture(minimumDistance: 12)` so taps/hover survive). Text-engine invariants: `font(at:)` MUST apply `.weight()` to custom fonts too (Greutate was a no-op for any non-System font); `resolve()`'s NOT-customized branch uses `globalVAlignRaw` directly (a stale seeded `vAlignRaw` used to stick after un-customizing); new globals `letterTracking` (pt @1080p, `.tracking(style.tracking * fontScale)` in every render path) and `shadowColorHex` (8-digit RRGGBBAA via `Color.toHexWithAlpha()`, alpha = intensity) — both in ThemePayload/capture/apply/init; per-box `tracking: Double?` (nil = global) + `shadowColorHex` ("" = global). Ranges: font ≤200 (`maxFontSize`), opacity 0–1 step 0.01 (rounded % display), line spacing 0–5 both levels, padding 0–300, shadow radius 0–50. Option order is now: …Opacitate, Spațiere, **Litere**, Transform., Padding, Umbră(color+radius), Auto-fit. Afișare scopes are per key (`displayScopeOptions(for:)`): songs add **Refren/Strofe** (chorus detection = `LiveContent.isChorusSlide`, diacritic/case-insensitive prefix refren/chorus/cor on the subtitle label). Casete list shows 4 rows; the row's drag/tap surface is ONLY the leading label area — eye/trash buttons sit outside it (18×18 hit areas) so clicks are never swallowed
- **v10.15**: EVERY box row has eye + trash, and the trash now DELETES on built-ins too — it used to only hide them, which made the trash a lie. Deletion is safe because it is recoverable: `removedSections` on `LayoutProfile` drops the section from `canonicalTokens`, `restorableSections(in:)` feeds a "Casetă lipsă" menu under the casete list, and `restoreSection` keeps the frame/style/source so it comes back with its layout rather than reset. Hidden ≠ removed: hidden is still a casetă the eye toggles, removed is not in the presenter's list at all. Removal is per presenter and survives a theme round trip. Held by `RemovableSectionTests` and the same Elimină/Șterge in both context menus. The list color swatch is a `BoxColorSwatch` button (hover ring, popover ColorPicker, "Culoarea implicită" reset) backed by `LayoutProfile.boxColors` token-keyed; `boxColor(for:pm:)` resolves custom-then-default — editor chrome only, never rendered output. `lastLiveProfileKey` keeps `outputProfileKey` on the LAST presented profile after Hide/Clear/ESC so the Ieșire transition (content → transparency) plays with the right profile's effect. Tranziții UI: group is named "Global", each phase has a DIRECT 0–3 s Durată slider writing the phase override (no checkboxes, no general duration row — the global base stays in the right bar ▸ Ieșire); the per-casetă group mirrors that (direct Durată + Întârziere 0–3 s)
- **Per-box transitions (v8.2)**: `LayoutProfile.boxTransitionOverrides` keyed by z-order TOKEN holds `BoxTransition` (isCustomized gate + own in/change/out effects with "" = inherit, `delay` stagger, `duration` −1 = inherit). Per-PHASE durations: `transitionInDuration`/`transitionChangeDuration`/`transitionOutDuration` (−1 = profile general). Resolution order: box override → phase override → profile `transitionDurationOverride` → global. `boxTransition(in:token:)` resolves it all; a box with its own delay/duration carries its own `.animation(...)` clock; output's container animation uses `resolvedTransitionDuration(in:)`. UI: Tranziții tab = "General" group (3 effect rows + per-phase "Durată proprie" checkboxes + general duration toggle) + per-SELECTED-casetă `boxTransitionGroup` ("Personalizează tranziția"). Setting a pristine override DELETES the dict entry
- **Theme hover preview**: resting on a `ThemeCard` for 350 ms applies the theme TRANSIENTLY (`beginThemeHoverPreview`/`endThemeHoverPreview` — snapshot + applyPayload, never registers undo, restores on unhover/onDisappear). It is a NO-OP while `liveContent.isLive` (the projector must never flicker), and `applyTheme` calls `endThemeHoverPreview()` first so undo captures the true previous look
- ThemePayload carries `profiles` (+ global text/background); legacy flat payloads decode via `LegacyKeys` into identical per-presenter profiles. `.tptheme` v2 asset slots: "background", "profileBackground:<key>", "mediaBox:<key>:<uuid>" (v1 "contentBackground:<key>" and "mediaBox:<uuid>" still import)

### NEVER enumerate fonts on a render path (v10.15) — this was the real bug
- `NSFontManager.shared.availableFontFamilies` talks to the font server: **268 ms** on the first call in a process, **0.1 ms** on every call after. It sat in a `@State` initialiser on `LayoutEditorSheet`, so the editor paid 268 ms on the main thread during its first render whether or not anyone opened a font menu
- That is what "the Theme Editor is slow" actually was. The real app reported **867 ms** for the first switch to the Text tab vs 57 ms for later ones, and ~110 ms for the other tabs. Nine synthetic probes all predicted ~150 ms and all missed it, because none of them touched `NSFontManager`. **When a cost appears exactly once, look for one-time framework initialisation, not per-control cost** — that shape (expensive first, cheap after) is the whole diagnosis
- Now `FontFamilies.all` (`Core/Layout/FontFamilies.swift`): a `static let` for run-once thread-safe init, built from `CTFontManagerCopyAvailableFontFamilyNames()` because Core Text is thread-safe where `NSFontManager` is not, filtered of "."-prefixed system families to match what `NSFontManager` returned. `FontFamilies.warm()` runs it on a background queue from `TopPresenterApp.init`, and `FontFamilyPicker` reads it in `menuNeedsUpdate` — so nothing on a render path ever waits for it
- Other one-time costs measured while hunting this, all small enough to ignore: first `ColorPicker` 19 ms then 7 ms, first `Slider` 23 ms then 17 ms, first segmented `Picker` 28 ms, first custom `NSFont(name:)` 5.7 ms. 230 `String(localized:)` lookups cost 0.28 ms total — localisation is NOT a render cost. Keeping four tabs mounted costs 0.16 ms per interaction vs 0.04 ms for one

### NEVER use `Slider(value:in:step:)` — this was THE Theme Editor bug
- On macOS a stepped `Slider` renders an `NSSlider` with **one tick mark per step**, and it is catastrophic. Measured, main-thread CPU, eight sliders: `in: 8...200, step: 2` → **2476 ms**; the same range with no `step:` → **67 ms**. For `in: 0...1, step: 0.01` (a hundred ticks each): **2285 ms vs 41 ms — 56x**
- This alone was the Theme Editor. The app's own bisect put **827 of the Text tab's 868 ms** in the single Text Global group, and that group holds ~8 stepped sliders. Everything else in the tab totalled 41 ms
- Use `Binding<Double>.snapped(_:)` (`Core/Layout/SteppedSlider.swift`) instead: `Slider(value: b.fontSize.snapped(2), in: 8...200)`. It rounds to the nearest multiple in the setter, so behaviour is identical while the control stays continuous — the ticks were never visible at inspector size anyway. It also skips a write when the snapped value is unchanged, which matters because these properties persist in `didSet`
- Locked by `SnappedBindingTests`, including the **-1 "inherit" sentinel** the per-box styles depend on: snapping must not drift it, or a customised box silently stops inheriting
- Why thirteen synthetic probes missed it: they all used `.constant(0.5)` for slider values and a *few* sliders per probe. The same Text Global group measured 136 ms with `.constant` and **1336 ms** with real `Bindable(pm)` bindings — but the binding was never the cause, the `step:` was. **Replicate the real call, not its shape.**

### Why the inspector costs what it costs — measured, don't re-theorise
- The panel's cost is **AppKit control instantiation**, roughly linear in how many controls are on screen. Debug build, M-series, main-thread CPU, per control: SwiftUI **segmented** `Picker` **~10 ms**, menu `Picker` ~8.6 ms, `Slider` ~5.8 ms, `Toggle` ~5.8 ms, `ColorPicker` ~3 ms. A `Picker` over the 200 font families was 183 ms (fixed — see the font picker section)
- Text Global is ~13 rows in ONE `GroupBox` and they nearly all fit the ~420 pt viewport, so **laziness cannot help there** — there is almost nothing below the fold. Measured: `GroupBox { VStack(13 rows) }` 164 ms vs inner `LazyVStack` 117 ms vs 5 rows only 38 ms
- Laziness DOES dominate once content exceeds the viewport, and the cost then goes **flat**: 8 groups eager 492 ms vs lazy 124 ms; 16 groups eager 593 ms vs lazy **112 ms**. So every `GroupBox` inner stack in the inspector is a `LazyVStack`, and the outer tab stacks are too. Keep it that way when adding groups
- AppKit equivalents, if a tab ever has to get faster still (measured, 16 controls): SwiftUI segmented 159 ms → `NSSegmentedControl` 83 ms (1.9x); 10 menu `Picker` 86 ms → `NSPopUpButton` 15 ms (**5.8x**); `Slider` → `NSSlider` 47.7 → 46.2 ms (**no gain — NSSlider is the cost, not SwiftUI**); `Toggle` → `NSSwitch` 34.5 → 11.8 ms but a SwiftUI `Toggle` renders a CHECKBOX on macOS, so that swap changes the look
- **The floor for ~15 visible controls is ~100 ms, and it is NOT a Debug artefact.** Measured both ways after making `PresentationManager` explicitly `@MainActor` (which is what unblocked Release testing): 13 rows in one group = Debug 136 ms / **Release 179 ms**; 30 rows across 5 lazy groups = Debug 99 ms / Release 104 ms. Release is no faster, because the work is inside AppKit and SwiftUI — already compiled with `-O` — not in this project's Swift. Do not "just ship Release" expecting it to be quicker
- **Fewer VISIBLE controls is the only structural lever that measured a real win.** 30 rows across 5 `GroupBox`es (99 ms) beats 13 rows in ONE `GroupBox` (136 ms) — more content, less time, because laziness defers the groups below the fold while a single tall group builds all of it. When a group grows past ~10 rows, splitting it is a performance change, not just cosmetics
- Harness notes: time with `clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)` (wall time is dominated by the runloop pump), host at a REALISTIC 310x420 inside a real `NSWindow` or nothing is ever off screen, `print` from the test host is not forwarded — use `Issue.record(Comment(rawValue:))` and read it with `xcresulttool get test-results tests --path <.xcresult>`

### Inspector tabs: ONE at a time, via a switch — a ZStack was tried and reverted
- `inspector` renders `ScrollView { tabContent(activeTab) }`. Keeping every visited tab mounted in a `ZStack` and toggling opacity was shipped and then **reverted**: to size itself a `ZStack` must measure its children, which defeats the `LazyVStack`s inside them. Measured on the same 50-row content: **switch 95 ms, ZStack of four 462 ms — 4.8x worse on the first build**, in exchange for revisits at 55 ms instead of ~165 ms. It optimised the case nobody complains about and taxed the one everybody feels
- The lesson generalises: **a lazy container inside anything that needs its ideal size stops being lazy.** `ZStack`, `.frame(height:)` driven by content, and anything measuring for layout will all do it. When laziness silently stops working, look for a parent that has to measure
- Measured costs of the real tab switches at the time of the revert (real app, DEBUG console line in `inspector`): Text first build **866 ms**, other tabs' first build ~110 ms, any tab already built 55 ms. Text is the expensive one because it renders `textTab` (~30 controls) plus `selectedBoxStyleGroup` → `textStyleGroup` (~19 controls + 12 tooltips each, and TWO of them for the chords box)

### Why the inspector costs what it costs — measured, don't re-theorise
- The panel's cost is **AppKit control instantiation**, roughly linear in how many controls are on screen. Debug build, M-series, main-thread CPU, per control: SwiftUI **segmented** `Picker` **~10 ms**, menu `Picker` ~8.6 ms, `Slider` ~5.8 ms, `Toggle` ~5.8 ms, `ColorPicker` ~3 ms. A `Picker` over the 200 font families was 183 ms (fixed — see the font picker section)
- Text Global is ~13 rows in ONE `GroupBox` and they nearly all fit the ~420 pt viewport, so **laziness cannot help there** — there is almost nothing below the fold. Measured: `GroupBox { VStack(13 rows) }` 164 ms vs inner `LazyVStack` 117 ms vs 5 rows only 38 ms
- Laziness DOES dominate once content exceeds the viewport, and the cost then goes **flat**: 8 groups eager 492 ms vs lazy 124 ms; 16 groups eager 593 ms vs lazy **112 ms**. So every `GroupBox` inner stack in the inspector is a `LazyVStack`, and the outer tab stacks are too. Keep it that way when adding groups
- AppKit equivalents, if a tab ever has to get faster still (measured, 16 controls): SwiftUI segmented 159 ms → `NSSegmentedControl` 83 ms (1.9x); 10 menu `Picker` 86 ms → `NSPopUpButton` 15 ms (**5.8x**); `Slider` → `NSSlider` 47.7 → 46.2 ms (**no gain — NSSlider is the cost, not SwiftUI**); `Toggle` → `NSSwitch` 34.5 → 11.8 ms but a SwiftUI `Toggle` renders a CHECKBOX on macOS, so that swap changes the look
- **The floor for ~15 visible controls is ~100 ms, and it is NOT a Debug artefact.** Measured both ways after making `PresentationManager` explicitly `@MainActor` (which is what unblocked Release testing): 13 rows in one group = Debug 136 ms / **Release 179 ms**; 30 rows across 5 lazy groups = Debug 99 ms / Release 104 ms. Release is no faster, because the work is inside AppKit and SwiftUI — already compiled with `-O` — not in this project's Swift. Do not "just ship Release" expecting it to be quicker
- **Fewer VISIBLE controls is the only structural lever that measured a real win.** 30 rows across 5 `GroupBox`es (99 ms) beats 13 rows in ONE `GroupBox` (136 ms) — more content, less time, because laziness defers the groups below the fold while a single tall group builds all of it. When a group grows past ~10 rows, splitting it is a performance change, not just cosmetics
- Harness notes: time with `clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)` (wall time is dominated by the runloop pump), host at a REALISTIC 310x420 inside a real `NSWindow` or nothing is ever off screen, `print` from the test host is not forwarded — use `Issue.record(Comment(rawValue:))` and read it with `xcresulttool get test-results tests --path <.xcresult>`

### Inspector tabs: only the active tab is built — the mounted ZStack was tried and reverted
- `inspector` is `ScrollView { tabContent(activeTab) }`. Keeping every visited tab mounted in a `ZStack` (shown by opacity, v10.15) was tried and REVERTED: it made the first build of a tab 4.8× more expensive (95 ms for a switch against 462 ms for a ZStack of four) and every hidden tab kept observing state. The measurements below are why switching costs what it does, and where to look if it has to get faster
- Measured on an M-series Mac, Debug build, main-thread CPU per switch: **rebuild ~165 ms, revisit ~178 ms; mounted ~41 ms.** The cost is AppKit control instantiation, not layout or observation: a SwiftUI `Picker` costs **~7 ms**, a `Slider` ~4.6 ms, a `Toggle` ~4.1 ms, and a tab holds dozens. For scale, a `Picker` over the 200 font families cost **183 ms** and three `ColorPicker`s cost only 8.8 ms — do not assume the heavy control is the one that looks heavy, measure it
- A SwiftUI `Picker` with FIVE items costs about twice what the hand-rolled `NSPopUpButton` in `FontFamilyPicker` costs with two hundred. If a tab ever needs to get faster still, converting its small pickers to that pattern is the lead — not trimming items
- Each tab now owns its own `ScrollView`, so it keeps its scroll position across switches (it used to reset)
- To re-measure: host `HeavyTab`-style control clusters in an `NSHostingView`, drive an `@Observable` tab index, and time with `clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)` — wall time is useless because the runloop pump dominates it. `print` from a test host is NOT forwarded by xcodebuild; surface numbers with `Issue.record(Comment(rawValue:))` and read them via `xcresulttool get test-results tests --path <.xcresult>`

### Dynamic casetes: clock, countdown, elapsed (v10.15)
- Sources `date`, `time`, `countdown` and `elapsed` are offered by EVERY presenter. `countdown` counts towards a target and **clamps at 0:00** rather than going negative; `elapsed` counts away from it. An unconfigured span reads `0:00`, so a box nobody finished setting up says "not started" instead of showing something wrong
- Configuration rides in the box's **existing `sourceFormat` slot**, encoded as `style|tz=<identifier>|target=<ISO8601>` (`PresentationManager.ClockOptions`). That slot exists to configure a source and already flows through themes, `.tptheme` export/import and undo, so a configured countdown survives all of it with **no schema change**. Unknown segments are ignored, so a theme written by a newer build degrades to its style instead of failing to parse. The target is second-precision — a countdown has no use for milliseconds — so a round trip drops any fraction
- Time zone is per box, so one screen can show another city's clock. An unknown identifier falls back to `.current` rather than failing
- **`clockTickInterval` is the refresh contract**: nil when no time-based casetă is VISIBLE in the live profile, 1 when something shows seconds, 60 otherwise. A countdown formatted `hm` deliberately ticks at 60 — asking for 1 s there would wake the whole output sixty times a minute to redraw a number that cannot have changed. Extend `consider(source:format:)` when adding a time source, or it will not refresh
- Inspector rows appear only for those four sources (`clockOptionsRows`), so a verse box does not grow four controls nobody needs
- Held by `ClockOptionsTests` (encoding round trip, legacy bare styles, unknown segments, zone effect, clamping, span widths) and `ClockTickTests` (the cadence, including a hidden box not keeping the clock running)

### The font picker must stay lazy (v10.15)
- `FontFamilyPicker` is an `NSViewRepresentable` over `NSPopUpButton`, **not** a SwiftUI `Picker`, and that is a performance contract rather than a style choice. There are ~200 installed font families and the Text tab holds two pickers over them; a `Picker` builds every `Text` + `NSMenuItem` the moment it appears, which is what made switching to the Text tab lag. Wrapping it in `.equatable()` did nothing — that skips re-evaluations, and the cost is the FIRST build
- The menu carries exactly ONE item (the family the closed control displays) and is filled in `menuNeedsUpdate` — on open. `menuDidClose` collapses it again, asynchronously, so the selection action fires against the full menu first. The coordinator's `owner` is refreshed in `updateNSView` because it holds a struct COPY, and a stale copy writes into a stale binding's setter
- Locked by `FontFamilyPickerTests` (item counts closed vs open, write-through, the `""` inherit sentinel showing "Global"). Don't "simplify" this back to a `Picker`
- Still eager in that tab, and the next suspects if it feels slow again: three `ColorPicker`s in Text Global (each an `NSColorWell`) plus more in the per-box group. `BoxColorSwatch` is the cheap in-repo pattern (button + popover) if they need the same treatment

### Layout observation is MANUAL and TIERED (v10.15) — read this before touching a box accessor
- `pm.profiles` is **`@ObservationIgnored`**. `@Observable` tracks whole stored properties and has no per-key granularity inside a `Dictionary`, so while it was observed, nudging one box invalidated every view that had ever read a layout value — the canvas, the casete list, all four inspector tabs, the preview. Reading `pm.profiles` directly from anything a view can reach subscribes to NOTHING and the view goes stale
- Observation is published by hand in three tiers. Every read declares what it depends on, every write declares what it dirties:
  - **coarse** — `profile(_:)` / `mutateProfile(_:_:)`. Bumped by *every* mutation. The safe default: an accessor is coarse unless it deliberately opts into something narrower
  - **chrome** — `readChrome` / `mutateChrome`. Background, `ContentOptions`, transitions. Profile-level, not per-box
  - **box** — `readBox(token:)` / `mutateBox(token:)`. One box: frame, style, source/format/static text, visibility, displayOn, per-box transition override, box colour, and one entry of `customTextBoxes`/`mediaBoxes`
  - **structure** — `readStructure`. Box SET + stacking order. Dirtied only by `mutateProfile` (add/remove/reorder), never by `mutateBox`
- Tokens come from `sectionToken(_:)` / `customToken(_:)` / `mediaToken(_:)` — the same strings as the z-order tokens, so observation keys and render order can never drift apart
- **The rule when in doubt: use `mutateProfile`.** It is slower and never wrong. A too-narrow write is a view that never refreshes; a too-narrow READ is the same bug from the other end. Wholesale replacement (undo/redo, applying a theme, `.tptheme` import) must call `invalidateAllProfiles()` — `applyPayload` already does
- `LayoutProfile` stays a **struct** on purpose. Reference-type box models were considered and rejected: undo/themes snapshot via `captureThemePayload()`, and value semantics are what make those snapshots free *and* impossible to alias. Granular observation did not require giving that up
- Tested two ways in `LayoutObservationTests` (tick bookkeeping) and `LayoutObservationDependencyTests` (`withObservationTracking` — what SwiftUI actually sees). The dependency tests are the real contract; they include positive cases (`aBoxStillHearsAboutItsOwnEdits`, `chromeEditsStillReachTheBoxesThatInheritThem`) so they cannot pass by observing nothing. **Add a case there whenever you add a box accessor**
- Watch for inherited reads: `defaultTransform(for:in:)` feeds EVERY box's `resolvedStyle`, so when it read the profile coarsely, one drag delta re-resolved every box's style — the whole canvas, tens of times a second. Anything on a per-box render path must not read coarsely

### Per-Content Backgrounds & Themes
- **Backgrounds support the full media trio** (image / animated GIF / looping muted video) at BOTH levels: global (`backgroundMediaTypeRaw` + `backgroundMediaURL`) and per-content (`BackgroundConfig.mediaTypeRaw`). Render via `activeBackground(for:frozen:)` + `BackgroundMediaView` (plays on output/editor, thumbnail in the preview card) — never read backgroundEnabled/backgroundImage directly in render paths
- Bookmarks: ALWAYS use `PresentationManager.makeBookmark(for:)` / `resolveBookmark(_:)` — they try security-scoped first and fall back to plain (app-container files have no scope)
- Themes (`Theme` with `formatRaw` "all"/"bible"/"song"/"text"/"media") snapshot the ENTIRE look; the panel footer hosts a THUMBNAIL GALLERY (`ThemeGalleryView`, filtered by the panel's format + universal themes), with card context menus (apply/update/rename/format/export/delete); `ThemeMenuControl` remains in the editor header
- **Decoding is resilient**: `ThemePayload`/`Theme`/`BackgroundConfig`/`ThemeArchive` use decodeIfPresent with defaults — adding payload fields never breaks stored themes again. Keep this invariant when adding fields
- **.tptheme import/export**: directory package (theme.json `ThemeArchive` v2 + media/ with every referenced file). Export strips bookmarks and embeds files; import copies media into the app container (`themeMediaDirectory(for:)`) and re-bookmarks — themes are fully portable. UTI `com.robyrew.toppresenter.theme` declared in Info.plist
- The editor is called **"Editor de Teme"** everywhere (sheet title, toolbar, menu, footer button)
- Editor tabs: Layout / Text / Fundal / **Tranziții** — NO output/hardware settings in the editor; screen/window-level/transition/disconnect live in Settings (⌘,) ▸ Proiecție (`ProjectionSettingsTab`) AND compactly in the right bar's **Ieșire** disclosure (StyleQuickSettings `.output`, beneath General). Themes describe the LOOK, Settings describe the DEVICE
- **Per-presenter options** (`ContentOptions` keyed "bible"/"song"/"text"/"media", theme-persisted, resilient decoding): text transform (none/upper/lower), uppercase reference/title. Applied at RENDER time (each box runs `ResolvedBoxStyle.display`; `displayFields` is gone) — output uses the live content key, the preview card uses its panel's `formatHint`. Extend ContentOptions (with decodeIfPresent defaults) when a presenter needs a new option
- Media module output prefs (NOT theme): `videoLoopsByDefault`, `fullscreenVideoFillRaw` — Settings ▸ Proiecție ▸ Media AND the Media panel's StyleQuickSettings `.media` section
- **Live Bible anchor (v10.5)**: `pm.bibleLiveAnchor` snapshots what's PRESENTED (translation+book+chapter+range); ←/→ while live call `pm.stepBibleAnchor(direction:context:)` — browsing/selection NEVER moves the live flow; Show/double-click/session runner re-anchor via the structured params of `showBibleVerse`; `clearOutput` clears the anchor. Don't reintroduce selection-driven live pushes
- **Black/Freeze are OUTPUT-only**: the preview card always renders content; the output state shows as NEGRU/ÎNGHEȚAT badges. Never blank the preview
- **Background stays on Hide (v10.5)**: `pm.backgroundStaysOnHide` (theme-persisted, default ON, toggle in Fundal) keeps the theme background rendered when `liveContent.isLive == false`
- **Personalizează OFF = full reset**: the customize toggle writes a fresh `BoxTextStyle()` (sentinels), never just the flag — stale per-box values must not survive
- **Song versions (v10.5)**: `Song.originalVersionID` picks the ORIGINAL (default) version; `activeVersion` resolves it (else first by order); import auto-sets `overridesMetadata` on versions whose metadata differs from the first and defaults the original to the first WITH a songbook; GOAT round-trips `"original": true`; star button in the detail panel's version picker calls `ImportService.applyOriginalVersionChange` (re-flattens SongVerse cache + re-links songbook)
- **IMPORT IS ONE PATH (v1)**. Every entry point — the menu items, each library's Import button, a window drop, a Finder double-click — posts `.importFiles` and lands in `UniversalImportSheet`, hosted ONCE in MainControlView. There were five interfaces with different capabilities; do not add a sixth. The pieces, in order:
  - `ImportCatalog` — the ONE answer to "what can we import?", DERIVED from `SupportedBibleFormat`/`SupportedSongFormat`/`MediaKind`. Adding a format here reaches the open panel, the folder walk, the classifier and the in-app format list at once. Never hand-roll an extension list again (there were four, and they disagreed: `.flv` was a video to one and an image to another)
  - `ImportScanner` — expands a selection. Budget, NOT a depth cap: `maxDepth 8`, `maxCandidates 5000`, `maxVisitedEntries 200k`, and every truncation is REPORTED (`Result.truncations`). The old depth-3 cap silently returned half a folder. The beach-ball protection is the extension filter — it never opens a file it cannot use — not refusing to look deep. Extensionless files are probed (OpenSong) via mapped prefix reads. Top-level entries that yielded nothing come back in `Result.rejected`; files found by walking INTO a folder do not (listing a Documents tree one file at a time is noise)
  - `DuplicateResolver` — a pure function over value types, matching by INDEX not `PersistentIdentifier`, so the batch and interactive paths cannot drift apart. Identity ladder per kind (first hit wins, each with a confidence), then a content comparison to grade it. Identical content is ALWAYS skipped, whatever the policy: re-dropping a file you already have is not a conflict. `matchedOn` and `differences` are written for the dialog — an operator can only choose well if they can see what was compared
  - `ImportCoordinator` — runs kinds in `kindOrder`: **media, bible, song, theme, slides, session**. Media BEFORE sessions is a correctness rule, not a preference: `importSession` re-links media against the library as it stands, so a session imported first arrives with everything missing. Its `Summary` distinguishes imported/skipped/replaced/merged/failed/unsupported — a bare count cannot tell "12 imported" from "2 imported, 10 already there", which is how a silent double-import goes unnoticed
- **Native formats own their extensions (v1)**: `.tpbible` `.tpsong` `.tpsongcollection` `.tpslides` `.tpschedule` `.tptheme` — all in `TopPresenterFormat`, all declared in Info.plist with `UTTypeIconFile` + `LSHandlerRank: Owner`. They still ARE JSON (`UTTypeConformsTo: public.json`), so Quick Look, `jq` and git all still work; what the extension buys is the icon, the double-click and an open panel that offers OUR documents. **`.json` is no longer read or written** — a `.json` is refused with an actionable message (rename / re-export), never "unrecognized file". Filenames come from `ExportNaming`: `<Name>[_<Qualifier>]_TopPresenter_<Type>.<ext>`, redundant on purpose because Windows and WhatsApp hide the extension
- **Export is TopPresenter-only (v1)**: plain-text and CSV writers are GONE. They were lossy one-way doors — what they wrote could never be read back. Only TopPresenter reads what TopPresenter writes, and everything it writes it reads back whole
- **Performance backbone (v10.6)**: the Songs browser and ⌘K read ONLY `SearchIndex` projections (SongIndexEntry etc.) — NEVER iterate/fault Song models per keystroke or per cell (`collections.flatMap { $0.songs }` is banned). Real @Models are fetched ON DEMAND by id (`withSong`, predicate + fetchLimit 1). The index rebuilds off-main (SearchIndexBuilder, a plain actor — see "Library work and the main thread"), debounced on `.libraryDidChange` — POST that notification from every song/media/session mutation site or the UI goes stale. Verse full-text search covers the ACTIVE translation only (`indexVerses(moduleID:)`, follows module switch in MainControlView). ⌘K = QuickSearchPalette (Spotlight-style; Enter opens, ⌘Enter presents; reference parser + songs + verses + media + sessions). NO fetch-all to find one row — use a #Predicate (Song has `#Index` on id/title/ccliNumber); SongItemResolver has a ccli fast-path.
- **⌘K palette v2 (v10.7)**: the palette's `body` renders `hits: PaletteHits` STATE only — the search runs ONCE per (30 ms debounced) keystroke in a detached task via `PaletteSearch.run(query, in: index.snapshot())`. NEVER put searching into a computed property the body re-reads (the v1 palette recomputed the full search ~30× per keystroke through `sections`/`runningIndexBase`). Typo tolerance = `TokenIndex.fuzzyCandidates` (prefix-Levenshtein; `fuzzyDistance`: 0 for ≤3 chars / 1 for 4-6 / 2 for ≥7) — the fuzzy fallback fires per-token only when exact prefix has ZERO hits, and vocabulary scans run OFF-main only. Verses have their own `TokenIndex` (built in `buildVerses`) — no linear `contains` over 31k rows. Recents = `PaletteRecentsStore` (UserDefaults, cap 10, shown on empty query). Matches are highlighted via `paletteHighlight` (`range(of:options:[.caseInsensitive,.diacriticInsensitive])`). RESULT PRIORITY (user-locked, CONTEXT-AWARE since v10.10): section DISPLAY order comes from the pure `paletteSectionOrder(context:)` (SearchIndexService) keyed on `appState.selectedSidebarItem.rawValue` — reference is ALWAYS pinned first (it only exists when the query parses as one); Bible tabs then float verses above songs, Media/Schedule float their own kind, everything else keeps reference → `songsByTitle` → verses → `songsByContent` (lyrics-only matches) → media → sessions. The boosted section (first after ref) gets a collapsed cap of 8. Display-only — ranking INSIDE sections never changes; AppState is per-window so ordering is per-tab. SEARCH LOG: `HistoryStore.recordSearch` fires on COMMIT (open/present with a typed query) and on ABANDONED dismiss (non-empty query, nothing opened, kind "abandoned") — NEVER per keystroke; shown in History ▸ Căutări (`searchSummaries()` groups by folded query). NUMERIC query tokens match EXACTLY (`TokenIndex.candidates(for:)` — "matei 1 2" must never pull songs quoting "Matei 28:19") and never fuzz; single DIGITS are indexed (songbook numbers). Palette rows are identified by RESULT id — never `.id(flatIndex)` (an index-identity override made lazy rows render one result's content under another section's header). VERSE RANKING (v10.8): `buildVerses` sorts chapters/verses (relationship arrays are UNORDERED — index position = canonical Bible order); `PaletteSearch.bookHint` (STRICT name/abbrev prefix, any token position, never the reference parser's fuzzy) scopes „isus fapte" to Faptele Apostolilor — scoped hits rank FIRST, then global phrase-first hits capped 2/book while filling (spread), then relaxed. Songs rank by `presentCounts[songKey]` (HistoryStore.songSummaries, refreshed in rebuildNow) inside each bucket. `PaletteSearch.run` carries 50/category + per-category TOTALS; the palette owns collapsed caps (8/6/6/5/5) + „Arată mai multe" (`expandedSections`, reset per query). AUTOSCROLL: keyboard-only via `scrollTarget` + `anchor: nil` (minimal), hover suppressed ~250 ms after an arrow press — hover/click must NEVER scroll the list. SESSIONS (v10.13): ⌥↩ or row context-menu „Adaugă la sesiune" appends the selected result via `sessionDraft(for:)` → `SessionService.append` (library-linked payloads; target = selectedSchedule → most recent → new). The palette STAYS OPEN on ⌥↩ (stack several items) with a transient footer note; schedules are fetched on demand (FetchDescriptor limit 8), never @Query in the palette.
- **System Spotlight (v10.7)**: `SpotlightIndexer.reindex(songs:sessions:)` replaces a whole domain after a FULL song build or any session change; the incremental apply (≤64 named songs) calls `SpotlightIndexer.update(songs:removing:)` with just those songs, queued behind any push in flight, never cancelling it (a full push stopped between batches leaves the domain half-filled). Domains "songs"/"sessions", ids `song:<uuid>`/`session:<uuid>`; deep links come back as `CSSearchableItemActionType` activities handled in `MainWindowRoot.openFromSpotlight`. New findable entity kinds → extend BOTH the indexer and the parser/handler.
- **Verse index cache (v10.10) — build once, never contend**: `SearchIndex.indexVerses` resolves in-memory LRU (3 modules, `versePayloadLRU`) → `VerseIndexCache.load` on disk (binary plist, `App Support/TopPresenter/VerseIndex/<moduleID>.plist`, decoded in a detached task — pure file IO) → ONE `builder.buildVerses` walk, then `cache.save()`. NEVER reintroduce a SwiftData verse rebuild on module switch or on `.libraryDidChange`/`rebuildNow` — the rebuild storm shares the store coordinator with the main thread's display faults and beachballs version switching (song edits must never touch the verse index; bibles only change via import, which re-selects its module, or delete, which goes through `SearchIndex.moduleDeleted`). Cache invalidation = bump `VerseIndexCache.currentFormat` whenever BookIndexEntry/VerseIndexEntry/TokenIndex change shape (stale files are ignored and rebuilt, never migrated); module delete removes its file + LRU entry; Settings ▸ Avansat ▸ „Reindexează tot" (`reindexEverything`) wipes everything.
- **App-wide accent + highlight (v10.11)**: view code uses the globals `appAccent` and `appHighlight` (Core/AppAccent.swift) — NEVER `Color.accentColor` (ignores the in-app choice). SELECTION visuals (selected verses/chapters/books/cards/palette rows/module checks) use `appHighlight`; everything else accent. Backed by the @Observable `AccentStore`: accent = `.system` (LIVE `NSColor.controlAccentColor`) | preset | `.custom` (ColorPicker, persisted as sRGB components "appAccentCustom"); highlight follows the accent by default (`highlightFollowsAccent`) or gets its own preset/custom. Reading the globals in `body` registers Observation so a settings change re-renders everything; native controls follow the ONE `.tint(AccentStore.shared.tintOverride)` at MainWindowRoot — `tintOverride` is NIL on `.system` (controls INHERIT the real macOS accent; NSSwitch/NSPopUpButton IGNORE a tint built from the dynamic `NSColor.controlAccentColor`, which kept painting them with the old asset accent) and a concrete Color otherwise. The app has NO global accent asset: `AccentColor.colorset` + `ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME` were DELETED (v10.13) — never recreate either. Picker = swatch rows + ColorPicker wells in Settings ▸ Interfață ▸ Aspect (`AppAccentOption.presets` excludes `.custom` — the ColorPicker IS the custom swatch). Semantic colors (BibleBookCategory, palette row kind tints) stay non-accent.
- **⌘K show/hide FX (v10.11)**: the palette owns LAYERED transitions — the dim `Color.black` gets `.transition(.opacity)` (scaling it from the panel's corner read as a black sheet sliding in from the side), the panel gets the scale(0.92, top-right anchor)+opacity. Every `showQuickSearch`/`isPresented` flip goes through `withAnimation(QuickSearchPalette.showHideAnimation)` (capsule button, ⌘K handler, palette dismiss). Container-level `.animation(value: showQuickSearch)` is BANNED — it animated every coincident layout change (the module switch when Enter opens a result) with the palette's spring.
- **Pane resize dividers (v10.11)**: `paneResizeDivider` drags MUST use `DragGesture(coordinateSpace: .global)` — the divider itself moves while resizing, so local-space translation measures against a moving origin (feedback loop, the "very buggy" jitter). Hover cursor push/pop is guarded while a drag runs.
- **ResizableSplit = THE module layout (v10.12)**: every module (Bible "split_bible", Songs "split_songs", Media "split_media", Schedule "split_schedule", Custom Slides "split_custom") is `ResizableSplit` (Views/Main/ResizableSplit.swift) — navigation/list LEFT (default 1/3, FRACTION persisted per key so window resizes keep proportion, clamped minLeading…maxFraction), content RIGHT, one identical draggable divider (global-coordinate drag, guarded cursor). NEVER reintroduce `HSplitView` for module layouts and never fixed-formula pane widths. Media's right side = `MediaDetailPane` (big thumbnail preview + Prezintă via MediaPresenter).
- **Media preview + live framing (v10.14)**: `MediaDetailPane` previews with its OWN `AVPlayer` (video muted by default, audio via the local transport) — NEVER the live `VideoPlayerService`/`AudioPlayerManager`: auditioning a clip must not touch what the congregation sees. Images decode at full resolution (bytes off-main, `NSImage` built on the MainActor — NSImage is not Sendable). The preview holds the file's security scope for its lifetime and tears down on selection change/disappear. FRAMING of full-screen media is LIVE state on PresentationManager — `fullscreenVideoFillRaw` (fit|fill) + `mediaZoom` (1…3) + `mediaPanX/Y` stored as FRACTIONS of output size (resolution-independent); `PresentationOutputView` applies scale+offset inside a GeometryReader for BOTH the image and video layers, and every new present calls `resetMediaFraming()`. Pan is a drag on the preview, active only above 100%.
- **Dynamic slides / token pipeline (v10.13)**: Custom Slides (and session TEXT items via the SessionRunner hook) store TEMPLATES with `{{scheme:argument#field|option}}` tokens (Core/SlideTokens/) resolved at PRESENT time. Grammar lives in `SlideTemplate.parse` (pure, tested — `{{{{` escapes, malformed stays literal, the `|option` may sit on the argument OR after the field). A NEW data source = ONE `SlideDataProvider` registered in `SlideTokenResolver.providers` — never special-case schemes elsewhere. Local providers (bible/song/date/time) resolve over SearchIndex PROJECTIONS (song `ccli`/`slide1` and `|ABBREV`-pinned translations are the only on-demand model fetches, predicate + fetchLimit 1). Remote (url/rss) go through `RemoteContentService`: hard 6s timeout, per-URL cache TTL 5 min, STALE fallback — a token may slow a present by at most the timeout, it can NEVER fail one (unresolved renders "—"). No live-ticking on the output in v1 — resolution happens per present. Editor UI: token WIZARDS („Inserează date” — verse/song/date/API-RSS cu „Testează”), never ask users to hand-write syntax; slide rows show the ⚡ token-count chip.
- **Schedule composer (v10.12)**: the old AddScheduleItemSheet is DELETED — sessions are built from the INLINE `ScheduleContentPicker` pinned under the running order (disclosure state "scheduleComposerOpen"; `.addScheduleItem` notification opens it). Songs/media rows come from SearchIndex projections (`searchSongs`/`index.media` — never fetch-all per keystroke), Bible passages go through `BibleReferenceParser.parse` over the ACTIVE translation's verse index (live preview + verse count), and EVERY add goes through `SessionService.append(SessionItemDraft…)` so items carry stable library-linked payloads. Real @Models are fetched by predicate + fetchLimit 1 only at add time.
- **Sidebar**: ONE native `List` for the content modules, plus a self-sizing, hand-styled utility cluster (History · Settings · Account) pinned to the bottom (`SidebarView`). It is NOT a second `List`: a scroll-disabled `List` needs a guessed fixed height, which left dead space under the last row or clipped the Account row.
- **Settings live IN-APP (v10.10)**: sidebar ▸ Settings (`SidebarItem.settings`) routes to `SettingsContentView` (History-style header + segmented sections; the old `Settings{}` window scene is DELETED — ⌘, is `SettingsCommands` replacing `.appSettings`, posting `.openSettings` handled by the KEY window via `onKeyWindowNotification`). ADVANCED tab: hidden until 10 quick clicks (≤2s apart) on the sidebar Settings row set `@AppStorage("advancedSettingsUnlocked")` (SidebarView.registerSettingsClick); contains reindex + the destructive delete-alls (`AdvancedSettingsTab`, every destructive op behind its own confirmation, delete-all-bibles also calls `SearchIndex.moduleDeleted` + `VerseIndexCache.deleteAll`). New SidebarItem cases must be handled in ContentAreaView AND PreviewPanelView (exhaustive switches).
- **Bible navigation is by COORDINATE (v1.1)**: `Core/Persistence/BibleNavigator.swift` (app-global `.shared`, invalidated on any `.libraryDidChange` naming Bibles) resolves `(module, book, chapter)` with a targeted `FetchDescriptor` + `relationshipKeyPathsForPrefetching = [\.verses]`, caches resolved passages by coordinate (cap 24) and caches the SPINE separately — `bookNumbers`, `chapterNumbers`, `chapterCounts` — because crossing a boundary needs only integers. NEVER walk `module.books` / `book.chapters` / `chapter.verses` to FIND something: `stepBibleAnchor` used to fetch every module, fault all 66 books, sort every chapter and then sort its verses ON EVERY ←/→ PRESS, and `book.chapters.count` in the book list faulted every chapter of every book per render (×3 inside `ViewThatFits`). `adjacentChapter` crosses into the neighbouring book and walks past books with no chapters; `prefetchNeighbours` warms both sides after a present. `LibraryManager.canAdvanceToNextChapter`/`canReturnToPreviousChapter` are STORED and recomputed in `refreshCachedVerses` — the preview panel reads them four times per render, so as computed properties they re-faulted the module spine every frame.
- **MEASURED on a real library (v1.1) — `TopPresenterTests/RealLibraryPerformanceTests.swift`**: the only performance evidence that counts. It opens a COPY of a real store (`TEST_RUNNER_TP_REAL_STORE=…/default.store`, always under the app container's `Data/tmp/` — the sandboxed test host cannot create Core Data's `_EXTERNAL_DATA` beside a store in `/private/tmp`), times the paths a service exercises with the OLD code re-implemented inline against the NEW, and writes a markdown table (`TEST_RUNNER_TP_PERF_OUT`). `RealLibraryScaleUp` imports `.tpsong` files from `TEST_RUNNER_TP_SCALE_SOURCE` until `TEST_RUNNER_TP_SCALE_TARGET` songs (Sunday's 40k came from `ExtraAssets/`). Skipped when unset, so CI never sees it. Every number below is from it, at 40 000 songs / 820 733 verses unless stated. **Do not "optimise" this codebase without running it first** — three of the changes in this section were guesses that measured WORSE before they were fixed.
- **`relationshipKeyPathsForPrefetching` makes SwiftData aggregate loops SLOWER (v1.1)**: `v.song?.id` over 39k verses took 19 s faulting and 25 s prefetched; `ver.song?.id` over 43k versions 24 s → 34 s. SwiftData materialises the full related object per row. Prefetch is right for ONE parent and its children (`BibleNavigator.passage` prefetches `verses` for one chapter); it is wrong for "every row of a table and its parent". Never add it to a loop without the harness.
- **The song index is a file, `SongCatalog` (2026-12)**: an SQLite database beside the store (`fileURL(forStoreAt:)`) with the line of each song, its words (FTS5), the marks a duplicate is told by, and the saved orderings. It is derived: delete it and it is made again. `sync` compares the row version Core Data keeps (`Z_OPT`) of every song with the one it saw last and reads only the songs whose number moved, so it needs nobody to tell it what changed. The store is only ever READ with SQL. `SearchIndexBuilder.songEntriesByWalking` remains for stores in memory, and is what the catalogue is compared with in the tests. `Song.webURL(inExtensionsJSON:)` is the static form both share.
- **A song edit updates ONE index entry (v1.1)**: post `Notification.Name.postSongChange([ids])` from anything that knows which songs it touched (editor save, verified toggle, move, create). It makes the change show sooner; what is read again is decided by `SongCatalog.sync`, whoever posted. In-memory stores go through `SongIndexState.applying`, which edits only the postings that changed (`TokenIndex.replacing`, `TokenIndex.removing`); `TokenIndexIncrementalTests` compares that with a full rebuild. Before this, one verified-toggle re-walked the library and contended the store with the next Bible step — the "15 s per verse" on a Sunday.
- **`TokenIndex.build` walks unicode SCALARS and runs chunked across cores (v1.1)**: 13.4 s → 3.1 s over 27 MB of lyrics. `TokenIndex.tokens(in:)` is the ONE tokeniser (build, incremental swap, and `searchTokens` all use its word rule); a `Character` walk on already-folded text paid grapheme segmentation for nothing. Chunks are contiguous ranges so concatenated postings stay ascending, which `match` relies on.
- **Ranking: precomputed, and sort LIGHT keys (v1.1)**: `SearchIndex.rankTable(for:)` packs `priority.rank` for every song once per (generation, rules) — rank is a function of the entry and the rules, never the query — and `PaletteSnapshot.ranks` carries it to the detached palette query. Inside `PaletteSearch.songBuckets` the thing sorted is `(index, rank, popularity, foldedTitle)`, NOT the entry: sorting 17-field entries with ten refcounted Strings retained/released ten Strings per swap, and that — not folding, not ranking, not bridged strings (all three were tried and measured flat) — was most of the 600 ms a 22 000-hit query cost. **3.9 s → 178 ms.** `SongIndexEntry.foldedTitle` is folded once at build time.
- **Chapter counts are the relationship's own COUNT(*) (v1.1)**: `BibleNavigator.chapterCounts` reads `book.chapters.count` per book, once per module, cached. It was rewritten twice on theory before being measured: prefetching every chapter object cost 89 ms cold, a `fetchCount` with a `$0.book?.id == bookID` predicate cost 252 ms (it joins through the UUID column, not the FK) — the original faults cost 22 ms and the cached form costs 16 ms.
- **Update channel is PERSISTED and the feed is immutable per release (v1.1)**: `UpdateChannel` (stable|beta) lives in UserDefaults (`updateChannel`) and seeds the Sparkle delegate; the old beta toggle was a plain `var` on the delegate and forgot itself on every launch. Stable items carry no `<sparkle:channel>`, betas carry `beta`. Every release has its OWN asset URL (`releases/download/v<full-version>/TopPresenter-<full-version>.zip`); the rolling `v<ver>-alpha` tag that overwrote one URL per push left 39 of 40 feed items pointing at bytes that no longer existed ("improperly signed"), all on the beta channel, so a fresh install on the stable default saw NOTHING. `appcast_upsert.py` drops every `-alpha` item (all verified 404), caps items PER CHANNEL (`MAX_ITEMS_PER_CHANNEL`, 10) and writes `sparkle:minimumSystemVersion` from `MIN_OS`.
- **The updater on the developer's Mac fails because the app is AD-HOC SIGNED (v1.1, measured)**: with the installed 0.1.0, every Sparkle check hangs 60 s and fails with `NSURLErrorDomain -1001 "The request timed out"` on the feed URL, while Little Snitch's network extension logs `Could not find app info … No current verdict available` at the same millisecond — it cannot identify a process with `Signature=adhoc, TeamIdentifier=not set`, so it never issues a verdict and the flow is held until the app gives up. The feed, the channel logic and Sparkle were all fine (`curl` fetches it instantly; the EdDSA signature verifies). This reproduces on ANY Mac with a Network-Extension firewall. Fixes: a Developer ID signature (CI does it when the six signing secrets exist — see the workflow) or, per machine, an explicit Little Snitch allow rule for `/Applications/TopPresenter.app`. Diagnosis tools: `/usr/bin/log show --predicate 'process == "TopPresenter" AND subsystem == "org.sparkle-project.Sparkle"'` and `… 'subsystem CONTAINS "obdev"'`. **`log` in this repo's Bash sandbox is zsh's builtin, not `/usr/bin/log` — always use the full path, or every query silently returns nothing.**
- **Release paths (v1.1)**: `main` push / PR = build + tests only. `beta` branch push = `v<MARKETING_VERSION>-beta.N` (N = highest existing + 1), pre-release with immutable assets, feed item on `beta`. Tag `v<MARKETING_VERSION>` (no `-`) = stable release + feed item with no channel; the tag must equal the project's `MARKETING_VERSION` or the build fails. The bundle's `CFBundleShortVersionString` is set to the FULL string (`1.0.1-beta.3`) at build time so the About box, the Versions list and the feed agree; `CFBundleVersion` is the run number, monotonic across every branch and tag, which is what Sparkle compares. The `github-pages` environment must allow the `beta` branch and `v*` tags (both rules are set).
- **Library sweeps never run in `body` (v1.1)**: a filter/sort/group pass over `SearchIndex.songs` belongs in `.task(id: <inputs>)` writing `@State`, never in a computed property `body` reads. `SongListPanel` had `filtered` (computed) read three times per render plus a grouping pass — four sweeps of 40k entries every time anything re-rendered the panel, including selecting a song. The input struct must name EVERY dependency (query, sort key, each filter, `index.generation`, `pinStore.pinnedSongIDs`, `priority.rules`) or the list goes stale. Same rule for `SongSlideFilmstrip.slides` (`buildSongSlides` decodes every section's `linesJSON`) and the per-version chord map (`SongChordIndex`). `SongSlide.id` is derived (`"<sectionKey>#<index>"`), NOT a fresh `UUID()` — a minted id makes `ForEach` treat every slide as new and rebuild every thumbnail.
- **Every library mutation NAMES its kind (v1.1)**: post via `Notification.Name.postLibraryChange(.song)` — never a bare `.libraryDidChange`. An un-named post means "assume everything", and `SearchIndex.rebuildNow` then re-walks the whole song library (three full-table fetches) because a photo was deleted or a session renamed.
- **Songs can be CREATED, not only imported (v1.1)**: `SongFactory.create(title:in:context:)` makes a song with its Original version, one empty verse section and the flattened `SongVerse`, so it is editable AND presentable immediately. New songs land in the collection marked `sourceFormat == SongFactory.manualSourceFormat` ("manual") — matched on the marker, never the localized name, so renaming it does not start a second one. The editor discards a never-kept song on Cancel via `LibraryManager.songEditIsNew`; reverting it to its empty snapshot would leave an untitled row behind.
- **Section kinds and labels (v1.1)**: `Core/SongSections.swift`. `SongSectionKind.classify` maps whatever an importer wrote (`chorus`/`refren`/`estribillo`/`Pre-Chorus`…) onto a canonical kind — longest-prefix first, so "prechorus" is never read as "chorus", and anything unrecognised stays `.other` (forcing it to `.verse` renumbers the projector). `SongSectionLabeling.labels(forTypes:)` names sections in the APP's language with their position: verses read „2/4" against the VERSE count, other kinds read their name, numbered only when the song has more than one. Governed by `song_sectionLabelsInAppLanguage` (default on); `songTypeColor`/`songTypeLabel`/`songSectionTypes` are shims over the enum — do not reintroduce parallel string switches.
- **Result priority is the operator's, and configurable (v1.1)**: `Core/Search/SongPriority.swift` — ordered `SongPriorityBand`s over a fixed set of `SongFacet`s (songbook/author/collection/source/website/language), each with an ordered value list; `restrictedToValues` is what separates "any song with an author" from "songs written here" (a value of a facet every song has). Persisted by `SongPriorityStore` (app-global, UserDefaults). Applied INSIDE the relevance buckets of `PaletteSearch.songBuckets` — relevance still wins, priority breaks ties, and priority outranks popularity because one is configured and the other inferred. Edited in Settings ▸ Cântece, whose value picker is fed from `SearchIndex.songs` so a book name cannot be typed in a form that silently matches nothing.
- **ONE song ranking (v1.1)**: ⌘K and the Songs tab both call `PaletteSearch.songBuckets`/`rankedSongList` — title-prefix, then title-contains, then lyrics/author, with the fuzzy fallback. The Songs tab used to AND-match and render alphabetically, so the same query ranked differently per box and one typo returned nothing. While a query is active the browser shows ONE flat section (A-Z headings would scatter the ranking) and `ScrollViewReader` reveals the selected song — ⌘K selected results the list never scrolled to.
- **List-row perf invariants (v10.7)**: (1) NEVER stack `.onTapGesture(count: 2)` + `.onTapGesture` on a row — AppKit waits out the double-click interval before delivering the single click; use `.gesture(TapGesture(count: 2))` + `.simultaneousGesture(TapGesture())` (see BibleVerseRow). (2) JSON-backed @Model computed vars (`BibleVerse.runs` & friends) must NEVER decode per row render — go through `VerseRunsCache`. (3) Row selection checks read `libraryManager.selectedVerseIDs` (Set, maintained by `didSet` on `selectedVerses`) — never `.contains` over the model array.
- **Toolbar (v10.9) — CUSTOMIZABLE, per-module**: `.toolbar(id: "tp-toolbar-v2-\(sidebarItem.rawValue)")` — the id keys macOS's persisted customization, so EVERY module keeps its own user-edited layout (right-click → Customize Toolbar…). All items are `ToolbarItem(id:)` with stable ids (`bible.*`, `songs.*`, `output.*`, `search`); pickers are `.customizationBehavior(.disabled)`, delete buttons `.defaultCustomization(.hidden)`. The `search` item is a CAPSULE BUTTON that opens the ⌘K palette (`showQuickSearch`) — the LEGACY toolbar search (`bibleSearchQuery`/`searchBible`/`searchResultsView`/`songSearchQuery` + BibleSearchResult/SongSearchResult) was DELETED; never reintroduce a second search path, ⌘K owns global search. The media kind filter lives in MediaView's OWN header (one filter UI); Freeze sits next to Black/Clear in the presentation group
- **Bible browser skeleton (v10.9, split refined v10.10)**: ONE skeleton for list AND grid modes — left THIRD (`GeometryReader`, clamped 280…480) holds books + chapters, right two-thirds = `BibleContentPanel` full-text verses ALWAYS. Inside the third the arrangement is per-mode (user-locked): GRID stacks `BibleBooksGridPane` over `BibleChaptersPanel` (adaptive dense grid); LIST puts `BibleNavigationPanel` LEFT and `BibleChaptersPanel(fixedColumns: 2)` RIGHT — EXACTLY 2 chapter columns there. BOTH internal splits are USER-RESIZABLE via `paneResizeDivider` (fat invisible hit area + hairline + NSCursor push/pop; caller clamps and persists): list chapters width = `@AppStorage("bibleListChaptersWidth")` (clamp 84…paneWidth*0.6), grid books height fraction = `@AppStorage("bibleGridBooksFraction")` (clamp 0.25…0.8). Don't revert to fixed frames. The old `BibleGridNavigationView` drill-down (levels + breadcrumb + number-only verse grid) is DELETED — don't resurrect it. Book taps go through `selectBookOpeningFirstChapter` (new book → chapter 1 auto-selected; same book keeps the chapter). Verses header has ‹ › chapter steppers + the content toggle icons (Titluri/Note/Referințe/Strong). Keyboard flow in the verses panel (armed by clicking a verse): ↑↓ move selection, ←→ step chapters, Enter presents (single verse rich via shared `projectBibleVerse`, ranges joined)
- **Tabs auto-name only (v10.4)** — the manual "Rename Tab" toolbar button/alert was REMOVED; `autoTabTitle` in MainControlView derives per module (bible: "(RO) EDC100 – ref", songs, media, schedule: session name + date via the testable `MainControlView.scheduleTabDetail(name:date:)`). Don't reintroduce `@SceneStorage("tabCustomName")`
- **Media is a PRESENTABLE module (v10.4)**: MediaView = type tabs (Toate|Foto|Video|Audio) + rich grid (video/audio `durationSeconds` badges, artwork thumbnails via async `MediaThumbnailFactory`) + search on `libraryManager.mediaLibraryQuery`; selection = `libraryManager.selectedMediaItem` (NO notifications). The panel mirrors Bible/Songs anatomy and steps prev/next through `MediaLibrary.filter(...)` — THE one ordering shared with the grid. ALL "present media" paths go through `MediaPresenter.present` (fullscreen image = `pm.showMedia(kind:"image")` decodes the NSImage inside the caller's security scope → `LiveContent.mediaImage`; video = shared `VideoPlayerService`; audio = plays only, never claims the output). New media kinds = a `MediaKind` case + classify rule + icon
- **Sessions (v10.4)**: `ScheduleItem.payloadJSON` (= `SessionItemPayload`, resilient Codable) stores STABLE refs — song `HistoryStore.songKey` (+ optional versionID/versionName), bible translation-abbrev + book/chapter/verse numbers, media id + name fallback; `title/content/subtitle` remain display SNAPSHOTS. Resolution via `SessionService.resolve` (registry of `SessionItemResolving` per itemType — extend there, don't grow a switch); misses → `.missing` (greyed row + ⚠, runner skips). `SessionRunner` (app-global @Observable) is THE ONLY presenter for schedule items — slide-by-slide next/prev (songs expand via `buildSongSlides` with the CURRENT song options at present time), jump-to-item, `presentOnce` for one-shots. „Adaugă la sesiune" = shared `AddToSessionMenu` fragment in the Bible verse / song / media context menus („Sesiune nouă…" creates instantly, no sheet). `.tpschedule` = FLAT JSON (`SessionArchive`, schemaVersion 1, format "TopPresenter Session" REQUIRED on import) + `requiredMedia` manifest; media re-links by id→name on import — media files are NOT embedded
- **Sidebar destinations**: `SidebarItem.contentItems` (bible/songs/media/schedule/customSlides) and `utilityItems` = `[.history, .settings, .account]`, all selectable. `.history`→`HistoryView`, `.settings`→`SettingsContentView`, `.account`→`ProfileView`.
- **Single output window**: locate it via `presentationWindows` (plural) and call `dedupePresentationWindows()` (closes extras) at the top of `showPresentationWindow`/`movePresentationWindow`/`positionOnScreen` + after the launch auto-open (guarded by `hasPresentationWindow`); the presentation `WindowGroup` is `.restorationBehavior(.disabled)`. This killed the "two overlapping outputs" (state-restoration + auto-open) bug — don't reintroduce an unguarded `openWindow(.presentation)`
- **Song verified flag + edit log (v10.2)**: `Song.verified` (Bool, round-trips through GOAT — `songDictV2` writes `"verified"`, `TopPresenterSongImporter` reads it), `Song.modifiedDate` (drives the Recente sort), `Song.editLogJSON`→`editLog: [SongEditEntry]` (coarse change log, INTERNAL — not exported). The song editor snapshots the song to GOAT on open (`ExportService.exportSongToTopPresenterJSON`); **Renunță** reverts via `ImportService.applyResult(_:to:modelContext:)` (the GOAT→Song builder clears + rebuilds versions/sections from a `SongRecord`, the one place a file's fields are mapped to the library's); **Gata** diffs old↔new via `ImportService.summarizeChanges(old:new:)` → appends edit-log entries. `SectionEditorCard` uses `@FocusState` so clicking a section drives the editor preview. Library: verified badge in `songBadges`, "Doar verificate" filter + `verificat`/✓ search token, sort header chips (`SongSortKey` = A-Z/Artist/Carte/Limbă/Recente). Song slide thumbnails have PREVIEW + trash (delete = remove the section behind the slide, `.confirmationDialog`)
- **Song library browse (v10.3)**: the browser search lives on `LibraryManager.songLibraryQuery` (SHARED — NOT the Quick Search `songSearchQuery`), so detail-panel chips can set it. `SongDetailPanel` chips are clickable `searchChip(_:query:)`/`searchText(_:query:)` that set `songLibraryQuery` (find similar by artist/book/language/style/theme). `filtered` is grouped into subtle `Section` headers by the active `SortKey` (`grouped` + `initialLetter` diacritic-folded; Recente = ungrouped) in BOTH list and grid (grid uses `pinnedViews: [.sectionHeaders]`). `Song.sourceFile` (filename, stamped in `ImportService.importSongItems`, set in `applyResult`) + `Song.webURL` (best-effort URL dug out of `_extensions`) show above the slides; the detail header is Title · book · artist(≤~half width) left, history "Prezentat ×" + key/chords + Edit (large) right
- **Unified z-order for EVERY box** (sections + custom + media interleaved): per-profile `boxOrder` token list ("section:<raw>" / "custom:<uuid>" / "media:<uuid>"), reconciled via `orderedBoxTokens()` (pure — safe in view body; new boxes land on top, media defaults to the back). ALL render paths (output `orderedBoxes`, preview card, editor canvas) iterate this order — never hardcode section/media layering again. Reorder via drag in the Casete list (front-first, `reorderBoxToken(_:above:)`) or the Ordonare context menu on any box (canvas + list)
- Custom + media boxes are renamable (`name` field, context-menu Redenumește); translation & subtitle rows have a trash button that HIDES them (built-ins are never deleted)
- Hidden boxes are COMPLETELY invisible everywhere — preview card AND editor canvas pass `showsHiddenBoxes: false`; the only place a hidden box appears is the Casete list (dimmed, eye to re-enable)
- The per-box Vertical picker lives INSIDE the "Personalizează textul" toggle (with a Global segment); non-customized boxes inherit `globalVAlignRaw`
- The GLOBAL text palette includes weight (`globalWeightRaw` — inherited by every section whose design default is regular), vertical alignment (`globalVAlignRaw` — inherited when a box's `vAlignRaw` is empty), and opacity (`globalTextOpacity` — multiplied into non-customized boxes). Every option must exist at BOTH levels — never add a per-box style control without its global counterpart
- The Fundal tab shows the global background + the EDITED profile's own background only — switch profiles in the editor header to set the others

### Multi-Window Tabs
- Each main window/tab owns its OWN `AppState` + `LibraryManager` (created in `MainWindowRoot`) — different tabs can browse different modules with different Bible sources. `PresentationManager`/audio/video are app-global: ONE output, whichever tab presses Show drives it
- File ▸ Filă Nouă (⌘T) opens a new window that joins as a native tab (`tabbingMode = .preferred` set in `WindowReader`); capped at 10 main windows
- **Notification handlers in window-hosted views MUST use `.onKeyWindowNotification(_:perform:)`** (WindowNotifications.swift), never raw `.onReceive` — otherwise every tab reacts to every menu command. Output-wide commands (black/freeze/clear/font size) are handled ONCE by `PresentationCommandRouter` (created in App.init), never per window
- **The main toolbar IS customizable** (`.toolbar(id: "tp-toolbar-v2-\(sidebarItem.rawValue)")`, see the Toolbar bullet above); an older rule here banned it. What still holds from that rule: every item needs a stable `ToolbarItem(id:)`, and nothing may add a second sidebar toggle (a duplicate item id is an `NSToolbar` assertion crash).

### Layout Undo / Redo
- Snapshot-based (`registerLayoutUndo()` called at the top of every box mutator; snapshots reuse `ThemePayload`); registrations <0.8s apart coalesce so a drag = one step; `applyPayload` sets `isRestoringLayout` so restores never re-register; undo/redo buttons live on the "Casete" group title in the editor. New box mutators MUST call `registerLayoutUndo()` first

### Fixed Text Box Layout (the layout system)
- Four FIXED built-in text boxes — verse content, reference/title, translation name, subtitle — each a `PresentationManager.TextBoxFrame` (normalized 0…1 x/y/width/height of the target screen), plus user-created `CustomTextBox`es (own text + style, stored in each profile)
- **Boxes never move or resize with their content.** Text is laid out INSIDE its box (horizontal alignment from text settings, per-box vertical alignment `BoxTextStyle.vAlignRaw`, falling back to `pm_globalVAlignRaw`); `padding` is the inner horizontal inset
- Persisted inside the profile blob (`pm_layoutProfiles`); always go through `boxFrame(for:)` / `setBoxFrame(_:for:)` — overloads take `TextBoxSection` or `BoxIdentity` (`.section(...)` / `.custom(UUID)`) and clamp via `TextBoxFrame.clamped()`; freeze snapshots the frames (and custom boxes) like every other display setting
- **Resolution adaptivity:** font sizes are authored at a 1080-point reference height (`PresentationManager.referenceScreenHeight`) and multiplied by `fontScale(forHeight:)` / `targetFontScale` at render time. Normalized boxes + scaled fonts = the layout adapts automatically to any resolution / aspect ratio / PPI. Auto-fill must pass SCALED font/padding (`pm.fontSize * pm.targetFontScale`)
- `fittedVerseFontSize(text:boxSize:maxSize:padding:)` expects screen-scaled maxSize/padding; reference/translation/subtitle/custom boxes use `minimumScaleFactor` inside their boxes
- Bible auto-fill measures against `pm.verseBoxPointSize` — `LibraryManager.versesCountThatFits(screenSize:)` expects the verse-box point size, not the screen size
- The old per-section offset/scale/padding transforms and the `VerseTextRenderer` text-bounds overlay are GONE — do not reintroduce content-driven box geometry

### Layout Editor (the design studio)
- `LayoutEditorSheet` in `TextBoxLayout.swift` is THE home for all styling: canvas (drag/resize/click-select boxes, right-click context menus, arrow-key nudge 1%/⇧5%, quick-align TOGGLES that restore the previous frame on second press) + tabbed inspector — Layout / Text / Fundal / Tranziții
- Opened via: toolbar "Layout Editor" button, the `LayoutEditorButton` footer in every preview panel, or Presentation ▸ Layout Editor… (all post `.openLayoutEditor`)
- **The right preview panel is OPERATIONAL ONLY** — preview, navigation, Show/Hide/Black/Freeze/Clear, audio/video transport, Multi-Verse + General quick toggles. New style settings go in the Layout Editor inspector, never back into `StyleQuickSettings`
- Edit Mode (toolbar toggle) shows the drag/resize overlay on the preview card; fine editing happens in the Layout Editor
- Every box shows its DATA SOURCE (inspector "Sursă:", box tooltip, context-menu header). Built-in sections can be hidden (per-profile `visibility`); custom boxes support duplicate/delete
- **Sources are configurable on EVERY text box**: built-in sections default to `"auto"` (their natural field — keep that default) but can be overridden via `pm.sourceRaw(for:)` / `setSourceRaw` to any live field (mainText/reference/translation/subtitle), static text (`pm.staticText(for:)`), or date. Custom boxes default to `"static"`. All rendering goes through `pm.sectionText(_:main:reference:translation:subtitle:now:in:)` / `CustomTextBox.resolvedText` — output passes live values, preview passes its preview values, editor passes samples. A non-"auto" translation-box source bypasses the showTranslationName/isBible gate
- **Media boxes** (`PresentationManager.MediaBox`, stored per profile): image/GIF/video overlays with opacity, corner radius, edge feather (blurred-mask border fade), fit/fill, and `showOnRaw` content filters (always/bible/song/text). Rendering in `MediaBoxViews.swift` — GIFs animate via NSImageView (`animates = true`), videos loop muted via AVQueuePlayer+AVPlayerLooper and PLAY ONLY on the real output (preview/editor show placeholders)
- Picker gotcha: never attach `.help()` (or other modifiers) to tagged segmented-picker items — it breaks tag matching and the tabs stop switching
- Drag gotcha: box drag/resize gestures MUST measure in the overlay's named coordinate space (`TextBoxEditOverlay.canvasSpace`) — measuring in the moving view's own space feeds back into the gesture and the box jitters/shakes

### Sandbox Persistence
- The app is sandboxed (`com.apple.security.app-sandbox`); any user-chosen file that must survive relaunch needs a **security-scoped bookmark**, not a raw path
- Background image: bookmark stored under `pm_backgroundImageBookmark` (set in `setBackgroundMedia`, removed in `removeBackgroundImage()`)
- Media files: `MediaItem.bookmarkData` / `resolvedURL`

### Import Pipeline Rules
- **NEVER spawn child processes (ditto, unzip, …) to read user-selected files** — children of a sandboxed app do NOT inherit the user's file-access grant, so extraction fails. PPTX is read in-process via `ZipArchiveReader` (Services/Import) — central directory + stored/deflate entries through the Compression framework (`COMPRESSION_ZLIB` == raw DEFLATE)
- Import file pickers (Bible + Songs) are intentionally UNRESTRICTED (no allowedContentTypes) — the selected format decides parsing; restricting types made .pptx unselectable. Keep them unrestricted

### Bible format = the GOAT superset (schemaVersion 1.0.0)
- **TopPresenter Bible JSON** (`schemaVersion: "1.0.0"`) is the superset of every format. All rich fields are OPTIONAL (empty when a source lacks them); `text` is always present for display/search. Decoding is version-agnostic + resilient (decodeIfPresent) — the importer keys on field presence, never on `schemaVersion`, so older/plainer files still import.
- Per-verse: `text`, `runs?[]` (`{text, kind, strong?, morph?, gloss?}`, kind = `plain|woc|add|divineName|quote` — carries red-letter + italics + Strong's + interlinear gloss at sub-verse granularity, concatenation reproduces `text`), `footnotes?[]`, `crossReferences?[]` (`{label?, targets[]}`; legacy `{references[]}` still decodes), `hasWordsOfChrist`, `gloss` (verse-level interlinear reading). Per-chapter: `headings?[]` (`{beforeVerse, level, text}`). Per-book: `nameEnglish`, `abbreviation`, `introduction`. Per-translation: `versification`, `canon`, `nameLocal`, `languageName`, `copyright`, `about` (foreword essays), `source`, `year`, `direction`, `hasWordsOfChrist`, `hasStrongs`, `incomplete`. Every level also carries `_extensions` (stored as `extensionsJSON`) so unknown/future fields round-trip. **The SwiftData model stores the COMPLETE superset losslessly** (BibleModule/Book/Chapter/Verse extended 2026-06-16; all additive optionals → lightweight migration); rich arrays as JSON strings (`runsJSON`/`footnotesJSON`/`crossRefsJSON`/`headingsJSON`); shared Codable types (`VerseRun`/`BibleHeading`/`BibleFootnote`/`BibleCrossRef`) in `BibleImportProtocol.swift`; `BibleRichData.encode` stashes them. Import → store → re-export is fully lossless; other formats (OSIS/USFM/MySword/Zefania) import/merge into the same DB and re-export as `toppresenter_json`.
- **Casete (box) Bible sources** (`PresentationManager.sourceOptions` "bible" case → `resolveBoxSource` → `LiveContent`): beyond `mainText`/`reference`/`translation`/`subtitle`, the Bible profile offers `heading`, `footnote`, `crossReference`, `gloss`, `strongs`. `LiveContent` carries these (populated by `showBibleVerse(...)`); `LibraryManager.selectedVerses{Footnotes,CrossRefs,Heading,Gloss,Strongs}` derive them for the live selection.
- **Format feature matrix** (importers now CAPTURE these instead of stripping): headings (OSIS `<title>`, USFM `\s`, eBiblia `headings`); red-letter, italics, divine names, Strong's, notes and cross-references from every format that has them, through `BibleChapterBuilder`. `ExportService.exportToTopPresenterJSON` emits the full v2 schema — import any format, re-export the GOAT.
- **eBiblia data layer (reverse-engineered live, 2026-06-16)**: verses `eb<code>:BB:CCC:VVV`; extras `eb<code>-res:…` with key suffixes `t`(heading)/`x`(cross-ref)/`f`(footnote); front matter/foreword in the single `ebart:b:<code>` article (no separate book-intro keys); name in `ebart:b:t:<code>`. Verse markup `scrapers/lib/bible-text.mjs` reads: `<span class='Isus'>`→woc, `<em>`→add, inline `word<sr>G..</sr>`→Strong's (KJV), interlinear `<i><wd>W</wd><sr>S</sr><mf>M</mf></i>` (astl) and `<i><wd>W</wd><sr>S</sr><en>gloss</en></i>` (enint)→runs with `strong`/`morph`/`gloss`. `<sr>`/`<mf>` strong+morph exist in KJV and the whole interlinear family, not just interlinears.
- **Red-letter theme** (`PresentationManager.wocStyleEnabled` + `wocColorHex`, theme-persisted, Bible profile only): the output verse box composes `LiveContent.mainRuns` and colors `kind == "woc"` runs; the verse-show path threads `runs:` from the selected `BibleVerse` (single-verse only; multi-verse blocks render plain). Editor row in Text tab. Populated by OSIS/USFM **and** the eBiblia scraper (`<span class='Isus'>`→woc, `<sr>`→strong, `<mf>`→morph, `<en>`→gloss).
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
- **Tests must build managers with `makeTestManager()`, never `PresentationManager()`.** The test host runs inside the REAL app bundle, so a manager on `UserDefaults.standard` reads and writes the operator's actual saved layouts, themes and settings — running the suite used to overwrite real data, and left every test depending on whatever the previous run happened to persist. `PresentationManager(defaults:)` takes the store; `makeTestManager()` hands it a throwaway suite. Pass the SAME `makeTestDefaults()` store to two managers only when the point is that a setting survives a relaunch (`screenDisconnectActionPersistsLikeItsSiblings`). Guarded by `TestIsolationTests`
- **Commits made with git plumbing SKIP the pre-commit hook.** `git commit` porcelain hangs in the sandbox, so commits go through `write-tree`/`commit-tree`/`update-ref` — which bypasses `scripts/hooks/pre-commit` and therefore the README i18n table it regenerates. CI's `i18n_coverage.py --check` then fails on a stale table. **Run `python3 scripts/i18n_coverage.py` before committing whenever you added a `String(localized:)`**, and fill the new keys in `Localizable.xcstrings`. The script now exits 1 when any key lacks an `en` entry — English is the base language every other one falls back to, so a gap there shows the raw key text (often Romanian) in EVERY locale. See "English is the base language" under Localization
- A hermetic manager starts from DEFAULTS, not from whatever is on disk — a test that needs a stored value must write it through the manager (or seed its store) first
- Run unit tests with `-only-testing:TopPresenterTests` — the UI test target launches the real app and needs Accessibility permissions (it fails/hangs headless)
- `TopPresenterTests/UISmokeTests.swift` is the UI driver (`docs/UI-DRIVER.md`), not a test of anything: it runs only when `TP_UI_DIR` is set
- A macOS permission dialog waiting for an answer stops the test host from launching ("The test runner hung before establishing connection"). One is raised by launching a differently signed build under `com.robyrew.TopPresenter`; never do that
- Test targets MUST carry `DEVELOPMENT_TEAM = FJHAUWNNBH` like the app target; without it the xctest bundle is ad-hoc signed and dlopen rejects it ("different Team IDs")
- If results look stale (old failures at shifted line numbers, missing new tests), `touch` the test file and rebuild — Xcode occasionally reuses a stale test bundle
- **`-only-testing` at the individual Swift Testing function level silently matches NOTHING and still reports `** TEST SUCCEEDED **`.** Filter at the SUITE level (`-only-testing:TopPresenterTests/PresentationManagerTests`) and confirm the run actually printed `Test case …` lines before believing a green result
- **`makeTestManager()` is headless, and that is load-bearing.** `PresentationManager` finds its output window through `NSApplication.shared.windows` — process-global — so every test manager used to drive the test host's REAL presentation window. When that window exists and is hidden, `presentContent` stages its apply 60 ms late, and any test asserting right after a show reads stale content. Tests that hide it (`hidePresentationWindow`, `hideOutputNow`, an `ask` disconnect) therefore changed the behaviour of every test running in PARALLEL with them, and `liveContentCarriesVerseRuns` failed about one run in five with nothing in its own body to explain it. The window source is injected now: `makeTestManager()` passes `{ [] }`, and the two tests that are genuinely about staging use `makeStagingTestManager()`, which owns its window. Guarded by `atestManagerIsHeadlessSoEveryShowAppliesImmediately`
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
  `isolated deinit` (AudioPlayerManager, VideoPlayerService, PresentationManager,
  PresentationCommandRouter).
- Bible importers are created FRESH per import (`makeBibleImporter`) — the XML parsers
  hold mutable state; never share importer instances.
- **Batch imports run on `BackgroundImportActor` (a PLAIN actor, a fresh `ModelContext` per import — never `@ModelActor`, see "Library work and the main thread")** with chunked per-book
  saves inside `autoreleasepool`; `ImportService.importBible` is nonisolated(nonsending)
  — call it with a context that BELONGS to the calling isolation, never across.

---

## Keyboard Shortcuts (do not change without updating `KeyboardShortcutsSheet.swift`)

| Shortcut | Action |
|----------|--------|
| `⌘K` | Quick search |
| `⌘B` | Black screen |
| `⌘F` | Freeze / Unfreeze |
| `Return` | Show the selection |
| `← →` | Navigate verses / slides |
| `Escape` | Clear output (hides window on built-in screen) |
| `⌘+Click` | Multi-select verses |
| `⌘Escape` | Hide the output at once |
| `⌘N` | New schedule (from any module) |
| `⌘T` | New tab |
| `⌘Y` | Presentation history |
| `⌘L` | Focus the module's search field |
| `⌘,` | Settings (in-app) |
| `⌘1–5` | Navigate to Bible / Songs / Media / Schedule / Custom Slides |
| `⌘I` | Import Bible |
| `⇧⌘I` | Import Songs |
| `⌘E` | Export Bible module |
| `⇧⌘E` | Batch Export |
| `⌘+` / `⌘-` / `⌘0` | Increase / Decrease / Reset font size |
| `⇧⌘P` | Start Presentation |
| `⇧⌘K` | Keyboard shortcuts reference |

---

## Localization

- All user-visible strings use `String(localized: "...", comment: "...")` — never raw string literals. This discipline IS followed: there are no raw `Text("literal")` calls with UI copy.
- Catalog: **`TopPresenter/Localizable.xcstrings`**, `sourceLanguage: en`, with `ro` and `es` registered in `knownRegions`. There is no `i18n/locales/` directory — earlier revisions of this document claimed one; it never existed.
- Alert strings in `AppState.showError` / `showSuccess` must be localized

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
  arrangement: `new`, `same`, `addsChords`, `other`. Title plus first line is not
  enough (in hymn books the title IS the first line) and one digest of the whole
  song is not either (a song that holds two arrangements equalled neither file, and
  each import of the same folder added them again).
- **`SongLibrary`** writes. On disk through Core Data over the same file
  (`StoredSongLibrary`), in memory through the `ModelContext` (`ModelSongLibrary`).
  Candidates come from `SongCatalog.lookalikes`.
- **`.replace` keeps the song's id**, and with it its place in sessions and history.
- `SongImportReport` has one entry per file: its songs, why it failed, or that it was
  not reached (Stop, a full disk). Files not reached stay pending in the sheet.

**Never fetch inside a loop that is also inserting.** A fetch must merge the
context's pending inserts before it can answer, so it slows down with every row the
loop has added. This was 4m48s for 5 000 songs, invisible at test scale.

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
  the zip reader; `SlideDeckSong` turns the slides of either into a song. Its rules
  are at the top of the file, with what they were written against.
- **`.json` is not a TopPresenter format**: the extensions are `.tpsong` and `.tpbible`.

### Scrapers (`scrapers/`)

`node scrapers/scrape.mjs <site>` and `<site>.user.js` are the same code: `lib/` has
no dependencies and nothing from Node, `sites/` has one reader per website, and
`build-userscripts.mjs` puts them together (`--check` compares; run it after every
change, `scrapers/test/userscripts.test.mjs` compares too).

- A reader says so when a page is not in the shape it knows. It does not save half
  of a song, or markup as words: an earlier one stored 436 bars as lyrics.
- `_completeness.json` says what the site has, what was read and what was not.
- `song-text.mjs` and `SongOutline.swift` follow the same rules for headings and
  orders. Change both.
- melodia.ro and worshiptogether.com turn programs away. Their userscripts save the
  song a person has open; the command stops at the site's refusal. Do not work around
  it.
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
* **`@Query` does not notice.** It re-runs when a SwiftData context saves, and a
  write on another coordinator posts nothing it listens to. The import therefore
  ends with a real SwiftData save (stamping `importDate`), or the Bible lands in
  the store and never appears in the sidebar until relaunch.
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
after every edit. **`songsGeneration` and `versesGeneration` are separate** —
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

**Song editor:** autosave is paused while `SongEditorSheet` is open, so
„Renunță" is `modelContext.rollback()`; the GOAT-snapshot rebuild is only the
fallback when something else saved mid-edit. „Gata" reports a failed save
instead of closing. "The original" is `song.activeVersion` (honours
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
them BACK before quarantining so the quarantined store keeps its WAL.

**Sessions** store `songID`; resolvers use id / indexed predicates — the panel
resolves every row on every render, and title keys used to fetch all songs.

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

### Handing the live output over (2026-12)

Rules that came out of the second audit; each one replaced a way the projector showed the wrong thing.

- **Every `show*` calls `releaseLiveState(for:)` first.** It lets go of what belongs to another kind of content: the Bible anchor (unless this show carries coordinates), `liveSongID`/`liveSongVersionID`, `liveCustomSlideID`, the live PDF (`clearDocument()`), and the live video (paused, then stopped after the transition unless a video is live again). A new `show…` that skips it brings back the stale-anchor, video-keeps-playing and PDF-pages-over-a-song defects.
- **A panel follows live only for ITS content.** Bible panel: `liveContent.contentType == .bible && bibleLiveAnchor != nil`. Songs panel: `pm.liveSongID == song.id` (and version). Custom Slides panel: `pm.liveCustomSlideID` is one of its slides. `liveContent.isLive` alone is never the test.
- **A settings change re-presents the anchor, never the browse selection** (`updateLiveOutput`), and only while a Bible passage is live.
- **The anchor names its module by id** (`BibleLiveAnchor.moduleID`, `BibleNavigator.module(id:)`); the abbreviation is the fallback for anchors without one. It also carries `block` (verses per step), kept apart from the range so a short last block does not shrink later steps. Backward steps clamp to the chapter's first verse before crossing.
- **Async presents check `presentGeneration`.** `presentCustomSlide(…)` resolves tokens, then drops the result if anything was shown or cleared meanwhile. Both the Custom Slides editor and its right panel present through it.
- **`refreshLiveSong(_:)`** re-shows the live slide after an edit to the live song (editor save, filmstrip section delete). Skipped while black or frozen.
- **`MediaPresenter.present` returns early while frozen** (audio excepted) and resets zoom/pan when the file differs from the live one.
- **Transpose and capo are per song** (`chordSetting(for: songKey)`), not one slot.
- **Auto-fit: the caller decides, the measurement matches the drawing.** `fittedVerseFontSize` no longer checks the global switch (callers pass through `style.autoFit`), and it takes `style.display(text)`, `weight` and `tracking`. Auto-fill and the "only N fit" warning measure with `resolvedStyle(for: .verseContent, in: "bible")`.
- **`chordsReplaceVerse`** also requires the chord box to exist (`isSectionRemoved`) and its display scope to match the slide.
- **⌘K verses belong to one module.** `SearchIndex.publishedVerseModuleID` lags `activeVerseModuleID` during a switch; `snapshot(verseModule:)` and `referenceVerses` return nothing for another module. Return searches synchronously when the results lag the query.

### Books, references and file formats (2026-12)

- **Identify a book by name**: `BibleBook.canonicalNumber` / `canonOrder` (switching translation, OT/NT/DC grouping, colours). The raw `bookNumber` is only the fallback.
- **Books outside the 66** have one numbering, `DeuterocanonicalBooks` (67+, testament "DC"); `OSISCanon.number(of:)` and `canonTestament(forBookNumber:)` go with it. OSIS, USFM, Unbound and Zefania all use them; never number by file position.
- **Reference parser**: candidates are filtered by `hasChapter` BEFORE any shortest-name tie-break; an exact curated abbreviation beats a name prefix; digit-led keys compare without spaces (`compact`); `normalize` turns I/II/III and first/second/third into digits. One-chapter books accept „Iuda 3".
- **OSIS**: milestone verses and chapters (sID/eID) are supported; a book ends only at the end of its `type="book"` div or at the next book.
- **USFM**: notes are stripped whole before any marker stripping; `\v` may start mid-line; unknown markers inside a verse keep their text; front/back matter codes are skipped.
- **Text song files** decode through `TextFileDecoding.decode` (BOMs, UTF-16, CP1250 before Latin-1) and split with `TextFileDecoding.lines` (CRLF-safe).
- **Sessions**: `SessionService.isMissing` / the song match are memoised per row until `.libraryDidChange`; there is no whole-library scan. A Bible item stores `moduleID` and falls back to its saved text when the passage cannot be resolved. `importSession(policy:)` returns an outcome; an edited session with the same id is a different content, not a duplicate.
- **Song editor**: `EditorAutosavePause` counts open editors; Cancel rolls the shared context back only when every pending change is this song's (`onlyThisSongIsUnsaved`), else rebuilds from the open snapshot.

### Sheets, jobs and the editor (2026-12-04)

- **`onKeyWindowNotification` does not deliver under a sheet** unless the caller passes `underSheet: true`. A menu command reaching the main window while the song editor or the import sheet was up switched module underneath it (tearing the editor down and undoing its edits) or rebuilt the sheet empty. A popover of the window still counts as the window.
- **The edited profile is resynced only when focus MOVES between main windows** (`MainControlView.lastProfileWindow`) and when the Theme Editor closes. Regaining key after an alert or a file panel leaves it alone.
- **One library job at a time, and it says so.** `LibraryTaskRunner` sets `busyNotice` when a job is asked for while another runs (the task strip raises the alert) and keeps `finishedNote` after a job until dismissed. `startImport` returns the run's serial, or nil when it did not start; the import sheet adopts only the summary with its own serial. Never add a start method that returns silently while busy.
- **Duplicate choices are read for every kind**: `importTheme(policy:)` (outcome in `lastThemeImportOutcome`), `importDeck(keepDuplicates:)`, `importSession(policy:)`. `.ask` is offered for no kind: nothing asks.
- **Lyric edits go through `SongLineEditing.merging`**, so a section's lines keep their translations (and their chords while inline chords are hidden). Never rebuild `section.lines` from bare text.
- **Settings that exist are read**: `startupSection` in `AppState.init`, `confirmBeforeDelete` in `DestructiveConfirmation` (also the Account toggle). A control nothing reads is removed, not kept.
- **A Bible file's language**: `BibleLanguageDetection.normalize` folds declared codes into the app's own; an undeclared one is inferred from the book names (`BibleBookLocalization.language(ofBookNames:)`) before the duplicate check.

### Media, freeze, displays and progress (2026-12-04, pass 4)

- **`MediaPresenter.present` returns whether it presented.** A file that cannot be opened (moved, deleted, bookmark gone) returns false and the caller calls `MediaPresenter.reportUnavailable`. `MediaItemResolver` resolves a media row whose file cannot be opened to `.missing`, so a session shows it as missing before the service, not at the click.
- **A freeze snapshots everything the output draws**: `snapshotForFreeze` also fills `frozenCustomStyles` and `frozenChordRowStyle`. The output reads custom boxes through `pm.outputCustomStyle(_:)` and the chord row through `outputChordRowStyle()`. A new styled element on the output needs a frozen copy and an `output*` accessor, or theme edits leak onto a frozen screen.
- **A lost display is remembered** in `parkedTarget` (the lost index and where the output went). `.goBlack` on disconnect blanks and HIDES the output window (it used to stay, full screen, on the operator's display). When the parked display comes back, `.ask` raises the `.connected` prompt and the other two policies move the output back. Written from the code; not tried with a projector.
- **Task progress is weighted**: `LibraryTaskProgress.startItem(_:weight:)` — a group of N files is one item of weight N, and starting an item closes the open one. Pass the group's file count; an unweighted group made the bar jump.
- **Media thumbnails are built off the main thread** by `MediaThumbnailFactory` (ImageIO downsample to 640 px, JPEG or PNG) through the item's bookmark, with one save after all land. Never decode a full image on main to make a thumbnail.
- **`PDFPageRenderer` keeps the live document open** between page turns (one cached `PDFDocument` behind a lock) instead of reopening the file per page.
- **Chord rows are laid out by `ChordChartText.placedChords`**: a chord sits at its syllable or just after the previous chord, whichever is further right. `fitScale` measures the same placement.

### What the pre-release review changed (2026-12-05, pass 5)

A review of everything changed since `v1.0.1-beta.1` found that passes 2 to 4 had introduced regressions of their own. The rules that came out of it:

- **`refreshLiveSong` finds the live slide by its text, then by its label, then by position.** Position first put another section on the projector when an edit added a slide before the live one. While black it replaces the text underneath (`showSongVerse(…, underBlack: true)`): no window shown, no history entry, black kept.
- **A panel's Hide follows the output, not "this item is live".** `isLive` in a preview panel means the selected item is the live one; a Hide button gated on it could not clear another song.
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
- **`OpenFileRouter` posts `.importFiles` only when a main window is key with no sheet over it**; otherwise the files wait for the next `didBecomeKey`.
- **⌘L has one target per module**: `LibrarySearchField(answersFocusCommand:)` (false for the Schedule composer), nothing while ⌘K is open (`\.isQuickSearchOpen`), and in Bible it opens ⌘K.
- **A setting that starts being read needs its old stored values dealt with.** `confirmBeforeDelete` was written and ignored through 1.0.1-beta.1; `DeleteConfirmationSetting.dropValuesFromBuildsThatIgnoredIt` removes those values once so an update does not silently turn delete confirmations off.
- **A `String(localized:)` key is one line with single spaces.** A multi-line literal keeps the indentation of its joined lines in the key, which then matches no catalog entry (the store-recovery alerts showed raw Romanian in every language).
- **The Keyboard Shortcuts sheet uses the menu item's own key** for every row that is also a menu item.
- **`UpdateController.install(versionString:channel:)`** allows the item's own channel for that one check and treats the running build's own item as an update (reinstall). Sparkle's installer refuses a LOWER build number after downloading it, so `VersionsView` opens the release page for older versions. Not tried against the live feed.
- **`PDFPageRenderer`** holds its lock through drawing, keeps two documents (live and preview) keyed by path and modification date, and renders thumbnails on a document of their own.
- **`PresentationManager.holdScope(of:)`** opens a bookmark's security scope once per file.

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
- **`.handlesExternalEvents(preferring: ["*"], allowing: ["*"])` on the main window's
  content** stays: without it every file opened from Finder made a new, empty main
  window and the file went nowhere. `OpenFileRouter` hands buffered files over 200 ms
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
| Library UI the OPERATOR reads — book lists, grids, chapter headers, ⌘K rows, history, schedule labels, window titles | `book.displayName` | the **app's** |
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

## What NOT To Do

- Do not add `@AppStorage` or `@State` for presentation display settings — use `PresentationManager` + `UserDefaults` `didSet`
- Do not use `dismissWindow` — window visibility is managed by `orderOut`/`orderFront` directly
- Do not make the presentation output window opaque
- Do not create release tags by hand for pre-releases: CI tags `v<ver>-beta.N` from a push to the `beta` branch. There is no alpha and no rolling tag
- Do not use `@EnvironmentObject` — use `@Environment` with `@Observable`. The one exception is Sparkle's `UpdateController`, an `ObservableObject` by necessity
- Do not add `NSPersistentContainer` or new Core Data code. Core Data is used in exactly two places, both over the SwiftData store: `SwiftDataModelBridge` (column fetches) and `BibleBulkWriter` (bulk Bible writes)
- Do not hardcode screen indices — always use `NSScreen.screens` dynamically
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
