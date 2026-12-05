# Audit log

What each audit pass found and what was changed for it. One line per finding; the
detail is in the commit that carries the change. "Changed" means code was written for
the finding and the unit suite ran after it. It is not a statement that the behaviour
was checked by hand in the running app, on a projector, or on a library of real size.

States: **changed**, **partly changed** (with what is left), **open**, **not a defect**.

## Pass 1 — 2026-11-29 (commits 71997c3, 650e304)

Saving, editing, the search index, import and export at 40 000 songs and 70 Bibles.
About ninety findings in eight areas; the commit messages list the changes by cause.
Left open from that pass:

| Finding | State |
|---|---|
| Live output keeps the pre-edit text after a live song is edited | changed in pass 2 (`refreshLiveSong`) |
| Spotlight sees a song edit only at the next full rebuild | changed in pass 2 (`SpotlightIndexer.update`) |
| A Bible import cannot be stopped in the middle of a file | open |
| Version and section `_extensions` are dropped on song import | open: needs two new model fields |
| Folder tags are lost on batch import | open |
| Bible content panel re-sorts on every render | changed in pass 4 (uses the cached order) |
| Per-module toolbar is rebuilt on every module switch | kept on purpose |

## Pass 2 — 2026-11-30 (commit d3d8fda, completed in passes 3 and 4)

Ten areas the first pass did not cover. 117 findings; high and critical ones were
re-checked by a second reader, which refuted one. 98 changed, 13 partly, 5 open.

### Projector output engine

| Id | Severity | Finding | State |
|---|---|---|---|
| PE1 | high | Bible live anchor outlives the Bible slide: Bible-panel arrows, a verse-strip click or a font change replace a live song or slide with a Bible passage | changed |
| PE2 | high | A live video keeps playing (audible, looping by default) after any other content replaces it | changed |
| PE3 | high | Theme import overwrites an unrelated theme that only shares its name, and a same-id re-import loses all its media | changed |
| PE4 | medium | PDF live state is never cleared: after a song or verse replaces a PDF, the Media arrows put PDF pages back over the live content | changed |
| PE5 | medium | Disconnect actions park a full-screen top-level output (black or live) on the operator's only display, and it stays there after the projector returns | partly changed: black on disconnect hides the output instead of covering the operator display, and the output returns to the display when it reconnects; not tried on a real projector |
| PE6 | medium | Default 'ask' mode: when the same projector reconnects, the parked output is neither re-shown nor prompted for | partly changed: a returning display raises the prompt (ask) or takes the output back (automatic modes); not tried on a real projector |
| PE7 | medium | Transpose and capo are one global slot applied to the live chord chart, whatever song they were set for | changed |
| PE8 | medium | Auto-fit sizes text it never measured correctly: per-box 'Pornit' is ignored, and caps, bold or letter-spacing overflow and get truncated | partly changed: see SL2 and SL3 |
| PE9 | medium | The live anchor names the translation by abbreviation, so stepping or re-presenting can switch to another Bible's text | changed |
| PE10 | low | Live verse stepping skips the first verses of a chapter going backward, and shrinks the block size at a chapter's end | changed |
| PE11 | low | Security-scoped access is opened on every bookmark resolution and never closed (sandbox resource leak) | open |
| PE12 | low | Every PDF page turn re-opens the document and rasterises a 2400-px page on the main actor | partly changed: the live PDF stays open between page turns; the page is still rasterised on the main thread |

### Slide layout and theme editor

