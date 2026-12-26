<p align="center">
  <img src="docs/icon.png" width="128" alt="TopPresenter">
</p>

<h1 align="center">TopPresenter</h1>

<p align="center">
  Bible and worship presentation for macOS.<br>
  Native SwiftUI. No Electron, no subscription, no cloud account.
</p>

<p align="center">
  <a href="https://github.com/RobyRew/TopPresenter/releases/latest"><img src="https://img.shields.io/github/v/release/RobyRew/TopPresenter?include_prereleases&label=download&color=007AFF" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-15.7+-555" alt="macOS 15.7+">
  <img src="https://img.shields.io/badge/license-Apache%202.0-555" alt="Apache 2.0">
</p>

<p align="center">
  <img src="docs/screenshots/bible.png" width="900" alt="The Bible page: the chapter with its slides drawn in the text, and beside it what people see and what comes next">
</p>

---

## What it does

Put scripture, lyrics, images, video and PDF slides on a projector. The window has the same three parts on every page: where you are, what is there, and the output column with **what people see** (red) and **what comes next** (blue).

- **Read and project any Bible.** 70 translations available as a free download, in 17 languages, or bring your own from OSIS, Zefania, MySword, USFM and Unbound. Modules that carry them show Strong's numbers in the reader and an interlinear grid on the output.
- **Sing from a real song library.** Several versions of a song, inline chords, live transpose, bilingual lines, a row with the parts of the song under keys (1, 2, C, P), and imports from OpenSong, OpenLyrics, ChordPro, plain text and PowerPoint.
- **Look around while something is on the screen.** Opening another song or chapter changes nothing people see. A click on a slide makes it next, the space bar shows it.
- **Design the look once.** A look covers Bible, songs, presentations and media at once and travels between machines as a single file.
- **Large libraries in the background.** Importing seventy Bibles or deleting them runs beside your work, with progress and a Stop button.

## Install

