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
| A Bible import cannot be stopped in the middle of a file | partly changed in pass 5: Stop takes effect once the file has been read, before anything is written; not during the write (a replace has deleted the old edition by then) |
| Version and section `_extensions` are dropped on song import | open: needs two new model fields |
| Folder tags are lost on batch import | changed in pass 5 (`folderTagged`) |
| Bible content panel re-sorts on every render | changed in pass 4 (uses the cached order) |
| Per-module toolbar is rebuilt on every module switch | kept on purpose |

## Pass 2 — 2026-11-30 (commit d3d8fda, completed in passes 3 to 5)

Ten areas the first pass did not cover. 117 findings; high and critical ones were
re-checked by a second reader, which refuted one. 102 changed, 12 partly, 2 open.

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
| PE11 | low | Security-scoped access is opened on every bookmark resolution and never closed (sandbox resource leak) | changed in pass 5 (one scope per file, kept) |
| PE12 | low | Every PDF page turn re-opens the document and rasterises a 2400-px page on the main actor | partly changed: the live PDF stays open between page turns and drawing is serialised; the page is still rasterised on the main thread |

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
| SL12 | low | Right-to-left Bibles: the interlinear grid lays Hebrew/Arabic words out left to right, so the verse reads backwards | changed in pass 5 (direction told from the words) |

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
| CS6 | medium | Several Settings and Account controls are saved but never read | changed: start section and confirm-before-delete are read, the export and auto-select controls and the Account name, church and default-language fields are removed |
| CS7 | low | ⌘N New Schedule and ⌘L Focus Search do nothing in most contexts | changed |
| CS8 | low | The Advanced delete-alls do nothing while a library job runs, yet the Bible one still deletes every verse cache and reports that it is deleting | changed |
| CS9 | low | Versions ▸ Reinstalează never reinstalls, and BETA rows cannot be installed on the Stable channel | changed in pass 5: reinstall and cross-channel install go through Sparkle; an older build opens its release page, because Sparkle refuses to install a lower build number |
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

## Pass 3 — 2026-12-04 (commit 2e13582, completed in passes 4 and 5)

The Songs view, the import and export sheets, menus and notifications, the docs against
the code, and code that nothing uses any more. 50 findings: 40 changed, 9 partly, 1 open.
Two of the high findings were regressions from pass 2 (the profile resync on window
focus, and shortcuts reaching the main window under a sheet).

### Songs view and editor

| Id | Severity | Finding | State |
|---|---|---|---|
| SV-1 | high · defect | Typing in a section's lyrics erases that section's translations (and, with the chord toggle off, its chords) | changed |
| SV-2 | high · defect | Saving the editor overwrites the canonical library title with the original version's display title | changed |
| SV-3 | medium · defect | Song list does not scroll to a song opened from Cmd-K / Spotlight in three cases | changed in pass 5 (`LibraryManager.openSong`) |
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

## Pass 4 — 2026-12-04 (commit 9669db6)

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

## Pass 5 — 2026-12-05

A review of everything changed since the last published beta (`v1.0.1-beta.1`), area by
area, plus the release workflow, what an install updating from that beta carries over,
UI text, and a second sweep for unused things. 50 findings, each re-read by a second
reviewer, which refuted none: 43 changed, 6 partly, 1 open. "regression"
marks a defect that passes 1 to 4 introduced; "upgrade" one that only an updating install
meets.

Also changed in this pass, from the rows earlier passes left open: Versions ▸ Reinstall,
the security-scope leak, the right-to-left interlinear grid, the song list not scrolling
to a song opened again from ⌘K, folder names as tags in the batch import, and stopping a
Bible import after the file is read. Their rows above carry the new state.

### Songs view and editor

| Id | Severity | Finding | State |
|---|---|---|---|
| songs-editor-1 | high · regression | Saving an edit to the live song can put a different section on the projector | changed |
| songs-editor-2 | medium · regression | Hide button is disabled while another song or a non-song item is live | changed |
| songs-editor-3 | low · logic | A stale pendingReveal later scrolls the list to a song that is no longer selected | changed |
| songs-editor-4 | low · logic | An edit saved while the output is blacked shows the pre-edit text after un-black | changed |
| songs-editor-5 | low · logic | Renunță after a failed Gata can keep the edits | changed |