| Id | Severity | Finding | State |
|---|---|---|---|
| SL1 | high | Deleting or slide-scoping the Acorduri box removes the lyrics of every song that has chords | changed |
| SL2 | high | Per-box Auto-fit 'Pornit' stops text from shrinking at all while the global auto-fit toggle is off (the default) | changed |
| SL3 | high | Auto-fit measures regular-weight text with no letter spacing and no transform, so bold, MAJUSCULE or letter-spaced verses are cut off | changed |
| SL4 | high | Background and media-box videos and GIFs keep playing the old file after the file changes | changed |
| SL5 | medium | Theme hover preview replaces the real look, so 'Actualizează din aspectul curent' saves the previewed theme instead of your edits | changed |
| SL6 | medium | The second 'Format:' picker on date/time boxes wipes the configured time zone | changed |
| SL7 | medium | Remote slide tokens are fetched one at a time, so each unreachable url/rss token adds a 6 s wait before the slide shows | changed |
| SL8 | medium | The chord chart draws chords on top of each other on chord-only lines and past the end of a lyric | changed |
| SL9 | medium | The interlinear grid never shrinks to its box and runs off the screen on long verses | changed |
| SL10 | medium | Freeze leaves custom text boxes and chord letters live, so global text edits change them on the projector | changed |
| SL11 | medium | Closing the Theme Editor leaves its last-selected presenter active, so the module's controls act on the wrong presenter | changed |
| SL12 | low | Right-to-left Bibles: the interlinear grid lays Hebrew/Arabic words out left to right, so the verse reads backwards | open |

### Main window and right panels

| Id | Severity | Finding | State |
|---|---|---|---|
| MW1 | critical | Bible panel puts Bible content back on screen over a live song, media item or slide when font, theme or verse-box settings change | changed |
| MW2 | high | Stale bibleLiveAnchor: ←/→ and verse-strip taps in the Bible panel put Bible verses on screen over a live song | changed |
| MW3 | high | Songs panel: browsing slides puts them live whenever anything is live, not only when this song is | changed |
| MW4 | high | Custom Slides panel Show/Return projects raw {{…}} templates instead of resolved content | changed |
| MW5 | high | Schedule panel resolves every running-order row on every render, and a missing song triggers a whole-library scan per row | changed |
| MW6 | medium | Clicking a running-order row before the session starts first presents item 1, and its video or audio keeps playing | changed |
| MW7 | medium | Custom Slides panel tracks the slide by position: wrong slide after delete, new or filter, slide 1 when nothing is selected, and Return hides instead of advancing | partly changed: tracked by id, resolves templates, follows a live deck; still steps slides the editor's filter hides |
| MW8 | medium | Toolbar song-collection picker does not filter the list, deselects the song, and 'All Collections' does nothing | changed |
| MW9 | medium | Auto-fill and the 'only N fit' warning measure with the global font settings and ignore the verse box's own size, including the panel's 'Mărime text' slider | changed |
| MW10 | medium | 'Toate setările de proiecție…' and 'Mai multe setări…' buttons do nothing (openSettings with no Settings scene) | changed |
| MW11 | medium | Force Touch 'Ecran Negru' / 'Îngheață' on Clear are undone by the same click's clearOutput() | changed |
| MW12 | low | While a live Bible passage is stepped, the reference row and verse strip keep showing the browse selection, not what is live or next | changed |

### Song file formats

| Id | Severity | Finding | State |
|---|---|---|---|
| SF1 | high | PPTX import flattens each text box to one line and splits words at run boundaries | changed |
| SF2 | high | .ppt import puts all placeholder text, plus master and notes text, into one section | open |
| SF3 | high | OpenLyrics: a later <lines> block overwrites earlier ones, v1a/v1b merge, and chords shift by the indentation | changed |
| SF4 | high | OpenSong presentation order drops second choruses/bridges and every custom-tag section | changed |
| SF5 | high | ChordPro files with CRLF line endings import one line per section | changed |
| SF6 | medium | Folder scan silently stops picking up extensionless OpenSong files after 20 000 | changed |
| SF7 | medium | Section labels number repeats of the same section as if they were different sections | changed |
| SF8 | medium | PPTX songs take their title from docProps dc:title (often a stale template title, and entities are not decoded) | changed |
| SF9 | medium | ChordPro and plain-text decoding garble Romanian ANSI, UTF-8-with-BOM and UTF-16 files | changed |
| SF10 | medium | ChordPro: {chorus} repeats are dropped, and tab/grid blocks and # comments are imported as lyrics | changed |
| SF11 | medium | OpenSong multi-verse lines and break markers are imported as literal text | changed |
| SF12 | low | Plain-text stanzas separated by whitespace-only lines are merged into one section | changed |

### Media