Download the latest `.dmg` from [**Releases**](https://github.com/RobyRew/TopPresenter/releases/latest), drag it to Applications, and open it. The app updates itself from then on.

Then get the content:

| | |
|---|---|
| [**Bible Library**](https://github.com/RobyRew/TopPresenter/releases/tag/bibles-1) | 70 translations, 17 languages, 1.7M verses |
| [**Looks**](https://github.com/RobyRew/TopPresenter/releases/tag/themes-1) | 21 looks — photo, motion and plain-colour backgrounds |

Unzip, then **File ▸ Import** (`⌘I`) → choose the folder. Subfolders are scanned, and nothing is added until you confirm.

---

## The look editor

<p align="center">
  <img src="docs/screenshots/theme-editor.png" width="820" alt="The look editor: the list of boxes, the slide with boxes that can be dragged, and their settings">
</p>

The editor has a window of its own, so a service can go on beside it. Every box on screen is yours to place, style and stack. Boxes are **fixed** — text flows inside them, so a long verse never shoves your reference off the slide.

<details>
<summary><b>What you can put in a box, and how it can look</b></summary>

<br>

**Sources** — a box can show the live lyric or verse, the title, the reference, the translation name, the section label, a slide counter (`2 / 7`), a clock, a date, or static text you type once (church name, CCLI number, "Amin.").

**Styling** — font, size up to 200pt, weight, colour, alignment, vertical alignment, opacity, line spacing, letter spacing, UPPERCASE/lowercase, padding, shadow colour and radius, and auto-fit. Set it globally, or override it per box.

**Scope** — show a box on every slide, only the first, or only the last. Songs add *chorus* and *verses* as scopes, so a song title on slide one and "Amin." on the last is two clicks.

**Media boxes** — images, animated GIFs or looping video as overlays, with opacity, corner radius, edge feather and fit/fill.

**Chords** — a song-only box that renders chords above the lyrics, each aligned over its syllable, with typography independent of the lyric text. Transpose and capo are live and display-only: your saved chords are never touched.

**Transitions** — three phases (in, between slides, out), 14 effects, per-phase durations, per-box overrides with stagger.

Undo and redo cover every layout change, grouped per gesture.

</details>

<details>
<summary><b>One look, four kinds of slides</b></summary>

<br>

Bible, songs, presentations and media each keep their own boxes, styles, background and transitions. The screen always takes those of what it shows, so going from a verse to a song changes how it looks without you touching anything. One kind can take the boxes of another, or a look of its own.

A changed look reaches the screen with the next slide, or at once with **Update the screen**.

</details>

---

## Import

<p align="center">
  <img src="docs/screenshots/import.png" width="760" alt="The import sheet: a drop zone, the six kinds of content it accepts, and buttons to browse">
</p>

One screen for everything. Drop a file, a folder, a folder of folders, or a mix of types — it tells you what it found before it imports anything, and lists what it skipped with the reason.

<details>
<summary><b>Every format it reads</b></summary>

<br>

| | Formats |
|---|---|
| **Bible** | TopPresenter Bible (`.tpbible`) · OSIS XML · Zefania XML · MySword SQLite · USFM (file or folder) · Unbound Bible |
| **Songs** | TopPresenter Song (`.tpsong`, `.tpsongcollection`) · OpenSong XML · OpenLyrics XML · ChordPro (`.cho`, `.crd`, `.chordpro`) · Plain text · PowerPoint (`.pptx`, `.ppt`) |
| **Media** | Images (jpg, png, gif, heic, tiff, bmp, webp, svg) · Audio (mp3, wav, aac, m4a, flac, ogg, opus, aiff) · Video (mp4, mov, m4v, avi, mpg) · **PDF** |
| **Documents** | Looks (`.tptheme`) · Services (`.tpschedule`) · Presentations (`.tpslides`) |

Everything TopPresenter writes, it can read back without losing a field — including the parts most formats drop: red-letter words of Christ, section headings, footnotes, cross-references, Strong's numbers, poetry indentation, song versions, chord positions and bilingual lines.

</details>

<details>
<summary><b>Duplicates, and what happens on a second import</b></summary>

<br>

Importing the same file twice is a no-op. Every kind of content is matched on identity *and* on a fingerprint of its contents, because "you already have this exact file" and "you have something else with the same name" deserve different answers.

- **Identical** → skipped silently, and counted in the summary.
- **Same name, different content** → the import sheet says *how* they differ ("same abbreviation, 31,102 vs 31,086 verses"), and you choose there what happens to such files.
- **Bibles** can be merged, which fills in only the chapters you are missing.
- **Songs** can be added as a new version of the song you already have.
- **Duplicates inside one drop** are caught too: two copies of the same file under different names, and only the first is ticked.

</details>

<details>
<summary><b>How large imports and deletions run</b></summary>

<br>

They run on a background actor with their own database context, and report into a strip at the bottom of the window with elapsed time, an estimate and a Stop button. The import sheet can be closed meanwhile; the job carries on.

Bulk deletes run as SQL rather than by loading every row into memory first; for one Bible that took 0.17 s where it had taken 7.97 s.

</details>

---

## Presenting

The output window is transparent and borderless, opens on the display you choose in the **Room** menu, and shows nothing at all when idle: no logo, no placeholder.

The column on the right is the same on every page. Above, the slide people see; below it the next one, which is simply what follows (the next slide of the song, the next verses, the next item of the service) until you choose another. A corrected word or a changed look waits for the next slide too. A button at the end of the toolbar closes the column; the same buttons are then at the foot of the page.

**Where the slides lie** is the operator's choice: on top of everything, just under PowerPoint (whoever speaks starts their own slides, and yours are back with the last one), among other windows, behind all of them, or in a window for a video call.

**The menu bar of macOS** has the output too: show, back, black, hide text, freeze and the position, while another program is in front.

<details>
<summary><b>Controls and shortcuts</b></summary>

<br>

| Key | |
|---|---|
| `Space` `→` `Return` `Page Down` | Show what is next |
| `←` `Page Up` | Back |
| `B` or `⌘B` | Black |
| `H` or `Escape` | Hide the text, keep the background (in a field, `Escape` empties it) |
| `F` or `⌘F` | Freeze: people keep seeing what they see |
| `⌘⎋` | Take the output off the display |
| `1`–`9` `C` `P` `G` | The part of a song: make it next |
| `⌘→` | Skip the next slide, or return to what follows |
| `⌘K` | Search: `Return` makes it next, `⌘Return` shows it, `⌥Return` adds it to the service, `⌘O` opens it |
| `⌘1`–`⌘5` | Bible · Songs · Media · Services · Presentations |
| `⌥←` `⌥→` / `⌥↑` `⌥↓` | Chapter / book |
| `⌘+` `⌘−` `⌘0` | Size of the slides on the page; on the Bible page, of the letters |
| `⌥⌘+` `⌥⌘−` `⌥⌘0` | Size of the text on the screen |
| `⌘N` | New service |
| `⌘T` | New tab |
| `⌘Y` | History |
| `⇧⌘K` | All shortcuts |

**A single display?** The output does not cover the app unless you choose that display in the Room menu.

## Screens, stream, cameras and sound

- **Several screens.** The words in the hall, words with chords for the band, a film in the foyer: each screen follows the service with a look of its own, or shows something else.
- **Layers and scenes.** A logo, a clock, a text or a camera lies over every slide. A scene switches several of them with one click.
- **Live.** One picture, wide and upright, sent to several platforms at once and recorded; the state, speed and viewers of each; the chat of YouTube and Twitch beside it, with answers and questions to the viewers.
- **Small windows.** The hall, a screen or each picture of the stream can float over other programs, as large as you like.
- **Cameras** on USB, on a capture card or in the network, with turning, zoom, focus, colours and saved places, where the camera lets a program do it.
- **Sound** of the stream: a line for each input, which opens to equalizer, compressor, gate, loudness and limiter.

</details>

<details>
<summary><b>Tabs, history and search</b></summary>

<br>

**Tabs** (`⌘T`): each tab has its own page, translation and selection, and is titled by what it holds (*Bible - (RO) EDC100 - Ioan 3:16*). There is one output for all of them.

**History** (`⌘Y`): what people actually saw, by day, by song, by passage and by service, with how many times. Verses are noted after a few seconds on the screen, so stepping through does not fill it. It has a database of its own, with export to CSV and JSON.

**Search** (`⌘K`): songs by title or by any words in them, verses, presentations, media and services. `John 3:16` or `Gen 1:1-3` leads straight to the passage. The library is in Spotlight too.

</details>

---

## Songs

<p align="center">
  <img src="docs/screenshots/songs.png" width="880" alt="The songs page: the list, the parts of the song, and its slides as they will be on the screen">
</p>

Sections are cut into slides by the number of lines you set, and every slide is drawn with the look it will have on the screen.

<details>
<summary><b>Versions, chords and the editor</b></summary>

<br>

A song is a group of renditions, not a single text. Each version carries its own title, authors, language, key, capo, tempo, copyright, CCLI number, songbook, style, themes and notes — inheriting the original's values until you decide otherwise.

The editor has a window of its own, with what is known about the song on the left and its words on the right: a strip of its slides above the section cards, which you can reorder, duplicate and mark `×N`. The order they are sung in is a list of its own. Nothing is stored before Done. There is a **Verified** flag for songs you have checked, a filter for it, and a change log per song.

Slides split at whatever line count you set, with repeat markers (`/: :/`, `‖: :‖`, `(×2)`, *bis*) drawn the way the look says.

A list or cards, an indexed search, order by title, artist, songbook, language or recency, and filters for collection, language, media and verified songs.

</details>

<details>
<summary><b>Getting songs in</b></summary>

<br>

Point it at a folder of thousands of files and it will work through them with progress and duplicate handling. For building a library from the web there is a command and five userscripts, made from the same code:

| Site | Command | Userscript |
|---|---|---|
| ebiblia.ro — whole Bible translations | everything, or `--ids vdc` | [`ebiblia.user.js`](scrapers/ebiblia.user.js) |
| resursecrestine.ro — lyrics and chord charts | everything, or `--section acorduri` | [`resursecrestine.user.js`](scrapers/resursecrestine.user.js) |
| cantaricrestine.ro — through its public API | everything, or `--book ca,cn` | [`cantaricrestine.user.js`](scrapers/cantaricrestine.user.js) |
| melodia.ro | the site turns programs away | [`melodia.user.js`](scrapers/melodia.user.js), the open song |
| worshiptogether.com (EN / ES / PT) | the site turns programs away | [`worshiptogether.user.js`](scrapers/worshiptogether.user.js), the open song |

```bash
node scrapers/scrape.mjs resursecrestine --out ~/Songs
```

A second run writes only what is new or has changed; `--new` goes on where a stopped one was. Each run ends with `_completeness.json`: how many the site says it has, how many were read, and which were not. The userscripts run in Tampermonkey or Violentmonkey on Chrome, Firefox and Safari, and save into a folder you pick (Chrome, Edge) or a ZIP.

> Respect each translation's and each song's copyright — export for personal and congregational use.

</details>

---

## Everything else

<details>
<summary><b>Media, presentations and services</b></summary>

<br>

**Media** is referenced where it lives, never copied into a library folder, so nothing is twice on the disk. Photos, video and sound are on one page, with thumbnails, a player with speed, position and looping, and *Reveal in Finder*.

**Presentations** hold your own slides and PDFs, a page at a time. Own slides are free text with places that fill themselves in: a verse, a song, the date, a countdown, or a value from the network, which falls back to the last one it had. PowerPoint files are read by the app itself, without PowerPoint: shown as they are, made into slides of your own, or into a song. A Keynote file is exported as PDF first.

**Services** are a running order of songs, passages, files, texts and black. Showing the first slide starts the service, the next one follows by itself, and an item added in the middle finds its place.

</details>

<details>
<summary><b>Languages, files and updates</b></summary>

<br>

Contributions welcome — see below.

<!-- i18n-coverage:start -->

**1796 translatable strings.** Regenerated on every commit — do not edit by hand.

| | Language | Progress | Done |
|---|---|---|---|
| 🇬🇧 | **English** (`en`) | `████████████████████████` 100% | ✅ |
| 🇷🇴 | **Română** (`ro`) | `████████████████████████` 100% | ✅ |
| 🇪🇸 | **Español** (`es`) | `████████████████████████` 100% | ✅ |
| 🇫🇷 | **Français** (`fr`) | `████████████████████████` 100% | ✅ |
| 🇩🇪 | **Deutsch** (`de`) | `████████████████████████` 100% | ✅ |
| 🇷🇺 | **Русский** (`ru`) | `████████████████████████` 100% | ✅ |

<!-- i18n-coverage:end -->

Six document types are registered with macOS, each with its own Finder icon and openable by double-click: `.tpbible` `.tpsong` `.tpsongcollection` `.tpslides` `.tpschedule` `.tptheme`. They are all JSON underneath, so you can read, diff and edit them with ordinary tools.

The app updates itself. Settings ▸ Updates has a **Stable / Beta** channel switch: Stable receives only numbered releases; Beta also receives the `-beta.N` builds that precede them. The choice is remembered.

</details>

<details>
<summary><b>Roadmap</b></summary>

<br>

[`docs/MASTER-PLAN.md`](docs/MASTER-PLAN.md) has the whole plan, in this order:

- PowerPoint: movement and transitions, films and sound inside a file, charts
- One editor for looks and scenes
- Remote control from a phone or tablet

</details>

---

## Contributing

### Releases

Three paths, one workflow (`.github/workflows/build-and-release.yml`):

| Push… | Produces |
|---|---|
| to `main`, or a PR | a build and the unit tests. Nothing is published. |
| to `beta` | **`v<version>-beta.N`** — the next N for the project's version — as a GitHub pre-release with its own assets, offered to the Beta channel |
| a tag `v<version>` | the **stable release** for that version, offered to everyone. The tag must equal `MARKETING_VERSION` in the project or the build fails |

`<version>` is `MARKETING_VERSION` in the Xcode project. After a stable release, bump it (`1.0.0` → `1.0.1`) on `main`; from then on `beta` produces `1.0.1-beta.1`, `1.0.1-beta.2`, … until `v1.0.1` is tagged. Every release keeps its own download URL forever — the update feed never points at a file that has been replaced.

<details>
<summary><b>Building from source</b></summary>

<br>

```bash
git clone https://github.com/RobyRew/TopPresenter.git
cd TopPresenter
open TopPresenter.xcodeproj
```

Select the **TopPresenter** scheme and run (`⌘R`). Requires macOS 15.7+ and Xcode 26.3+.

```bash
xcodebuild -scheme TopPresenter -destination 'platform=macOS' test -only-testing:TopPresenterTests
```

Design decisions and the rules that are easy to break live in [`AGENTS.md`](AGENTS.md), the design language in [`docs/DESIGN.md`](docs/DESIGN.md).

</details>

<details>
<summary><b>Translating</b></summary>

<br>

Strings live in `TopPresenter/Localizable.xcstrings`, editable in Xcode's String Catalog editor. English is the base language: a key with no English entry falls through to the raw key text for *everyone*, so fill that in first.

```bash
python3 scripts/i18n_coverage.py          # regenerate the coverage table
python3 scripts/i18n_coverage.py --check  # fails if the table is stale
```

</details>

<details>
<summary><b>Project layout</b></summary>

<br>

```
TopPresenter/
├── Core/          PresentationManager (what is on the screen, looks, transitions),
│   │              commands, Spotlight, history, updates
│   ├── Output/    what is next (`Cues`), cutting verses and songs into slides
│   └── Search/    the song catalogue and the index behind ⌘K
├── Models/        BibleModule, Song, MediaItem, ServiceSchedule, PresentationSlide
├── Services/
│   ├── Import/    the format catalog, scanner, duplicate resolver, coordinator,
│   │              and one importer per format
│   ├── Export/    the native formats and their naming
│   ├── Library/   background delete, export and progress
│   ├── Media/     import, presenting, PDF rendering
│   └── Sessions/  the running order of a service
├── Views/
│   ├── Main/      window, sidebar, toolbar, tabs, the list for large libraries
│   ├── Design/    colours, measures, buttons, cards, sheets
│   ├── Output/    the output column, the bar in its place, small windows
│   ├── MenuBar/   the output in the menu bar of macOS
│   ├── Studio/    screens, stream, cameras, sound
│   ├── Presentation/  the output window, the look editor, text and media boxes
│   └── …          one folder per page
└── scripts/       theme pack builder, background generator, i18n coverage
```

</details>

---

<p align="center">
  <sub>Apache 2.0 — see <a href="LICENSE">LICENSE</a> and <a href="NOTICE">NOTICE</a>.</sub>
</p>