### Live output, freeze, displays

| Id | Severity | Finding | State |
|---|---|---|---|
| live-output-1 | medium · regression | With 'Do nothing' set, the output no longer goes back onto the projector after an HDMI blip | changed |
| live-output-2 | medium · logic | The PDF cache keeps serving a file's old pages after the file is re-exported to the same path | changed |
| live-output-3 | medium · logic | One cached PDFDocument is now drawn from a background thread and the main thread at the same time | changed |
| live-output-4 | medium · ui | A live PDF shows nothing on a media profile without a visible live media box | changed |
| live-output-5 | low · mismatch | A song's transposed chords are spelled differently in the preview than on the projector once it goes live | changed |
| live-output-6 | low · logic | After 'Stop presentation' on a disconnect, reconnecting still asks to move the presentation and then shows an empty output window | changed |

### Song import, import sheet, task strip

| Id | Severity | Finding | State |
|---|---|---|---|
| import-songs-1 | high · regression | Spanish/Catalan ANSI (Windows-1252) .txt/.cho songs now import with the wrong accented letters | changed |
| import-songs-2 | medium · regression | Common section headings in .txt songs are now imported as lyric lines | changed |
| import-songs-3 | medium · logic | Stopping inside a bundle file, or a failed chunk save, marks every file in the batch as imported | partly changed: files not reached or rolled back are no longer ticked as imported; the files of a failed chunk show as pending, not as failed |
| import-songs-4 | medium · regression | OpenSong: an unindented lyric line starting with a digit is moved to the end of its section | changed |
| import-songs-5 | low · regression | OpenSong chords shift off their syllables when the lyric has '_', extra indentation or '/' | changed |
| import-songs-6 | low · logic | Stopping a Bible batch does not mark the summary as cancelled | changed |
| import-songs-7 | low · ui | Export all songs shows 'Exporting 1/1' and a full bar after the first collection; Stop is not mentioned | changed |
| import-songs-8 | low · regression | PPTX: text from a table (or any text outside a <p:sp>) is added to the next shape's first lyric line | changed |

### Bible importers, references, Bible view

| Id | Severity | Finding | State |
|---|---|---|---|
| bible-1 | medium · regression | USFM acrostic headings (\qa) are now appended to the previous verse's text | changed |
| bible-2 | medium · regression | Words-of-Christ depth now carries across verses, so an end milestone with no who="Jesus" leaves red letter on for the rest of the file | changed |
| bible-3 | low · logic | USFM folder import gives every unknown book code the same number (200) | changed |
| bible-4 | low · regression | A chapter past the end of the book now opens 2 John / 2 Ioan instead of matching nothing | changed |

### Sessions and media

| Id | Severity | Finding | State |
|---|---|---|---|
| sessions-media-1 | medium · logic | Deleting the live item of a running session moves the cursor to the next item without showing it, so Next skips that item | changed |
| sessions-media-2 | medium · mismatch | A .tpschedule with equal or missing `order` values imports in random order, and every re-import counts as 'different' and reshuffles it | changed |
| sessions-media-3 | low · ui | The missing-item memo depends on whether a media file exists on disk but is only cleared on library changes, so the missing flags go stale | changed |
| sessions-media-4 | low · logic | A replace-import leaves the runner and the ScheduleView missing-set pointing at the deleted items | partly changed: the missing marks follow the item ids; a running session whose items an import replaces keeps its position by index and is not shown again |
| sessions-media-5 | low · ui | Saving an edit to a live session text item leaves the old text on the projector | changed |
| sessions-media-6 | low · logic | A session rename is only saved and announced on Return, so ⌘K/Spotlight keep the old name after a click-away | changed |

### Search index and library caches