| Id | Severity | Finding | State |
|---|---|---|---|
| ME1 | high | Live video keeps playing (looping, with sound) after other content replaces it | changed |
| ME2 | high | After a song or verse replaces a live PDF, the Media tab still treats the PDF as live, and ←/→ push its pages over the song | changed |
| ME3 | high | Presenting a video while the output is frozen plays it anyway and breaks the freeze | changed |
| ME4 | medium | An audio file that fails to load restarts the previous track, and the Speed control never applies | changed |
| ME5 | medium | Media zoom/pan is never reset on a new present and survives relaunch; zooming out leaves the image shifted off-screen | changed |
| ME6 | medium | Missing or unplayable media fails silently; in a session the runner advances while the old item stays on screen | changed |
| ME7 | medium | PDFs in a session show only page 1 (→ skips to the next item), and every page turn re-opens and renders the PDF on the main thread | partly changed: PDF pages step in sessions and the document stays open; each page is still rasterised on the main thread |
| ME8 | medium | Import thumbnails are decoded on the main thread at full resolution, stretched to 16:10 and stored as uncompressed TIFF | changed |
| ME9 | medium | MediaItem.resolvedURL resolves a security-scoped bookmark on every read, and views read it per tile and several times per render | changed |
| ME10 | medium | 'Use as background' on a library video or GIF releases file access before the output opens it, so the background stays empty until relaunch | changed |
| ME11 | medium | Auditioning an audio file in the Media tab keeps playing after that file is presented, so two copies play | changed |
| ME12 | low | The duplicate check misses moved files, and the Layout Editor's 'also import to library' skips it entirely | partly changed: the Layout Editor import goes through MediaImportService; a moved file is still not recognised as a duplicate |

### Bible view and references

| Id | Severity | Finding | State |
|---|---|---|---|
| BV1 | high | Verse list swallows ←/→ and Return, so live stepping stops after any verse click | changed |
| BV2 | high | Live anchor identifies the translation only by abbreviation, which can be empty, shared, or belong to a deleted module | changed |
| BV3 | high | 'Phil 4:13' and 'Fil 4:13' resolve to Philemon or to nothing, because the shortest-name tie-break ignores the chapter | changed |
| BV4 | high | Switching translation maps the passage by raw book and chapter numbers: wrong book for OSIS modules, wrong psalm across versifications | partly changed: books matched by name; no psalm renumbering between versifications |
| BV5 | medium | Roman-numeral references open the wrong book ('II Timothy 3:16' → 1 Timothy, 'I John 4:8' → John) | changed |
| BV6 | medium | Common abbreviations never resolve: '1 Jn', '1 In', '1 Kgs', 'Jn', 'Mk', 'Lk' | changed |
| BV7 | medium | Parser rejects valid references: comma and dot separators, en-dash and cross-chapter ranges, one-chapter books, partial modules | changed |
| BV8 | medium | Backward paging skips the chapter's first verses and lands on pages never shown (auto-fill and live anchor) | changed |
| BV9 | low | Presenting a range from the verse list leaves the heading, footnote and cross-ref boxes empty, and 'Show on Screen' ignores the range | changed |
| BV10 | low | Deleting a Bible module silently does nothing while any library job runs | changed |
| BV11 | low | Derived book abbreviations collide (Phil/Phil, Fili/Fili, Iere/Iere), and the chapters header uses the file's raw name | partly changed: the chapters header uses the display name; derived abbreviations can still collide (Phil/Phil) |
| BV12 | low | Cross-reference chips do nothing for OSIS and MySword targets, and match books by unordered prefix | changed |

### Commands, ⌘K and settings

| Id | Severity | Finding | State |
|---|---|---|---|
| CS1 | high | ⌘K Enter / ⌘Enter act on stale results while the search for the latest keystrokes is still pending | changed |
| CS2 | high | ⌘K projects verse text from the previously indexed translation, labelled with the newly selected translation | changed |
| CS3 | medium | The edited presenter profile (activeProfileKey) goes stale after the Theme Editor or a tab switch, so the right bar edits another profile | changed |
| CS4 | medium | Dropped or Finder-opened files are discarded unless the receiving window is the key window at that moment | partly changed: drops go to the receiving window, opened files wait for a key window |
| CS5 | medium | Reference rows ignore the reference's extent: Enter on a range opens one verse, and book or chapter rows put the whole chapter on one slide | changed |
| CS6 | medium | Several Settings and Account controls are saved but never read | partly changed: start section and confirm-before-delete are read now, the export and auto-select controls are removed; the Account name, church and default-language fields are still read by nothing |
| CS7 | low | ⌘N New Schedule and ⌘L Focus Search do nothing in most contexts | changed |
| CS8 | low | The Advanced delete-alls do nothing while a library job runs, yet the Bible one still deletes every verse cache and reports that it is deleting | changed |
| CS9 | low | Versions ▸ Reinstalează never reinstalls, and BETA rows cannot be installed on the Stable channel | open |
| CS10 | low | Songs settings re-scan all 40 000 songs on the main thread for every open value list on each band edit | changed |
| CS11 | low | The language picker always shows „restart needed” after choosing System | changed |
| CS12 | low | ⌘K recents never offer „Fixează sus” for a recent song | changed |

### Sessions, custom slides, history

| Id | Severity | Finding | State |
|---|---|---|---|
| SH1 | high | Session panels re-resolve every item on every render; one missing non-CCLI song fetches all 40 000 songs each time | changed |
| SH2 | high | Custom Slides right-panel Show projects the raw {{…}} template | changed |
| SH3 | high | Session Bible items go live without coordinates: the live anchor goes stale and history entries collapse | changed |
| SH4 | high | Re-importing an edited session is silently skipped, and the import sheet's session duplicate policy is ignored | partly changed: sessions done; the slide-deck duplicate policy is still not read |
| SH5 | high | Imported sessions mark songs the library already has as missing, because the song key includes the CCLI number or the collection source | changed |
| SH6 | medium | Media items in a session: PDFs stop at page 1, and a video keeps playing after Next | changed |
| SH7 | medium | Clicking a running-order row while the session is stopped presents item 1 first | changed |
| SH8 | medium | Custom slide Show puts a late remote resolution on top of whatever is live | changed |
| SH9 | medium | Session Bible items ignore their saved text and choose the translation by abbreviation alone | changed |
| SH10 | medium | Custom Slides panel tracks the slide by position, so after a delete it previews and projects the wrong slide | changed |
| SH11 | low | Sessions cannot be renamed or re-dated, and text items cannot be edited | changed |
| SH12 | low | History ▸ Bible rows collide: the row id omits verseEnd but the grouping includes it | changed |

### Bible file formats

| Id | Severity | Finding | State |
|---|---|---|---|
| BF1 | high | USFM footnote and cross-reference bodies end up in the projected verse text | changed |
| BF2 | high | USFM verse markers that do not start a line are lost or merged into the previous verse | changed |
| BF3 | high | OSIS files that use verse milestones import zero verses ('No books found') | changed |
| BF4 | high | Unbound Bible files never import: book index '01O'/'40N' fails Int() and every row is skipped | changed |
| BF5 | high | Any closing </div> in OSIS ends the current book, splitting it into many books with the same number | changed |
| BF6 | high | USFM deuterocanonical books get bookNumber 1 and are listed and projected as 'Genesis' | changed |
| BF7 | medium | Module language comes out wrong: USFM/OSIS fall back to 'en', file codes are not normalised, Cyrillic is forced to 'ru' | changed |
| BF8 | medium | OSIS numbers books by file position, so deuterocanonical books are renamed to unrelated canonical books | changed |
| BF9 | medium | Zefania book names (bname) are discarded and deuterocanonical books become 'Book 67' | changed |
| BF10 | medium | OSIS red-letter runs drop the spaces between tagged words, so the projected verse is glued together | changed |
| BF11 | medium | OSIS and Zefania chapter-start headings are numbered from the previous chapter's last verse | changed |
| BF12 | low | Bridged and lettered verse numbers lose verses (USFM keeps the first number, OSIS the last) | partly changed: lettered USFM verses merged; bridged OSIS ids keep the last number |

### Persistence