| Id | Severity | Finding | State |
|---|---|---|---|
| search-index-1 | medium · logic | A session-only Spotlight push cancels an in-flight full song push and leaves the Spotlight song domain mostly empty | changed |
| search-index-2 | medium · logic | Any priority-rule change recomputes the rank of every song on the main thread, on every keystroke in a band's name | partly changed: a band's name no longer re-ranks the library; a change to a band's values or order still re-ranks on the main thread |
| search-index-3 | low · regression | The auto-fill back-stack survives a manual jump inside the chapter, so ← goes back to an old page instead of the previous one | changed |
| search-index-4 | low · regression | Popularity counts now refresh only on song changes, so songs presented during a service do not rise in ranking | changed |
| search-index-5 | low · unused | `versesGeneration` and several builder entry points are referenced by nothing in the app | partly changed: `versesGeneration` removed; the builder entry points that only tests call stay |

### Main window, menus, settings

| Id | Severity | Finding | State |
|---|---|---|---|
| main-window-1 | medium · regression | A file opened from Finder while any sheet or alert is up in TopPresenter is silently dropped | changed |
| main-window-2 | low · mismatch | ⌘L (Focus Search) does nothing in the Bible module and pulls focus out of an open ⌘K palette | changed |

### Updating from 1.0.1-beta.1

| Id | Severity | Finding | State |
|---|---|---|---|
| upgrade-path-1 | medium · upgrade | A stale confirmBeforeDelete=false from the old build now turns off delete confirmation for songs, sessions, slides and media | changed |

### Release workflow and updater

| Id | Severity | Finding | State |
|---|---|---|---|
| release-pipeline-1 | medium · logic | Notarise step runs whenever the .p12 secret exists, even when the job signed ad-hoc or has no notary credentials | changed |
| release-pipeline-2 | low · mismatch | Signing docs describe a different Developer ID flow than the workflow implements, and the AGENTS.md CI snippet differs from CI | changed |
| release-pipeline-3 | low · logic | A second beta push can cancel a beta run after its tag and pre-release exist but before the feed is deployed | changed |

### UI text and translations

| Id | Severity | Finding | State |
|---|---|---|---|
| ui-text-1 | medium · logic | Store-recovery alert messages never match their catalog keys, so every language gets raw Romanian with long gaps | changed |
| ui-text-2 | low · mismatch | Fit/Fill tooltip translations: a Romanian word in English and 'cassette' in de/fr/ru | changed |
| ui-text-3 | low · unused | Catalog keys no Swift file references any more (the first 12 are not even marked stale) | partly changed: 88 keys removed; 11 whose wording still appears in the source in part were kept |
| ui-text-4 | low · ui | Song slide 'PREVIEW' button and schedule 'slide n/m' counter skip localization | changed |
| ui-text-5 | low · mismatch | Keyboard Shortcuts sheet names actions differently from the menu items it documents | changed |

### Unused and outdated things

| Id | Severity | Finding | State |
|---|---|---|---|
| leftovers-1 | medium · ui | Account screen: Presenter name, Church and Default language are saved but nothing reads them | changed |
| leftovers-2 | medium · mismatch | AGENTS.md names APIs that were removed or renamed, and contradicts itself on the migration plan | changed |
| leftovers-3 | low · unused | Declarations that nothing references, in the app or the tests | partly changed: removed, except `TopPresenterMigrationPlan`, which AGENTS.md documents as the place a future stage goes |
| leftovers-4 | low · unused | App API that only tests call | open: the tests call these; left where they are |
| leftovers-5 | low · mismatch | README roadmap lists Strong's and interlinear in the Bible reader as future work, but both ship | changed |

### Removed in pass 5

- Declarations with no reference: `builtInScreen`, `translationStyle`, `subtitleStyle`,
  `MediaBox.showOnLabel`, `translationBoxFrame`, `subtitleBoxFrame`, `verseBoxVisible`,
  `translationBoxVisible`, `subtitleBoxVisible`, `ParsedChord.hadBass`,
  `SwiftDataModelBridge.matchesStore`, `horizontalAlignment`, `SongCollection.sortedSongs`,
  `Song.verseLabels`, `AudioPlayerManager.formattedRemaining`, `DuplicateVerdict.isDuplicate`,
  `PPTXSlideXMLParser.isInPlaceholder`, `PresentationPreviewCard.hasContent`,
  `MediaKind.allExtensions`, `SearchIndex.versesGeneration`.
- Account screen: the presenter name, church and default-language fields.
- String catalog: 88 keys that no Swift file contains (old import and export
  sheets, removed settings, the Account fields).