| Id | Severity | Finding | State |
|---|---|---|---|
| PS-1 | high | Live Bible stepping looks the translation up by abbreviation, so it can project a different Bible or jump back to an old passage | changed |
| PS-2 | high | Song editor reacts to ModelContext.didSave from background contexts on their own thread (Swift 6 isolation trap while a library job runs) | not a defect (refuted on review) |
| PS-3 | high | A deleted or replaced song leaves session items pointing at it, and resolving them fetches the whole library on every render | changed |
| PS-4 | medium | The song editor pauses autosave and rolls back the app-wide main context, which other tabs share | changed |
| PS-5 | medium | Toolbar 'Delete collection' cascades on the main context instead of using the batch-delete actor | changed |
| PS-6 | medium | Media import saves the main context once per file, with an uncompressed TIFF thumbnail decoded on the main actor | changed |
| PS-7 | medium | Selection check after deletes ignores the selected version and media item, so other tabs keep deleted models | changed |
| PS-8 | low | Song history and popularity key includes the collection's sourceFormat, so moving a song resets its history | open: changing the key would orphan existing history |
| PS-9 | low | Layout editor's 'also import to library' inserts MediaItems outside MediaImportService | changed |

## Pass 3 — 2026-12-04 (commit 2e13582, completed in pass 4)

The Songs view, the import and export sheets, menus and notifications, the docs against
the code, and code that nothing uses any more. 50 findings: 39 changed, 10 partly, 1 open.
Two of the high findings were regressions from pass 2 (the profile resync on window
focus, and shortcuts reaching the main window under a sheet).

### Songs view and editor

| Id | Severity | Finding | State |
|---|---|---|---|
| SV-1 | high · defect | Typing in a section's lyrics erases that section's translations (and, with the chord toggle off, its chords) | changed |
| SV-2 | high · defect | Saving the editor overwrites the canonical library title with the original version's display title | changed |
| SV-3 | medium · defect | Song list does not scroll to a song opened from Cmd-K / Spotlight in three cases | partly changed: scrolls after the list rebuilds and on first open; re-opening the song that is already selected still does not scroll |
| SV-4 | medium · defect | The detail pane's Editează button throws the pane back to the original version | changed |
| SV-5 | medium · defect | Adding a version drops every section's repeat count; its 'Versiunea N' name can never be edited and can repeat | partly changed: repeat counts copied, unique default name, a name field for versions |
| SV-6 | medium · defect | Collection menu: 'Șterge colecția' and 'Mută toate cântecele în' do nothing, silently, while a library task is running | changed |
| SV-7 | medium · mismatch | Context-menu 'Proiectează' on a song ignores the bilingual setting | changed |
| SV-8 | low · defect | Searching for 'verificat' alone returns no songs; the '✓' token can never match | changed |
| SV-9 | low · outdated | Leftover 'delete selected collection' path targets a collection the browser no longer selects | changed |
| SV-10 | low · unused | Dead editor helpers, an uncalled slide helper, and a per-version Capo stepper nothing reads | partly changed: dead helpers removed; the per-version Capo stepper is still not read by the chord chart |

### Import and export sheets, task strip

| Id | Severity | Finding | State |
|---|---|---|---|
| IE-1 | high · defect | Import pressed while another library job runs imports nothing, then shows the other job's progress and summary as its own | changed |
| IE-2 | high · mismatch | Theme and slide duplicate pickers are never read; a theme is overwritten whatever is picked and reported as 'already in the library' | changed |
| IE-3 | high · defect | Results of export, delete and move jobs are written to lastNote and never shown; failures are silent | changed |
| IE-4 | medium · defect | Progress strip and sheet bar do not advance: songs count as one item out of N files, and delete/export never complete an item | changed |
| IE-5 | medium · defect | Stop only stops Bibles and songs; themes, slides and sessions still import and the summary does not say it was cancelled | partly changed: Stop covers every import kind; delete-all and move still cannot be stopped although Stop is offered |
| IE-6 | medium · defect | Every song row is marked done unless its file name is in the failure list | changed |
| IE-7 | medium · defect | Bible delete, collection delete and move are dropped without a word while another job runs | changed |
| IE-8 | low · mismatch | Pre-flight time estimate counts media bytes at the Bible rate and stats every selected file on each redraw | changed |
| IE-9 | low · outdated | Export sheets still carry multi-format UI for an enum with one case, dead progress state, and a Cancel that does not cancel | changed |
| IE-10 | low · unused | Dead import code left from the older sheets | partly changed: the unused song import chain is removed; unused ImportCatalog summaries and test-only helpers stay |