## Pass 6 — 2026-12-05/06, found by using the app

1.0.1-beta.2 carried passes 1 to 5 and was reported as failing the same way as before.
None of those passes had run the app. This one did: a copy of the app driven from the
command line (`docs/UI-DRIVER.md`) with the real corpus from `ExtraAssets` — 42 840 songs
after duplicate merging, 32 Romanian Bibles (662 361 verses). Each row below was seen
in the running window; the "before" time is the window not answering, in a debug build.
"After" is the same action on the same library with the change in. What was NOT done:
a release build was not timed, nothing was tried on a projector or a second display,
and export stops at the save panel, which the driver cannot press.

| Seen | Before | After | Cause, and what was changed | State |
|---|---|---|---|---|
| Selecting a song in the list | 142 s | under 1 s | `.id(entry.id)` on each `List` row: every row was built on every change. Rows carry no explicit id or tag; `DeferredRow` builds a row when it is shown. In beta.1 too | changed |
| Bible ↔ Songs | 130 s, then over 4 min | under 1 s | Same | changed |
| Typing "isus" in the song search | 83 s | no stall | SwiftUI's list diff is quadratic in removed rows. A change of most rows gives the list a new identity (`listEpoch`) | changed |
| Opening the song editor | 47 s | 1.5 s | A menu `Picker` with one item per songbook (a book per scraped album) and a `@Query` over all of them, rebuilt on each layout of the sheet. `SongbookChooser`: a popover that fetches names when opened | changed |
| Clicking into a verse in the editor | 13 s | under 1 s | Same | changed |
| Done (save) in the editor | 23 s | about 1 s | Same | changed |
| End of a 27 000-song import | 156 s + 99 s, later 140 s | no stall seen on the next import (4 189 songs) | The sheet's status callback scanned every row per finished file; a position table. The visible song list diffing 27 000 new rows; `listEpoch` | changed; a 27 000-file import was not repeated after the change |
| Grid view: show / pick a cell / leave | 40 s / 70 s / 32 s | about 4 s / 4 s / 1 s | A `LazyVGrid` builds every cell before the one it scrolls to and redraws all of them on a selection. A `List` of rows of cells | partly: 4 s is still long |
| Opening a song from ⌘K | list stopped at "W…" for a song under "Z" | lands on the song | A far row is placed from estimated heights. Two more jumps, 250 ms apart | changed; the open itself takes about 5 s |
| A file opened from Finder | a new empty window each time, no import sheet | the import sheet on the open window | SwiftUI opens a new scene for an external event unless a window claims it; `.handlesExternalEvents` | changed |
| Task strip after an import | lay over Account in the sidebar and the Theme Editor button | under the split view | A bottom safe-area inset does not reach the split view's columns | changed |
| Importing one already-present song | the strip ran over 5 s, several cores busy | not changed | Not looked into | open |
| Scanning a 28 000-file folder | 56 s on "Looking through the selection…" with no count | not changed | Not looked into | open |
| Section header after a programmatic scroll | shows another letter than the rows under it | not changed | Not looked into | open |

### From the review of this pass's own changes

Five reviewers read the diff, a second one re-read each finding: 12 findings, 11 kept.

| Finding | State |
|---|---|
| A Replace re-import swaps thousands of songs and keeps the count, so the list was diffed again | changed: songs entering or leaving are counted by id |
| Any change of the raw query, a trailing space included, rebuilt the list at the top | changed: the shape holds the search tokens |
| After a filter or sort change the selected song was left out of view | changed: revealed again when the rebuild was not a new search |
| Grid rows named by their first song: one pin renamed every later row | changed: named by place in the group |
| A new column count opened the grid at the top without the selected song | changed |
| The grid copied the library into row arrays on each redraw | changed: rows hold slices |
| The delayed jumps of a reveal used a row worked out before the wait, and overlapped | changed: worked out at each jump, one follow-up at a time |
| A manual scroll inside half a second of a reveal is pulled back | open |
| A version's songbook name with no row in the table could not be picked again | changed |
| Every save loaded every songbook to find one name | changed: the exact name first |
| A file opened while only the output window was open was posted before the new window listened | changed: handed over 200 ms later |
| The import sheet's list ran its row closure, which reads the plan, for every file on each status update | partly: rows are deferred; the per-kind filter still runs per redraw |
| A reorder of many rows with the same songs under the Recent sort is still diffed | open |

## Pass 7 — 2026-12-13, with a freeze recorder

1.0.1-beta.3 (pass 6) was reported as still showing the spinning wheel all the time, with
songs and "all indexing" broken. Pass 6 had timed the actions it tried, in a debug build.
This pass gave the driver a recorder that writes down EVERY stretch in which the main
thread did not run, built the copy in the release configuration, and loaded the whole
corpus: 53 714 songs after merging and 70 Bibles (1 695 914 verses). "Before" is
beta.3's code in a release build at 42 840 songs; "after" is the same action with the
change, at 53 714 songs and 70 Bibles. What was NOT done: nothing on a projector or a
second display, no export (the save panel cannot be pressed), and the published build
itself was not run.

| Seen | Before | After | Cause, and what was changed | State |
|---|---|---|---|---|
| Arrow key or click on a song | 0.3–0.5 s frozen each time | no freeze recorded | SwiftUI's `List` re-derives the identity of every row on each selection change. The song list is a `VirtualList` (an `NSTableView` that builds the rows in view) | changed |
| Typing a search, letter by letter | 0.5–2.4 s frozen per letter | no freeze recorded | The list was rebuilt for each result set. The table reloads without building rows | changed |
| Selecting a song after a search | 0.8 s | no freeze recorded | Same | changed |
| Grid view: show, pick a cell | about 4 s each (debug, pass 6) | no freeze recorded | The grid is the same table with rows of cells | changed |
| A Bible reference or verse words in ⌘K | nothing found for the open Bible | found | `SearchIndex.indexVerses` ran before `configure`, marked the module active, returned without a store, and every later request was skipped as "already active". The request is kept and made when the store arrives | changed |
| Importing Bibles | 1–2.4 s frozen per file | none over 0.4 s on a re-import of the 70 files (each is parsed again) | `BibleImporter` was not `nonisolated`, so each file was parsed on the main thread | changed |
| Songs screen after launch | "Indexing the library…" for about 20 s | list in 3–4 s, lyrics search a few seconds later | The first index is published twice (titles, then full); orderings are pre-sorted by a cheap key (4 s → 1.1 s) | changed |
| Opening the song editor | 1.0–1.1 s | not changed | About a third is the sheet's own animation, the rest building the editor | open |
| Done in the editor | 0.55 s | not changed | Not looked into | open |
| Bible ↔ Songs | 0.5–0.9 s | not changed | View construction, the same with a small library | open |
| Jumping to a reference from ⌘K | 1.3 s | not changed | View construction for the new book and chapter | open |
| A file opened from Finder | 1.4 s until the import sheet | not changed | Not looked into | open |
| Importing one song into a full library | a full index rebuild (about 11 s of several cores, window usable) | not changed | An import does not name the songs it changed | open |
| Scanning a 28 000-file folder | 56 s, no count (debug, pass 6) | not re-measured | | open |
| The import sheet's file list | a SwiftUI `List` | not changed | No freeze over 0.9 s recorded on a 9 558-file import | open |

### From the review of this pass's own changes

Two reviewers read the diff and a second one re-read each finding: 4 findings, 4 kept.

| Finding | State |
|---|---|
| With pins and a search (or the Recent sort) the floating "Fixate" heading stayed over every result: the songs after the pins had no heading of their own | changed: that group gets one ("Toate") when the pinned group stands before it; not seen in the running app (the driver cannot pin) |
| A click under the last row or a ⌘-click emptied the table's selection with the song still open; the next arrow key opened the first song | changed: the table refuses an empty selection while a row is selected |
| Each redraw of the panel walked the library for the grid row to reveal, and a hover redrew through the panel | changed: the row to reveal is looked up only when a reveal is asked for; a row is built inside its own body |
| The titles-only index had no web host, so a priority band on the website ranked wrongly until the full index arrived | changed: the host is read in both; the first line of a song is still empty for those seconds |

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