### Menus, shortcuts, notifications

| Id | Severity | Finding | State |
|---|---|---|---|
| MN-1 | high · defect | Navigation/menu shortcuts fire underneath an open sheet; switching module tears down the song editor and reverts its edits | changed |
| MN-2 | high · defect | didBecomeKey handler resets the Theme Editor's chosen profile every time the editor sheet regains key | changed |
| MN-3 | medium · mismatch | Presentation > Increase/Decrease/Reset Font Size change only the global base size, which a customised box ignores — and the Bible panel's own size slider customises the verse box | changed |
| MN-4 | medium · mismatch | Bible verse list re-binds Left/Right/Return with different behaviour from the panel buttons that own those shortcuts | partly changed: Return in the verse list sends the same sources as the panel; with nothing live its arrows still step chapters while the panel's step verses |
| MN-5 | medium · outdated | Songs toolbar 'Delete' item, .deleteSongCollection and the Songs tab title still read selectedSongCollection, which the browser and the toolbar picker no longer set | changed |
| MN-6 | medium · outdated | AGENTS.md / README shortcut and toolbar rules contradict the code | changed |
| MN-7 | low · outdated | Toolbar and panel buttons carry Cmd-B / Esc shortcuts that the Presentation menu already owns | changed |
| MN-8 | low · mismatch | Keyboard Shortcuts sheet lists a dead shortcut, omits bound ones and renders multi-word entries as separate key caps | changed |
| MN-9 | low · outdated | Schedule toolbar 'Add Item' does nothing in the default state | changed |
| MN-10 | low · unused | AppState keeps unreferenced import-progress state and an empty 'Menu-triggered Actions' section | changed |

### Docs against the code

| Id | Severity | Finding | State |
|---|---|---|---|
| DC-1 | high · mismatch | AGENTS.md tells agents to open Settings with @Environment(\.openSettings), which the code documents as a dead button | changed |
| DC-2 | high · mismatch | docs/UPDATES.md says a push to main publishes a beta update; the workflow publishes nothing from main | changed |
| DC-3 | medium · outdated | AGENTS.md documents two reverted designs as current: mounted inspector tabs (visitedTabs ZStack) and a two-List sidebar (utilityListHeight) | changed |
| DC-4 | medium · mismatch | Three 'What NOT To Do' rules in AGENTS.md are contradicted by the code and by AGENTS.md itself (Core Data, @EnvironmentObject, beta/alpha tags) | changed |
| DC-5 | medium · outdated | 'Adding a Bible/Song Importer' steps point at registries that do not exist (ImportService.bibleImporters / songImporters) | changed |
| DC-6 | medium · mismatch | Shortcut references disagree with the menu: AGENTS.md lists a ⇧⌘Escape 'Clear All' that does not exist, and the in-app Keyboard Shortcuts sheet omits ⌘Y | changed |
| DC-7 | medium · outdated | AGENTS.md describes three layout profiles (bible/song/text); the code has four, including "media" | changed |
| DC-8 | low · outdated | AGENTS.md architecture section names files, schema version and APIs that are gone (QuickSearchOverlay, BatchImportSheet, TXT/CSV export, SchemaV1, displayFields, pm_verseVAlign) | changed |
| DC-9 | low · mismatch | README build requirement and scraper count do not match the repo (Xcode 16.3+ vs an Xcode 26 project; four userscripts vs five) | changed |
| DC-10 | low · unused | Leftovers of the removed XML/TXT export path and comments that name functions that no longer exist | partly changed: dead export helpers removed; two stale comments left |

### Unused and outdated code

| Id | Severity | Finding | State |
|---|---|---|---|
| LO-1 | high · defect | Library job results (export/delete/move failures) are stored in `lastNote` and never shown | changed |
| LO-2 | medium · mismatch | Settings ▸ Import/Export toggles "Include metadata în exporturi" and "Formatare JSON (pretty-print)" are read by nothing | changed |
| LO-3 | medium · unused | Pre-BackgroundImportActor song import chain is still in the code with no caller | changed |
| LO-4 | medium · outdated | `PresentationStyle` SwiftData entity and `applyStyle`/`currentStyle` are a leftover of the pre-theme style system | partly changed: applyStyle and currentStyle removed; the PresentationStyle entity stays until the next schema version |
| LO-5 | medium · outdated | Dead song-collection / folder-of-.json export code in ExportService; `SupportedSongExportFormat`, `nameSuffix`, `utTypeIdentifier` unused | changed |
| LO-6 | low · defect | Two media-type tables: `PresentationManager.mediaType(forExtension:)` knows fewer video extensions than `MediaKind` | changed |
| LO-7 | low · unused | Scalar freeze snapshot (`frozenFontSize` …) and 15 `output*` accessors are read only by tests | open: tests read these accessors |
| LO-8 | low · unused | `LibraryManager.selectedSongVerse` and `songSlideCount` are write-only; the verse-navigation helpers that read them are gone | changed |
| LO-9 | low · unused | PresentationManager "compat" / legacy-name shims have no callers in the app | partly changed: shims with no caller removed; the ones only tests call stay |
| LO-10 | low · unused | Assorted unreferenced leftovers: superseded search helpers, session helpers, and a `requiredMedia` manifest that is written but never read | partly changed: unused search, session and media helpers removed; requiredMedia is still written and not read |

## Pass 4 — 2026-12-04

No new audit: the findings passes 2 and 3 left open. States above are current. Changed
in this pass: media that cannot be opened is reported and counts as missing in a
session; sessions can be renamed and re-dated and their text items edited; the Bible
panel's strip and reference row follow the live passage; chords no longer overlap on
the chord chart; the interlinear grid shrinks to its box; a freeze covers custom text
boxes and the chord row; the progress strip counts files; media thumbnails are built
off the main thread, downsampled and compressed; the live PDF stays open between page
turns; a display that reconnects gets the output back (or the prompt), and black on
disconnect no longer covers the operator's display. The display changes were written
from the code and have not been tried with a projector.

## Removed as unused in pass 3

Each had no reference left in the app or the tests (checked by a repo-wide search
before removal):

- Import: `DragDropImportHandler.importSongs`, `ImportService.importSong`,
  `importSongsFromDirectory`, `importSingleSongFile`, `existingBibleModule`,
  `SongImporter.parseDirectory`, `bibleSongContentTypes`, `AppState.isImporting`,
  `importProgress`, `importStatus`.
- Export: `ExportService.exportSongs(collection:…)`, `exportSongsToTopPresenterJSON(collection:)`,
  `exportSongsToFolder`, `sanitizeFilename`, `escapeXML`, `SupportedSongExportFormat`,
  `TopPresenterFormat.nameSuffix`, `utTypeIdentifier`.
- Presentation: `applyStyle`, `currentStyle`, `setBackgroundImage(from:)`, `goLive()`,
  `showVideo()`, `LiveContent.setVideo()`, `liveSoundingKey`, `chordCapo`,
  `chordPreferFlats`, `chordTransposeSemitones`, `outputGeneration`, `clockFormatPicker`.
- Search, sessions, media: `SearchIndex.searchVerses`, `searchSessions`,
  `SessionRunner.currentResolution`, `MediaPresenter.turnPage`,
  `LibraryTaskProgress.elapsedForItem`.
- Songs: `songbookField`, `compactField`, `addBook()`, `decoratedVerse`,
  `LibraryManager.selectedSongVerse`, `selectSongVerse`, `songSlideCount`, the list
  panel's own slide settings.
- Settings: the Export section (default format, include metadata, pretty-print) and
  "auto-select the first module", none of which anything read.
- Button shortcuts for ⌘B and Esc that the Presentation menu already owns.
