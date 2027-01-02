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

## Pass 8 — 2026-12-23: import, database, parsers, scrapers, interface, output

Asked for as one piece: every fault in importing, the database, the Bibles and the other
formats at tens of thousands of files; the parsers and the website scrapers gone through
in depth; an interface without duplicated or conflicting controls, on the current native
frameworks. Seven readers went through the code, three compared the scrapers with the
websites, and four reviewed this pass's own changes with a second reader for each finding.

A state below was filled in by tracing the finding's own example through the code as it
is after the change. That is reading, not running: what was run is said in the text.

What was compared with real files: 73 397 `.tpsong` files and 9 523 PowerPoint decks of
the local collection were parsed and compared with their source text. Left from that: 6
songs with a line of text missing, 21 with chords lost, 671 with an arrangement stored
twice; in the decks, 106 with extra words, 116 with words missing, 294 that hold a
reference and no lyrics, 1 that cannot be read.

The PowerPoint decks were read once more on 2026-12-25, with the reader that the slides
are drawn from: 9 554 of 9 557 files give a song; one has no slides, one is no .ppt and
one no zip. Beside the website's text of the 6 836 songs that have one deck: 4 843 the
same parts and kinds, 1 385 the same words with another kind for some part, 158 the same
words cut elsewhere, 274 other words in as many parts, 78 with a part the website lacks,
59 with words the deck lacks, 27 with more or fewer parts, 12 are another song.

### Database and search index

| Severity | Finding | State |
|---|---|---|
| high | Full disk at launch: recovery moves the library away, never puts it back, and the next launch opens an empty library with no message | changed |
| high | Importing one song reads all 53 714 songs of its collection and rewrites the whole relationship | changed |
| high | Exporting all songs keeps the entire song library in memory at once | changed |
| medium | A quarantined library cannot be brought back by the app, and the message says an import can rebuild it | changed |
| medium | Failed saves are swallowed by `try?`, and several places report success | changed |
| medium | After a Bible „Merge” import, the added books, chapters and verses stay invisible in the open window until relaunch | changed |
| medium | Editing a song while an import touches the same song loses one of the two writes | changed |
| medium | A session song whose title differs by a comma is reported missing in a big library, after an unindexed scan on the main thread | changed |
| medium | The history table has no index and is read whole on the main thread during a service | changed |
| low | The store's change-history table is never purged, so the file keeps rows for everything ever imported, deleted or not | changed |
| low | Replacing a Bible leaves the old edition's verse index file on disk for good | changed |
| low | Songbooks survive the songs they came from and fill the „Carte” list with dead names | changed |

### Importing

| Severity | Finding | State |
|---|---|---|
| high | Re-importing a song that was already merged adds the same arrangement again, every time | changed |
| high | Different songs with the same title and first line are merged into one; a placeholder CCLI number merges unrelated songs | changed |
| high | One .usfm file in a dropped folder hides everything else in that folder and its subfolders | changed in part: files that are passed over are not counted anywhere |
| high | A corrected Bible is called "identical" and skipped even when the operator chose Replace | changed |
| high | Replace on a long import leaves the open Bible or song pointing at deleted rows until the whole batch ends | changed |
| high | Importing one song reads the whole target collection, and a large import keeps every song in memory until it ends | changed |
| medium | A song that differs only in chords, key, author or songbook number is skipped as "already in the library", even with Replace | changed: another book and number of the same words are kept as a theme and searched |
| medium | The result sheet reports a failed chunk as "1 failed" and marks the wrong file when two files share a name | changed |
| medium | Duplicates are checked only inside the target collection, so the same library can be imported twice | changed |
| medium | Importing a folder of media blocks the window for the whole run and cannot be stopped | changed |
| medium | A Bible whose language the importer corrects is never recognised again, so each import adds another full copy | changed |
| medium | Two different files of equal size with the same first 64 KB are marked "identical" and left out of the import | changed |

### Song formats

| Severity | Finding | State |
|---|---|---|
| high | PowerPoint: the deck's slide list is ignored, so .ppt imports merge all slides, add master text and bring back deleted slides | changed |
| high | PowerPoint .ppt: valid files are refused or lose slides (record 0x0428, small streams, large files); a bad sector size traps | changed |
| high | Re-importing a song that was merged as an arrangement appends the same arrangement again, every time | changed |
| high | A song merged as an arrangement loses its own title, author, songbook number, copyright, CCLI number and themes | changed |
| high | PowerPoint: a whole stanza is imported as one line (.ppt soft line breaks, .pptx title placeholders) | changed |
| high | OpenLyrics: an untagged original verse is replaced by its translation; transliterations and comments become lyrics | changed |
| high | Two sections get the same key, so the play order shows one twice and the other never | changed |
| medium | ChordPro: a file with several songs ({new_song}) is imported as one song under the last title | changed |
| medium | OpenSong: a song with its own <style> loses its title and is named after the file | changed |
| medium | Plain text: a stanza that starts with a label word followed by many spaces freezes the import | changed |
| medium | ANSI text: Hungarian, Polish, Czech and Serbian songs, and Cyrillic ChordPro, are read with the wrong code page | changed |
| medium | TopPresenter JSON: a number outside the Int range ends the app during import | changed |

### Bible formats

| Severity | Finding | State |
|---|---|---|
| high | MySword: a <RX43.3.16> cross-reference swallows the rest of the verse | changed |
| high | "Already in the library" is decided from verse counts and three verses, so a corrected or enriched edition can never be imported | changed |
| high | An abbreviation the importer invents counts as strong identity, so Replace deletes a different translation | changed |
| high | A folder that contains one .usfm file is taken as a single Bible: the other Bibles are merged into it and everything else is ignored | changed |
| high | OSIS takes the verse number from the opaque sID, and bridged verses get a wrong number or lose their range | changed |
| high | USFM is read line by line: text after a note at the start of a line is dropped, and a note that wraps ends up in the verse | changed |
| high | Replace deletes the Bible that is open while the batch is still running; windows learn of it only when the whole batch ends | changed |
| medium | OSIS poetry lines and line breaks glue words together | changed |
| medium | USFM inline content that is not scripture stays in the verse: alternate numbers, figure captions, milestone tails | changed |
| medium | The language is corrected after the duplicate check, so re-importing such a file adds another copy each time | changed |
| medium | Wrong module language makes the projector show English or Russian book names over another language's text | changed |
| medium | Psalm titles are lost (USFM, Zefania) or attached to the wrong verse (OSIS) | changed |

### Main window and panels

| Finding | State |
|---|---|
| Songs panel: → loops back at a repeated chorus and never reaches the later verses | changed |
| Session screen: audio cannot be stopped there, and its two Stop buttons do different things | changed |
| Session preview shows verses and songs in the Custom Slides layout, not the one that will project | changed |
| The bilingual line is missing for songs shown from a session or from ⌘K | changed |
| ⌘↩ in the palette projects less than the other paths, and says nothing about a missing media file | changed |
| One verse shows with or without its number depending on how it was projected | changed |
| Changing Linii/slide or the bilingual switch does not redraw the slide strip beside it, and the next → can land on the wrong section | changed |
| Media panel: with any media live, the newly selected file cannot be projected from the panel | changed |
| Deleting a collection from the toolbar does not say that all its songs go with it | changed |
| Import sheet reads the size of every file on the main thread before it can draw the plan | changed |

### Media, sessions, theme editor

| Finding | State |
|---|---|
| Two 'Oprește' buttons stop the session differently: one leaves the slide on the projector | changed |
| With per-presenter themes on, the theme controls act on the global theme, not the one this presenter wears | changed |
| The Subtitle field of a custom slide never reaches the screen | changed |
| Settings ▸ Proiecție ▸ 'Încadrare video' changes nothing on screen | changed |
| 'Elimină' on the canvas only hides a box, and the list's tooltip promises the eye will bring back a deleted one | changed |
| A theme is deleted without asking, and a failed export from a theme card says nothing | changed |
| Songs with chords ignore MAJUSCULE and several other text settings | changed |
| GIFs: still picture when projected from Media, and 'Umple' has no effect on them | changed |
| Single clicks wait for the double-click interval in the Media grid and list and in the session order | changed |
| The local preview player stays on 'pause' after a clip ends, and audio cannot be played again | changed |

### Live output, themes, displays

| Finding | State |
|---|---|
| Applying a one-presenter theme resets the other presenters, and the Media module then projects nothing | changed |
| Changing font size or dragging the verse box while a verse is live lifts the black screen and changes what is projected | changed |
| Hovering a theme card changes the projector between songs, and can be saved as the real look | changed |
| Freeze does not hold the background (nor static texts, box order or chords) | changed |
| Losing the projector is not recognised in two common cases, and the output lands on the operator's screen | changed |
| A crafted .tptheme can delete the song library | changed |
| Box sources offered in the editor stay empty, or stuck at 0:00, on the projector | changed |
| Slides with {{…}} tokens: a quick second press is lost, and a slow session slide replaces what went live after it | changed |
| Undo of a box move also reverts font, colour and background changes made after it | changed |
| Properties written per drag step or keystroke that redraw unrelated views | changed |

Found on the way and changed with these:

- A one-presenter theme takes nothing from the others any more, on import and export too: an absent presenter used to be filled with the defaults.
- A freeze ends with a clear; media, documents and slides are refused while frozen, as verses and songs already were.
- The output window stays transparent until it is on its display. It was seen over the app at start.
- `BibleContentDigest` hashed JSON whose key order changes between runs, so the same file was sometimes imported twice. It writes the keys sorted.
- The tests put theme folders into the app's real container (`ThemeMedia`, 289 entries on the development Mac). `makeTestManager()` uses a temporary folder. The folders that are there were left alone.

### cantaricrestine.ro

| Severity | Finding | State |
|---|---|---|
| high | Song number moved to the new `numar` field, which the scraper never reads | changed |
| high | Unmarked chorus is read as a verse, and verse labels are duplicated | changed |
| high | A chorus written once plays once: the arrangement does not repeat it after each verse | changed in part: where the page prints the chorus after the second verse only, the order stays as it is written |
| high | Re-run never updates existing songs, and renamed songs become second files | changed |
| high | Two songs with the same title in one book overwrite each other | changed |
| high | Two different songbooks are merged under the name 'Laudati pe Domnul' | changed |
| high | A page that fails to load is skipped without a warning | changed |
| medium | 'Refren:' alone in its own paragraph gives a blank chorus, and the real chorus becomes a verse | changed |
| medium | Labels and verse numbers inside a stanza are left in the projected text | changed |
| medium | Repeat marks stay as text; the format's `repeat` field is never set | changed |
| medium | Identical stanzas are written again instead of being reused in the arrangement | changed |
| medium | The local folder holds about 3,020 duplicate songs from the old catalogue | changed in part: songs the website no longer lists are named in the report; none is deleted |
| medium | Site suffixes and stray dashes remain in titles, and alternative titles are not filled | changed |
| medium | The scraper downloads all PowerPoints by default, although the site restricts bulk archives | changed |
| medium | No stop on 403 or 429, and the user agent imitates a browser | changed |
| low | Titles have no diacritics although the lyrics do | changed |
| low | Label variants left partly or wholly unread | changed |
| low | API fields with a use in the app are dropped or stored where nothing reads them | changed |
| low | The userscript repeats every parser fault and does not pause between pages | changed |

### resursecrestine.ro

| Severity | Finding | State |
|---|---|---|
| high | Repeats of part of a stanza become repeats of the whole stanza | changed |
| high | Repeat counts written x3, x6 or (bis 2) are not read | changed |
| medium | Repeat marks \|: :\|, [: :] and ': /' with a space are not recognised | changed: a closing mark that nothing opened repeats the stanza from its beginning, and is noted in the report |
| high | Verse 1 is lost when an I: line sits directly above it | changed |
| high | The sung order (O:) and information (I:) lines are dropped | changed |
| medium | I: and O: lines end up inside the lyrics | changed |
| high | No Bible reference is ever captured | changed |
| high | Chord songs overwrite or skip each other by title | changed |
| medium | Chord resume downloads every page again before skipping it | changed |
| high | Chords the site does not link are stored as lyric lines | changed |
| high | Text and unlinked chords in a mixed chord line are thrown away, and later columns shift | changed |
| high | Chords on the first line of numbered stanzas and choruses are shifted right | changed |
| high | Blank lines never split chord songs into stanzas | changed |
| medium | Section headings are left as lyrics | changed |
| high | Chord songs have no theme, album, uploader or date | changed |
| medium | The stated key and capo are ignored; the key is guessed from the first linked chord | changed |
| medium | Chord repeats are never turned into the repeat field | changed |
| medium | Titles that start with a digit are never listed | changed |
| medium | A failed or short list goes unnoticed | changed |
| medium | Links between lyrics, chords, sheet music, slides and audio are ignored | changed |
| low | YouTube link is not kept | changed |
| medium | Extra data for lyrics songs is written where the importer does not read it | changed |
| medium | Two sections can get the same id | changed |
| low | Placeholder albums become songbooks | changed |
| low | Translator information stays inside the author name | changed |
| low | Every song is marked Romanian | changed |
| low | Cor sections are called Refren | changed |
| low | Old short addresses are kept, and edited songs are never refreshed | changed |
| low | An empty chord page is written as an empty song | changed |
| medium | The userscript has the same parsing faults and no chord support | changed |

### ebiblia

| Severity | Finding | State |
|---|---|---|
| high | Deuterocanonical books 67-80 are never fetched for six translations | changed |
| high | The fixed chapter table cuts off chapters that exist on the site | changed |
| high | Book numbers past 66 do not match the app's own numbering | changed |
| high | The space before an opening German quotation mark is removed | changed |
| high | Paragraph tags inside a verse are dropped and glue sentences together | changed |
| high | Interlinear glosses in <ro> are not read by the user script | changed |
| high | The .mjs knows 9 codes and has no catalog | changed |
| medium | The .mjs dropped data and checks the .user.js has | changed |
| medium | The .mjs guesses the language wrongly for several translations | changed |
| medium | The about-article parser misreads the table layout | changed |
| medium | Nine translations are named only by their code; some years are missing or differ | changed in part: EDCR has the year of its title, 2019; the website's menu says 2021 |
| medium | Notes attached to headings are lost and their marker stays in the heading | changed |
| medium | Italic words are lost in every verse without red letters or Strong's numbers | changed |
| medium | Cross references to deuterocanonical books come out as 'Book NN' | changed |
| medium | The translation's own book names are ignored | changed |
| medium | Right-to-left translations are marked left-to-right | changed |
| medium | A failed request for the extras loses headings and notes without a trace | changed |
| medium | Strong's numbers without G or H in the interlinears | changed |
| low | Cedilla letters are kept where the site shows comma-below letters | changed |
| low | Footnote markers and their place in the verse are discarded | changed |
| low | HTML entities stay in footnotes and headings of the user script | changed |
| low | runs[] do not join back to the verse text | changed |
| low | Merged verses are not recorded | changed in part: verses merged at the end of a chapter cannot be told without the count of another edition |
| low | Leftover USFM in EDCR headings | changed |
| low | The stressed à of the 1921 edition ("erà", "aveà") was written as ă, 2,307 times | changed: in Bibles à stays; the edition was made again |

The eleven scraper files were replaced by one program with a module per website
(`scrapers/`). Run in full on 2026-12-24: cantaricrestine.ro (31,040 songs listed, 31,040
written), resursecrestine.ro and 49 translations of ebiblia.ro, each verse of which was
compared with the website's own answer. melodia.ro and worshiptogether.com turn programs
away; that is not worked around, and their userscripts save the songs while a person has
the website open. Those two were tried on invented pages, not on the websites, and not in
Safari or Firefox. 21 of ebiblia's 70 translations are marked unpublished there and are
skipped unless they are asked for.

### The song editor, rewritten

`SongEditSession` has the logic and the sheet only draws. Faults of the old one:

| Finding | State |
|---|---|
| Done moved the song's modified date when nothing had been changed | changed |
| A comma typed in a list field vanished | changed |
| ★ copied only the songbook of the arrangement | changed |
| Section labels were numbered over all kinds together | changed |
| The play order of an imported arrangement could be neither seen nor changed | changed: the "Ordinea" row |
| Cancel left the discarded words on the screen, and could end the app after an arrangement had been deleted | changed: the sheet edits a copy |

### From the review of this pass's own changes

| Severity | Finding | State |
|---|---|---|
| medium | Verses picked with ⌘ that have a gap are saved to a session as one unbroken range, so the session projects verses nobody chose | changed |
| medium | A reference with a gap ("Ioan 3:16-18,20"), which is the format the app itself writes, is read in ⌘K as verse 16 to the end of the chapter | changed |
| medium | Switching to a translation that prints the selected verse inside a merged verse drops the selection to verse 1 of the chapter | changed |
| medium | Return in ⌘K with no result is passed on (.ignored) while the panel's Show button behind the palette still has Return as its shortcut | changed |
| medium | The remembered translation is restored only when the Bible module appears, so a window that starts in another section has no Bible in ⌘K | changed |
| medium | The verse list scrolls to a selection only when it changes while the list is on screen, so a verse opened with ⌘K from another module stays out of sight | changed |
| medium | Every publish of the search index while ⌘K is open sends the highlighted row back to the first and folds the expanded sections, although the query did not change | changed |
| low | The list takes "has the keyboard" to mean "the selection came from here", so a cross-reference or the panel's strip selects a verse that is not brought into view | changed |
| low | ⌘↩ and ⌥↩ on a recent passage do nothing, without a word, until the verse index of the translation is ready | changed |
| low | A recent passage is found again by the raw book number of the translation it came from, which opens or projects another book in a translation numbered differently | changed |
| low | The search typed in the translation picker is still there the next time it opens, so the other translations look missing | changed |
| low | The warning that a verse is too long for its box at the current size is gone when not even one verse fits | changed |
| low | ⇧-click on a verse throws the selection away and selects that one verse instead of extending to it | changed |
| high | The "Libraries moved aside" section never appears, so a library that was put aside cannot be brought back from the app | changed |
| medium | An import that holds only sessions, themes or slide decks leaves the sheet on "running" for good | changed |
| medium | The preview of a file that is no longer selected is written over the preview of the selected one | changed |
| medium | Stop does nothing while all songs are being deleted | changed |
| medium | Bringing back a library that still does not open ends with an empty library instead of the one that was in use | changed |
| medium | "Only what is missing (N)" also lists every file the operator did not tick | changed |
| low | Exports to a folder replace existing files without asking | changed |
| low | Stop has no effect on the export of a single Bible, nor on the last Bible of several | changed |
| low | "Restabilește implicit" can leave the standard category "Scrise aici" matching no song | changed |
| low | "Restabilește implicit" throws away the whole result-priority list in one click, with no confirmation and no way back | changed |
| low | "Folosește ca fundal" does nothing and says nothing when the file is gone | changed |
| low | Switching automatic update checks on or off does not redraw the settings page | changed |
| low | The note for "Șterge toate Bibliile" stays at "Se șterg N Biblii…" after the job has ended, failed or been stopped, because deleteBibleModules has no completion like deleteAllSongs has | changed |
| high | In a running session, a click on the row that is already highlighted does not jump | changed |
| high | The history can no longer be exported: the only button that posts `.exportHistory` is never put in the toolbar | changed |
| medium | A session text item that is still fetching live data lands on the projector after the operator has cleared the screen or shown something else | changed |
| medium | The Delete key, new in this version, removes the selected session item at once, with no confirmation and no undo | changed |
| medium | When two custom slides with remote data are shown shortly after each other, the first one stays on the projector and the second, the one the operator asked for last, is dropped | changed |
| medium | After the live item is deleted, deleting or moving another item leaves the runner's gap at the wrong position, and → skips an item | changed |
| medium | With one theme per presenter switched on, the gallery no longer lets the operator choose the presenter | changed |
| low | Stopping a session silences a track the operator started by hand | changed |
| low | Edit Mode (dragging and resizing the boxes in the panel's preview) has no visible control any more | changed |
| high | Deleting the selected song in another window closes this window's open new-song editor and discards what was typed, with no question | changed |
| medium | Opening the editor on a song whose alternate title or theme contains a comma splits that entry into pieces, without anyone typing in the field | changed |
| medium | The reorder handle drags the section's UUID as plain text, and most of each card is a text editor that accepts dropped text, so a drop there puts the UUID into the lyrics | changed |
| medium | The ★ button writes the song without asking `SongEditing.refusesChange`, although the editor in another window now holds its own copy and stores the whole song at Done | changed |
| medium | `songCollectionFilter` keeps the id of a collection that no longer exists, so the list stays empty while its menu reads "All Collections" | changed |
| medium | "Versiune nouă" now copies the arrangement that is shown, but leaves out its own facts and its repeat style | changed |
| medium | Making an arrangement without own facts the original takes old hidden values it still carries, instead of the original's facts shown in the form | changed |
| low | While any library job runs, the list can no longer be filtered to a collection | changed |
| low | Only opening the "Ordinea" popover changes a song whose stored arrangement equals its section order | changed |
| low | A fact cleared on the original comes back when another arrangement is made the original in the same editing session | changed |
| low | A new arrangement can get the same shown name as an existing one, which HEAD's `addVersion` avoided | changed |
| low | Chords in one section switch all sections to bracket editing, so literal [text] in a verse without chords becomes a chord at the first keystroke | changed |
| low | Return no longer starts a new line in the song's notes | changed |

### From the review of the new output

Four readers went through the new output, themes and display code, and a second one
tried each finding again.

| Severity | Finding | State |
|---|---|---|
| high | With "when a display is disconnected: move to another screen", connecting any extra display takes the running output off the projector | changed |
| high | A GIF from the library is blank on the projector after an app restart: the output re-opens the file after its security scope was closed | changed |
| medium | What was hidden with ⌘⎋ comes back on the projector when the next slide is shown | changed |
| medium | An output hidden with ⌘⎋ is shown again by a display change, over the operator's app | changed |
| medium | A session's blank item does not cancel a slide that is still resolving when the output is already black: the slide lifts the black seconds later | changed |
| medium | A slide that resolves after its display was lost puts the output over the app and over the question that asks what to do | changed |
| medium | Correcting the text of the session's current item projects it, even when the output is cleared, black, hidden or shows something else | changed |
| medium | After the live song is edited or split differently, → in the session jumps back or skips a slide: the runner keeps the old slide number | changed |
| medium | With the "Media (live)" box hidden or deleted in the stored media layout, photos, videos and PDFs show nothing on the projector | changed |
| low | A PDF exported again over the same file keeps its old number of pages in a session, so its new last pages are never reached | changed |
| low | With nothing live, ⌘⎋ takes the theme's background off the projector, but it comes back by itself | changed |
| low | → after a selection with a gap repeats verses or goes back to ones before the last shown | changed |
| high | commonLayout(for:) always sets layout.text to nil, also when the layout comes from the common theme and that theme holds text settings of its own for this presenter | changed |
| high | With one theme for all, putting on a theme that holds only some presenters replaces the common text settings and the common background for the presenters it does not hold | changed |
| medium | Without a common theme, or with one that lacks the presenter, taking a presenter off its own theme keeps that theme's boxes and background and drops only its text | changed |
| medium | Media layouts stored by the old version with the live media box removed or hidden projected photos, PDF pages and videos full screen | changed |
| medium | Saving "Doar X" in per-presenter mode marks the presenter as wearing the new theme but does not give its layout the theme's text and background, so it still follows the common ones | changed |
| medium | copyProfile copies the own text settings and own background of a presenter that wears its own theme to one without an assignment | changed |
| low | A theme cannot be deleted because of assignments that are kept while the per-presenter mode is off, although no presenter wears it and that mode has no way to clear the assignment | changed |
| low | Importing a newer package of a theme overwrites its media file in place, although other themes, the current look and undo steps may point to that same file | changed |
| low | Undo puts back the ids of themes that were deleted in the meantime, so a presenter is assigned to a theme that does not exist | changed |
| low | When a package of the old version has no file for a picture it names, the picture is dropped without being listed in lastThemeImportSkippedAssets | changed |
| low | pm_backgroundImagePath of the old version is read as a fallback but never removed, so an old background can come back at a later start | changed |
| high | On the preview card and in the theme editor, a photo background with another aspect ratio than the display moves every box away from its place | changed |
| medium | Black no longer hides the output at once: a box with a delay or duration of its own stays readable on top of the black for that long | changed |
| medium | If the live media box of the Media layout is hidden or was deleted, a photo, video or PDF that is shown does not appear at all | changed |
| medium | A GIF from the library is blank on the card and in the Media detail pane after a relaunch: it is opened from its URL without access to the file, never retried, and the picture that is already there is ignored | changed |
| medium | Black takes the live video view, decorative videos, logos and the background down and builds them again | changed |
| medium | Until something has been shown for the first time, the background on the projector is that of the presenter being edited, so clicking through the app's modules changes what people see | changed |
| low | On the operator's card, choosing another verse or slide makes a box with its own delay or duration disappear and return late | changed |
| low | While a video is selected in Media, its thumbnail is decoded again and the preview card is redrawn about five times a second; the same happens for every step of a zoom or pan | changed |
| low | A theme saved by an older version with a .wmv, .mpg or similar video as common background shows no background, because the stored media type is now trusted instead of being read from the file | changed |
| low | With a theme that has no background, lifting the black leaves the display black behind the text for the length of the appear effect, although nothing is appearing | changed |
| low | With nothing chosen in a module, the preview card no longer shows the fixed texts and clocks of the layout, so Edit Mode there moves empty frames | changed |
| high | ⌘+ / ⌘− / ⌘0 change the main box of the presenter being EDITED, not of the one on the projector | changed |
| medium | With the chord chart on the output, ⌘+ / ⌘− / ⌘0 change a box that is not drawn | changed |
| medium | 'Copiază aspectul de la' from a presenter that wears its own theme also copies its private text settings | changed |
| medium | A GIF of the library is blank in the Media preview pane and in the Media panel's card before it is shown, for any GIF imported in an earlier run of the app | changed |
| medium | With the live media box hidden or deleted in the Media layout, Show puts nothing on the projector while the app says LIVE | changed |
| medium | ⌘0 no longer undoes an enlargement stored by the old ⌘+ or made in the Text tab: it does nothing when the main box has no size of its own | not a fault: ⌘0 goes back to the size of the theme, on purpose |
| low | The Edit Mode button lights up but shows no handles whenever the card draws a presenter other than the edited one, and never shows any in the large Media preview | changed |

Found while these were changed:

- A view keeps the TYPE of the transition it was inserted with. The effects had types of their own, so a slide that was cleared went as slides change. All of them are one modifier now (`SlideEffect`).
- 943 sections in 704 of the 73 397 songs have no words: a "Refren" with nothing under it, an intro of chords. Each was a slide with nothing on it. They are left out of the slides unless the chords are drawn, and stay in the editor and in exports.
- `combineThemes` read the base theme before it was known.

### From the second review

The corrections above were read once more against the code, each finding by a reader who
had not made the change. It found 15 faults, most of them made by the corrections.

| Severity | Finding | State |
|---|---|---|
| high | Replace with a corrected file deleted the arrangements the file does not have | changed: `KnownSong.places(of:)` |
| high | Two arrangements of a file with the same words were both written into one of the library's | changed: each place is given once |
| high | An import that replaced the open song put the window back on its first slide, and → projected the second | changed |
| high | After ⌘⎋, "Move the presentation there", "Black" and the Screens menu showed nothing | changed |
| medium | A projector connected after the app was started did not take the output from the laptop | changed |
| medium | A slide whose text arrived on a frozen output counted as on its way for good, and a later correction of it projected it | changed |
| medium | A session row that had been matched by its title kept the wrong song after the right one was imported | changed |
| medium | A slide with chords and no words counted as nothing selected, and → went back to the second slide | changed: the selection is a slide or nil |
| low | A correction was lost when black was pressed while its text was being filled in | changed |
| low | The output and the session found an edited slide by different rules | changed: `place(of:)` for both |
| low | With Edit Mode left on, the card in Sessions did not show what was live | changed |
| low | With a photo on the output, ⌘+ changed a box that nobody saw | changed |
| low | "Back to the common theme" was offered to presenters that wear it | changed |
| low | Titles, authors and numbers of the arrangements that stay were lost to the search after Replace | changed |
| low | An item that could not be saved stayed in the running order | changed |

Found while these were changed:

- The facts under a song (songbook, theme, style, language) were searched for as words, and the words of a song do not have them: a click found nothing. They are filters now.
- The index on the history was declared and never made in a history that existed already. Tried in a small program; the app makes it.
- A closing repeat mark without an opening one stood in the lyrics of the websites' songs.
- A theme or session file was compared with the first one of its name in the library only. With another of that name before it, every import of the same file added one more. The rule against that had been written for songs, in a function that nothing called.
- A song that stands in two books and was written over by the file of one of them lost the other book again. It is carried over (`SongPlace.keep`).

### From the third review

What the second review had led to was read by one more reader, with nothing but the
difference and the code. Seven faults:

| Severity | Finding | State |
|---|---|---|
| high | Verses that begin alike: with that line corrected in the live one, the output went to the first of them | changed: a slide is found by the key of its part (see below) |
| high | Replace with a corrected file wrote a long arrangement over the short one that is contained in it | changed: the most alike of all pairs is given first |
| high | With "Confirm before deleting" off, "Delete" on a slide removed its whole section without a question | changed: always asked |
| medium | A library brought back that did not open: the one in use opened, and the message said that the app had started with an empty one | changed |
| medium | A line corrected in an arrangement that is not the song itself was found by its old words, and not by the new ones | changed: the search text is made from the rows |
| medium | The first book and number of a song were lost under Replace with the file of another book, or with a file that names none | changed |
| medium | The number in a second book was dropped when its file added chords or an arrangement | changed |

Two readers then went over these changes, and two more tried to refute what they found.
Ten findings, none refuted. Most had one cause each, and that was changed instead of the
single cases:

| Severity | Finding | State |
|---|---|---|
| high | Replace with a file that holds the short words twice (in G and in D) wrote the second over the long arrangement | changed |
| medium | Replace with a file that has the arrangements in another order: a session row for one projected the words of another | changed: there is one way to write over a song now, and it goes by the arrangement, not by its number |
| medium | Chords for several arrangements were given to the first one, the next import gave them to the second | changed: `SongMatch.known(_, missing:, chords:)` |
| medium | A second book was gone from the song after the second edit, for the original had themes of its own by then | changed |
| medium | A number was lost to a file of the same book without one | changed |
| medium | With two verses changed in order, the output went to the verse that ends alike | changed |
| medium | With a line added before the second chorus, the first one was taken for it, and → went back a verse | changed |
| low | The list went on showing the old first line of a song after its correction by import | changed |
| low | A corrected slide was taken for another one of the same verse | changed |
| low | With one written-out chorus deleted, the next was taken for the live one | changed |

Labels, numbers and words of a slide all change with an edit or are there twice. The key
of its part does not, and a chorus is told from its repeat by what is sung before it
(`SlidePlace`).

Two more readers, on the result of that. Ten findings, none refuted; five were older than
this pass:

| Severity | Finding | State |
|---|---|---|
| high | A file with chords, typed without diacritics, put its own spelling over the words of the library, under "Add as arrangement" too | changed: `SongLineEditing.puttingChords` takes the chords only |
| medium | The same import dropped the second language of every line | changed, with it |
| medium | Replace with two corrected files of one song: only the first one replaced its arrangement, the second was added as another | changed: the run remembers the arrangements it wrote, not the song |
| medium | "Keep both" into a collection, twice: about half of the songs were there twice | changed: the songs of that collection are compared first |
| low | Chords came without their key, and could not be transposed, or from the wrong key | changed: key, capo, tempo and time signature come with them |
| high | After Replace with a file that has a verse less, the live slide was taken for the one after it, and → left a verse out | changed: after an import a slide is found by its words (`forgetPart`) |
| high | "Lines per slide" raised with a slide on the output: → left out the lines between | changed: the output is cut anew with the setting (`LiveSongSplit`) |
| medium | The verse before the live chorus deleted: the last chorus was taken for it | changed: a chorus is known by how many times it was sung before |
| medium | The live verse deleted in the filmstrip: the output went on to the next, the panel to the first slide | changed |
| low | "Lines per slide" down and up again moved the selection a slide back | changed |

And two more on that. Nine findings, none refuted:

| Severity | Finding | State |
|---|---|---|
| high | A song from before there were arrangements, its chorus written out under one name: → after the first chorus went to the next item | changed (it came with the round before) |
| high | Of two arrangements with the same lines in another order, a corrected file replaced the wrong one | changed: the order of the parts decides between them |
| medium | Replace with a file that has only the licence number in common, mostly a translation, wrote it over the song | changed: it is added |
| medium | Chords for words that are there: a line of chords alone (a turnaround) was left out | changed; where chords are not drawn such a line is no empty line on the slide any more |
| medium | The live chorus deleted: the output went a verse too far | changed: what is sung after the part before it |
| medium | The first verse deleted: the output went to a verse with a line in common | changed, with it |
| medium | After Replace with a file that has a verse less, the live chorus was taken for another one | changed: the one with the same verse after it |
| low | A shorter file earlier in the folder took the row of the long arrangement | changed: under Replace the files that go best come first |
| low | The session panel said "slide 5/3" after the split was changed | changed |

What the first run of all the tests found besides expectations that were out of date:

| Severity | Finding | State |
|---|---|---|
| high | The songs of a collection could not be exported to a folder: SwiftData refuses sorted identifiers while pending changes are included, and the reason stood only in the note at the foot of the window (since commit `6405500`, never published) | changed |
| medium | A song of two or three lines, one of them corrected, was added as a second song | changed: with the same title, a line that is not the title counts |
| low | "John 3:16,99999999999999999999" put a verse with that number into the reference | changed |

A seventh review, over deletion, the import, the files written, and what SwiftUI does not run. All
findings were confirmed by a second reader:

| Severity | Finding | State |
|---|---|---|
| high | A collection with a song that is in a songbook could not be deleted: Core Data refuses the batch delete, and the reason stood only in the note at the foot of the window. In 1.0.1-beta.4 and before too | changed: the songs go first, batch by batch, with progress and Stop |
| high | "Delete all songs" was refused the same way and then took the songbook from every song | changed: in the order songs, collections, songbooks, and it stops at the first that is refused |
| high | Two short songs called "Aleluia" that share the line "Aleluia, aleluia" became one, and under Replace one was written over the other | changed: a line has to have three different words to be evidence |
| high | A logo or picture box did not appear on the output: the task that reads its file does not run on a view that is still empty | changed |
| medium | A video background had no picture on the preview card, for the same reason | changed |
| medium | A session song was looked for by its licence number alone: its translation has the same one, and "0" matched any song without a number | changed: the one that is called the same first |
| medium | The last part deleted while it was live: the output went back to the second verse | changed |
| medium | After Replace with a longer file, the live last chorus was taken for the new last one | changed |
| medium | The order "best fit first" under Replace held within 400 files only | changed: what is only like a song here is written after all the others |
| medium | Two arrangements with the same words, in G and in D, changed places under Replace | changed: told apart by chords, key and name |
| medium | A shorter song of another collection was taken for the one the file is a correction of | changed |
| medium | An arrangement without an author of its own came back from an export with "own facts" and none | changed: the file says it either way |
| medium | Songs and collections whose name begins with a dot were exported as hidden files; one without a title as ".tpsong" | changed |
| medium | Exporting or importing a theme with a video copied it on the main thread | changed |
| medium | "Import themes…" in the theme editor's menu did nothing | changed: the import opens over the editor |
| low | A MySword or MyBible module that was written with a journal was refused | changed: read without one when none may be made beside it |
| low | Bars and dashes of a line of chords were projected where the chords are not drawn | changed |
| low | The chords for an intro without words were dropped | changed |
| low | An export of several collections came back as one, with their names as themes and tags | changed: the file names its collection, and the import has a switch for it |
| low | The file of a session was written in place, and its name had the date in Greenwich time | changed |
| low | The ending of a theme could be deleted in the save panel | changed |
| low | Excel showed the history of a computer with a decimal comma in one column, with wrong letters | changed: separator by region, and the mark of UTF-8 |
| low | "Add Item" in the toolbar of the sessions did nothing while the composer was open | changed: its search field takes the keyboard |

The large-library tests (53 714 songs, 70 Bibles) found one more: the first line of six songs was cut
at another letter by the catalogue than by the walk, which count letters differently. Changed.

An eighth review, over what the seventh changed. All findings were confirmed by a second reader:

| Severity | Finding | State |
|---|---|---|
| high | Under Replace an arrangement was left out without a word when the search for the song and the search for its arrangement disagreed | changed: both give out places by chords and kinship first |
| high | A file with the words in G and in D, over a library that has D: D was added a second time and G was lost | changed, for the same reason |
| high | Of two songs of one collection the one with the lower id was replaced when they were within 5 % of each other, though the other was word for word the same | changed: the margin is only for another collection |
| medium | Two songs that share their title line and "Aleluia, aleluia" were taken for one | changed: the title is no evidence |
| medium | A song of another collection was replaced in the place of the one in the collection the file is for | changed |
| medium | Two songs with the same words in two keys both became the first file under Replace | changed |
| medium | A song moved out of a collection while that collection was being deleted was deleted with it | changed: asked for again with every batch |
| medium | Stop in the middle of a collection said "0 deleted" after thousands of songs were gone | changed: the note names them |
| medium | Quitting while themes were imported lost every theme change since the import began | changed: written before the app ends |
| medium | A session took the translation of a song for the song, when the right one was there without a licence number | changed: name and number, then name, then number |
| low | After Stop, a file with songs that were held back was shown as imported | changed |
| low | A theme deleted while its package was imported took the files that had just been copied | changed |
| low | Quitting during a theme export left no file and no message | changed: the export is a job in the strip, and the app ends after it |
| low | After an edit that removed an earlier play of a part, the live output passed over a verse | changed |
| low | "Add Item" took the keyboard to the composer behind the open ⌘K palette | changed: the palette closes |
| low | With two languages on, a part with words only in the translation was no slide | changed |
| low | Any two titles in Cyrillic were taken for the same one | changed: letters of every script are compared |
| low | A live part that came after a part of chords only, once deleted, went back to one that shares a line with it | changed |

Romanian letters. 23 254 of the 73 397 song files of a real library held ş or ţ (with a cedilla) where Romanian
has ș and ț (with a comma), 12 457 of them beside the right ones. Files are now read with `RomanianLetters`, the editor saves with it,
and Settings ▸ Files has "Correct" for what is in the library already.

### Found by using the redesigned app

On a copy with 53,714 songs and 70 Bibles, 2026-12-24.

- **Slides of another song.** The rows of a wall of slides had the same ids in every
  section, so the page kept cards of the song opened before, and in a service a song's
  cards stood under a passage. The ids carry the part and the song now.
- **Files from Finder opened windows.** SwiftUI answered the open event with a main
  window for every file: two files made two hidden windows and a freeze of 5.9 s.
  `OpenFileRouter` takes the Apple event itself.
- **Slides cut for the laptop.** With no display for the output, cards, the fitting of
  verses and the look editor went by the laptop's proportions. They go by the last
  display there was, or 1920×1080 (`OutputDisplays.picture`).
- **"On screen" with no screen.** A slide that nobody could see was marked in red. It
  says "Shown", in amber.
- **⌘K took a verse for a file.** Typing the whole name of a picture put verses with those
  words first, and ⏎ took one. A file or service whose name begins with the words goes
  before them.
- **The search field lay over the sidebar.** The toolbar belonged to the split view; it
  belongs to the content.
- **A sidebar of 140 points.** macOS had kept the width of an earlier version and set it
  without asking for the narrowest one. Such widths are dropped at launch.
- **"Edit look…" did nothing in front of another window.** It was a notification that
  only a main window heard.
- **Lines of old PowerPoint songs run together.** Earlier versions read a stanza of a
  `.ppt` as one line and left the file's line breaks (U+000B) in it: 10,825 parts in the
  copy. `SongSection.lines` separates them when they are read, and Settings ▸ Files
  ▸ Correct writes them so. Stanzas that such a version put into one part stay
  together until the file is imported again with "Replace".
- The dock showed the options of songs beside the Bible when a song came next; the number
  of lines on a slide was hidden with its label; the settings opened as far down as the
  page before; titles that begin with a dash or a quotation mark stood before the A; the
  sign of Presentations does not exist on macOS and was an empty square.

### From the review of the redesigned pages

Five readers, 2026-12-24, before any of it was published: 64 findings, some of them twice.

What comes next:

- **Lines sung twice or left out after a new cut.** With "Lines on a slide" changed, the
  next slide was counted from the live slide's number in the new cut, while the screen
  still showed the old one. `[SongSlide].following(_:)` looks for the first slide with a
  line that was not sung.
- **Passages of a service had no place of their own.** `SessionRunner.slidePosition` found
  a song again and kept a bare number for a passage. `stand(in:)` finds both.
- **A slide chosen in a service** was kept as a number, and other words were next after an
  edit. `Cues` keeps the slide itself.
- **Two passages of a chapter with equally many verses** shared one cut: the key of
  `VerseSlideCache` had no verse numbers.
- **After a black or a sound of a service** the slide under it still decided what follows.
- **An item whose song or file is gone** moved the service there with nothing shown. It is
  refused with a notice, and its menu items are disabled.
- **Replacing a service that runs** from a file left the runner with an item number.
  Items that are still in the file keep their identity.
- **The order of own slides and files** was a copy: moved, new and deleted ones did not
  reach it, and choosing a slide elsewhere took the neighbours of the live one away.
- **Another translation** set a verse of another book as next, or the verse the reading
  began at, and marked the first verse where none was marked.
- "Show now" of a song's menu showed the original instead of the open arrangement; choosing
  another arrangement left the first slide of the earlier one as next; the keys of the
  parts counted from the start of the song after "Hide text" and beside a service.

The screen:

- **The first projector stayed empty** when a slide had been shown before it was connected:
  the output was held on the laptop, and the next slide covered the app.
- **"Show again" allowed covering the app** for good, also with a projector connected.
- **"Hide text" moved the background** to another display.
- **A correction was lost under "Hide text"**: the old words came back.
- **H and Escape put a slide on the projector** after everything had been cleared.
- **Sound of a video under a hidden output**, and a paused video that started with a later
  black. A video at its end did not play again.
- **"Put on the screen"** did not take back "Take off the screen".
- **The interlinear switch** reached the projector at once, also a frozen one. It is part of
  the look that was shown.
- **A look was given to the wrong presenter**, that of the last dock instead of its own.

Pages and commands:

- **Ticks lost in the import sheet**: "Add files…" scanned everything again and ticked all
  of it.
- **Escape in Settings, the shortcuts sheet and the import sheet** hid the text on the
  projector. It belongs to the window in front.
- **Menu commands with another window in front**, or with no main window, reached nobody. The main window comes
  forward, or is opened.
- ⌘O and the side buttons of the search acted on the hits of the words before; ⌘O was
  missing for services, books and chapters; deleted songs stayed among the recent ones.
- A double click on a song card never showed the song; list and cards could not be switched
  with a song open; the cards lost their place; a new song was not opened from another page;
  a song asked for from elsewhere stayed hidden by the filters.
- The key of an arrangement without facts of its own came from the file; parts without
  words were called "not in the order"; the editor numbered verses in another order than
  the page; asking for a part of a song that was being edited did nothing.
- Own slides were in no list of the history, and "Export…" wrote all of it whatever period
  was open. "Move left/right" did nothing with a filter on, "Show all" kept the filter, and
  the dots of a media file had no "Show now".
- "All services" did nothing inside a past service; a verse past the end of its chapter was
  offered; two settings of the book grid were offered for the list; the note about a restart
  went away with the tab; every main window told about a recovered library.

### From the check of those corrections

The same readers, on what had been written against the 64 findings. Several of these
came with the corrections themselves:

- **The slide over the app with a projector connected.** The remembered display was the
  laptop's; the output took it and covered the window. It is passed over while there is
  another one, unless it was chosen in the menu "Room".
- **Hidden words moved the background.** With the words hidden the output counted as
  unused, and a display connected meanwhile took it. `OutputDisplays.update` is told that
  something is still there.
- **A row became the whole page by being looked at.** `cues.reorder(_:)` replaced the row
  of a filtered list, or of one file from the search, with everything on the page.
  `reorder(_:was:)` changes the order only.
- **A sound followed itself.** Among pictures a sound was a step like any other: the
  picture stayed, so what followed was the sound again.
- **A slide that could not be shown changed what stands beside the live one.** The row was
  set before `present`; it is put back when that fails.
- **After black in a service "Show again" went back in the running order.** The runner
  keeps that it stood at a silent item (`staysAtSilentItem`).
- **A service that lost its item started from a number.** It goes on after the last of
  the items before it that is still there.
- **⌘I replaced an import whose files were already chosen.** A window with a sheet comes
  to the front, and that is all.
- **The editor of a song asked for again stayed at its part.** `session.asked` counts up.
- **The history divided a day by the recorder's sessions,** which are one song or one
  chapter each. It is divided by an hour without anything on the screen.

### From the critique of the pictures

A reader who saw only pictures of the running app, 30 points:

- **One sign with three meanings.** "2×" was the arrangements of a song, the way a repeat
  is written, and how often a part is sung. A stack sign with a number; an example of the
  finished line; "Sung 2 times".
- **Blue on things that are not next**: the open page in the sidebar, the part being
  edited, switches and sliders. All grey or ink; windows are tinted with
  `Palette.control`.
- **The search moved its buttons with every row,** and what was added was said for two and
  a half seconds. Picture, facts and buttons have fixed heights; the foot keeps what was
  added last, with "Undo".
- **Eight songs with one title were eight equal rows.** The second line has the book, the
  number, the author, and the first line without the title.
- **"predica" found Ecclesiastes before the songs called so.** The name of a book alone
  comes after songs with it in the title, except on the Bible page.
- **Corners of hidden boxes lay over the chosen one in the look editor,** and a drag took
  them. Only the chosen box has corners.
- **Two places called "Text" in the inspector,** and "Background" on both sides. The panel
  at the left chooses, the inspector shows.
- **The arrangement was chosen behind a sign without words,** far from the order it
  changes. It stands over the order; "Verified" has its word.
- **Books had two names,** "Geneza" in the list and "Genesis" in the history beside it.
  References follow the setting for the names of books.
- **"New slide" three times on an empty page,** a count that contradicted the list, file
  names cut at the end that tells them apart.

### From using the redesigned app again

- **The search button was not in the toolbar.** A `Spacer` in the label of a customizable
  `ToolbarItem(id:)` makes SwiftUI take the whole item for a flexible space. The label is
  stretched with a frame instead.
- **The sidebar was 140 wide, not 200.** `navigationSplitViewColumnWidth` is only seen as the
  last modifier of the column; it stood under `.toolbar(removing:)`.
- **A song opened from elsewhere was not in view.** The list moved to it with an animation
  that ended a thousandth short, which is fifty rows of 53,714. Longer ways are jumped.
- **"#" over the songs with Z.** After a jump the table keeps the floating heading of the
  rows it last passed. It is told to look again.
- **"Click to edit Master title style" in 5,961 songs** imported from PowerPoint by earlier
  versions, and the line one collection leaves in empty boxes. Settings > Files > Correct
  takes them out, with the parts that held nothing else (`TemplateText`).
- **646 verses for a word none of them has.** Two mistakes were allowed from seven letters
  on, wherever they were: "predica" found "ridica". The first letter has to be right then.
- **The title bar was lighter than all that is under it, and in Settings the rows showed
  through it.** Every window has it on the ground of the lists (`windowGrounds()`).
- **The last cross reference of a verse was cut in two** in a line that scrolls; they wrap.
- **Two headings with the same day in the history** when its parts lie more than an hour
  apart: such a day has its hours beside it.
- **The look editor opened on a hidden box.** It opens on the first one that is seen.
- **The pages of the settings began under their toolbar.** A tab that is opened later is
  laid out before it knows of the bar, 80 points too high. Its place is set when it opens;
  `defaultScrollAnchor` does not change it.

### From sending a stream to a server on the same Mac

- **The app ended when a film or a song with sound was played while a stream ran, or with
  the Live or Sound page open.** The functions `SoundTap` gives to the player stood in a
  function of the main actor and belonged to it as well. The player calls them on a thread
  of its own, which Swift ends the app for. They are made apart from it now, and
  `whatAPlayerPlaysReachesTheMixer` plays a file through a real player, with two channels
  and with six. Released with 1.0.1-beta.5.
- **The stream stood still, and the app with it, 80 seconds into a film that began again and
  again.** Samples of the threads: Core Image waited for a drawing that did not end, and the
  main thread for the part of the Mac that turned the same film into another kind of picture
  for the small views. It came once in eight rounds in the app and not in 66 outside of it,
  so what macOS does there is not known. Changed: films are read as the decoder makes them
  and nothing is turned (`VideoPicture`, also for the small views); and a watch beside the
  stream gives a drawing two seconds, then leaves everything that waits for it behind and
  goes on with other queues, another context, other memory and new pictures of the film
  (`StreamEngine.startAnewIfStuck`). In `theStreamGoesOnWhenADrawingDoesNotEnd` the
  graphics chip is made to wait for something that does not come. The viewers see one
  picture for those two seconds. Released with 1.0.1-beta.5.
- **Of a wide and an upright destination that went on the air together, only one did.** Each
  line said so when it began, and what nobody was sent was put away at once: the picture of
  the line that was still to begin. It connected, had nothing to send, closed, and tried
  again for ever, without a reason on its card. `Broadcast` says it once now, when all of
  them have begun; the studio works out from who is there which pictures are drawn; and a
  line that gets no picture says why. Released with 1.0.1-beta.5.
- **Small pictures of a slide broke their lines where the screen did not.** Apple's typefaces
  are wider in small sizes (at 7 points a quarter wider than at 72), and each picture
  was set in its own size. `SlideFont` keeps the cut of the size that is set for a screen of
  1080 points. Compared pixel by pixel in five typefaces and three sizes, the picture on a
  screen of that height is the one it was.
- **"Shrink to fit" measured every typeface but the system's in its regular face**, also when
  it was drawn in bold: Georgia Bold is 16 % wider. The words above which chords stand were
  measured and drawn that way too. Drawing and measuring take the same font now.
- A line on the same Mac "loses data" whenever something else needs the processor. macOS
  sends the last segment again when an answer is late, and nothing was lost: on such a line
  it is not counted, and on others it is said when three of the last five measurements say so.
- **The window of a screen could be dragged to two points**, and had that size again after a
  start: an `NSHostingView` that is the content of a window takes its smallest size away. It
  is one view deeper now, and macOS gives a window that was kept that small its smallest size.
- "Cancel" in the sheet for a new destination left one behind, without a key.
- **A film that is repeated stood for a moment at every round, and beside a camera for half
  a second**, in the hall as well: it stopped at its end and was started anew, and macOS lets
  go of the sound in between. Only set back, it still lost 130 ms at every round, and 400
  while the mixer listened to it: received on the test server, the sound of a film of ten
  seconds was away for 0.4 s in every round. The film stands in what is played many times now,
  one after the other (`FilmRounds`). Measured over a round of 10 s: 10.39 s before, 10.001 now.
- **A film taken with a telephone held upright lay on its side** on the stream, in the small
  pictures of the app and on the page of the file, and stood upright only in the hall: it is
  stored on its side, and only a player view turns it. Old films with pixels that are not
  square came out too narrow in the same places.
- Two films at once, one in the Room and one on a screen of its own, took the place of each
  other in the small pictures with every picture, and neither was seen there.
- A film alone on a screen that goes on by itself faded and was loaded anew after each round.
- "On the picture" in the results of a poll was cut off at every width of the chat.
- The keys for music and Control Center could stop the film of the hall, and the button in the
  app went on saying "Pause".
- "End the stream and quit" cut the lines without telling the platforms, and with a recording
  running the app did not wait for a file that was being exported.
- Sound that came more than 0.12 s late was thrown away by the mixer. On a Mac that was too busy
  for a moment, a film falls behind and stays behind: heard late in the hall, not at all on the
  stream until it was over. It is put after its place now, and goes back when it is in time.
- What a player reads before a film runs was put into the mix at one and the same place: the
  first tenths of a second of its sound were a mixture on the stream.
- Songs went on into the mix while nobody streamed, recorded or looked at the levels: up to three
  seconds of an old one were at the beginning of the next recording.
- Quit just after a recording was stopped, the app was gone before the end of the file was written.
- A film macOS cannot play stood black on a screen of its own, without a word.
- Escape, ⌘B and ⌘F repeated while they were held: the words, the black and the freeze went on
  and off at the speed of the key repeat, and stayed as the last one left them.
- The question about a lost display had four answers, and macOS draws three: "End the
  presentation" was never seen, and none of the three had a key.
- The question about a new or a lost display had Return on "move the presentation". Return is
  also a key for the next slide: pressed for that, it took the picture off the projector or put
  it over the app.
- After something was typed into a filter and a slide clicked, the field kept the keyboard:
  Space, Return and the arrows did not reach the output (Bible, Presentations, Media).
- Return in "Filter files" of the import started the import of everything that was ticked.
- Escape in a text of a service threw away what had been written.
- Tab left the search over everything for the field of the page behind it; from there Escape
  did not close the search.
- On the page of an opened song the keys that stand on the parts (1, C, G, P) did nothing.
- In the window of the page Live, Escape did not hide the words. In the window with the look of
  one slide, ⌥⌘+ changed the letters of all presentations.
- ⌘L did nothing on pages without a filter field, commands under a sheet were dropped without a
  sign, and "Put on the screen" said that there is no display where nobody saw it.
- `mkv`, `webm`, `wmv` and `wma` were taken into the library though macOS has no reader for
  them; they stood black on the screen and nothing said why. The import refuses them with the
  way out (convert to MP4), and a film that is there already and cannot be played says so.
- The first look at the Cameras page held everything up for two seconds, and the film with
  it: asking for the list of cameras starts services of macOS, and that was done on the main
  thread.
- A stream that began in the same moment as a recording ended could be left without an
  encoder: whether anybody still takes the pictures was asked before, and not when it was
  let go.
- "Record", when it asked for a folder, and "Open a file…" ran their panel as a dialog: until
  it was answered, nothing could be put on the screen. Both panels stand beside the app now
  (`NSSavePanel.answered`).
- The levels on the Live and Sound pages were read under the lock the mixer holds while it
  computes: opening the Live page beside a film took 2.8 seconds in a Debug build. The mixer
  leaves a copy of them after every block.
- A film on the screen had two sets of controls in the output column, under its picture and
  further down. The second one is there for a sound, or for a video that is not on the
  screen; "Start again at the end" and the volume went to the first.
- A click that could not be followed ("Media file not available") left a notice that stood
  until it was closed. Two of them covered the numbers of the stream. They leave after eight
  seconds; what was lost, a save for one, stays.
- **All the stanzas of a song in one part**: 2,198 songs of the library that was looked at,
  most of them read from PowerPoint by earlier versions. The slides began in one stanza and
  ended in the next. "Correct" separates them where their numbers go 1, 2, 3 without a gap
  (`StanzaSplit`: 2,172 of them), and makes lines that end every stanza the chorus. The
  other 26 are outlines of sermons, sheets of chords, and songs whose numbers have a gap.
- **After an update the app could stand still at its start, without a window.** It read the
  key of every stream, and the password of every network camera, on the main thread. macOS
  asks the person whether a new version of an app may read what an old one wrote, and
  the app waited for the answer. Now it only looks whether they are there, for which
  macOS does not ask, and reads them off the main thread when they are used.
- **A photo, a page of a file or a video that stood on the screen when the stream began was
  not in it**, only the background was, until something else was painted. Such a slide has
  no words, and `ImageRenderer`, asked to draw nothing, gives the picture it drew before:
  that was the background, and it lay over the slide.

### From the redesign of the right side

- While macOS asked whether the app may read the key of a stream, which it does after every update, the
  destination said "Connecting…" and nothing else. "End the stream" did not end that wait: the encoders went
  on, and "Go live" did nothing for that destination until the question was answered. The wait ends with the
  stream (`StreamKeys.wanted`), and the card says what it waits for
- Several of these questions at once stood on the threads all tasks share. They are asked on a queue

- A Mac that mixes the sound slower than it goes fell behind by more and more. On a Mac with a load of 267
  the sound of the stream stood at 138 seconds when its pictures were at 290. What is more than half a second
  late is silent now, and "This Mac is too busy" counts it (`SoundMixer.missed`)

### From using Live and Sound in a narrow window

- **The window stood still with the chat open at 1100 wide.** `MainControlView` measured the row of page, chat and output with `onGeometryChange`, which says the width the content takes. The bar at the foot needed more than the
  page had, so the row was wider than the window, `RightSide.Room` found room for the column, the bar went, the row was narrow again, and so on. `Stage`, the song cards, Live's own window and the bar had the same measure. All five
  take `onWidthGiven` now, and the bar begins narrow. `aRowThatIsTooWideSaysTheWidthItWasGiven`, `theBarFitsInTheLeastItIsLeft`.
- The name under the upright picture was cut to "Up…" beside the chat. Where it does not fit beside its buttons, the button for the window goes: it is in the menu too.
- The mix had two arrows side by side, one for the headphones and one that opens the line. Which headphones is a row in the opened line now.
- In German the state in the narrow bar ("Vom Bildschirm genommen", 186 wide) pushed the button of the Room under the chat. The state gives way there. The names of the live and the next slide are in a tooltip.
- With two warnings at once the line under the title of Live cut the time on the air. Where not all fits, the speed and the viewers go, which are on the cards too (`LiveFacts`).
- On the page of an opened file the menu "Import" never came in place of the row of buttons: `fixedSize` around `ViewThatFits` tells it that everything fits. In French, with both sides wide, the page was wider than its place.
- "Tones" stood three times in the opened input. The switch is "Equalizer", the bands have their own names.

### From the Release build at the size of the real library (2026-12-26)

53,715 songs, 70 Bibles; every page opened several times with the freeze recorder running. Then four readers looked for
the same kinds of mistake elsewhere, and a second reader checked each of their 25 findings.

- **The page of the Bible held the window for 1.3 to 2.6 seconds each time it was opened**, on a busy Mac; 0.4 to 0.7 on a
  calm one. All 70 translations with their forewords were read four times (title of the window, the page, the list of
  translations in a closed popover, the button for comparing). Every page was also laid out twice, because its stage
  began with a width of 600.
- **The first opening of Live stood still for 3.3 seconds** beside a build. The encoder for the sound was made with the page,
  on the main thread, and macOS lists its parts for sound first. It is made on a queue, and only used while something is sent.
- **When the sound could not be encoded the stream tried again without an end** and never said why. That fault fell into
  the branch for a broken line. It is told like a fault of the picture, and the encoder is made anew at the next try.
- **Show read the file while everybody waited**: a photo at its full size, or a page of a PDF or PowerPoint file that was
  not the one after the live one. What comes next is read as soon as it is next.
- **A service with PowerPoint files read all of them before its page was drawn**, and a list asked for the number of pages
  waited while another page was being drawn, because both used one lock.
- Presentations and Media read the rows of all files, each with its small picture, and threw away those of the other page.
  Each presentation in the list read all its slides to count them, from a table without an index. The look editor read
  every file for a menu of twenty.
- Recording made its file and its encoders on the main thread.
- The song for the live data of a slide was looked for on the main thread, and all songs found were sorted whole for the
  seven that are shown.
- A photo on the stream was copied again with every change of a layer and every second of a clock.
- The pictures of a file of slides (`.tpslides`) were unpacked on the main thread.
- The button for the next item said "Photo" or "Video" where the name of the file belongs.
- Not changed: opening a sound file on the main thread, which a reader thought slow. It took 13 ms the first time and 2
  after that. Return in ⌘K before the results are there searches on the main
  thread: 0.12 s for "isus", which 26,080 of 53,715 songs have.

Four other readers then looked at these changes for what they had broken. 13 findings, all confirmed by a second reader, and
none of it had been released:

- Return in ⌘K had been made to wait for the search under way. The next letter ended that search, and the song was not added
  to the service; or it was shown after the search had been closed. Taken back.
- "Next slide here" on a screen of its own passed over a presentation that had not been read, and "Slide before here" showed
  its first page. A slide that was clicked while the file on the screen had been exported again was forgotten.
- A photo exported again under the same name while it was next was shown as it had been: the date of the file stays in a URL
  that was asked away from the main thread. The pages of documents had that before too.
- Each page the arrows passed was drawn, one after the other, and Show waited for all of them.
- The photos behind the slides were unpacked for all five kinds of slides when a look was put on, on the main thread.
- The pictures of cards stayed in memory, up to 140 of them, however large.
- Photos were made smaller than a zoom on a 4K screen needs.
- Where the second of two recordings could not begin, the reason was lost: "No picture came" was said. Quitting while a
  recording was beginning did not wait for its file.

Two more looked at the corrections, and found three in them, confirmed too:

- The limit for the pictures of cards let go of those that were still waiting to be made. They free nothing, and their
  cards stayed empty on a wall with some 40 different pictures.
- ⌘→ and a click on a slide counted the pages of the next presentation on the main thread, to know whether it has any.
- A screen that turns by itself read a file that had been written again on the main thread, with nobody waiting for it.

### From pages that went on showing what was there before (2026-12-26)

Read by three reviewers and by three more who tried to refute each finding: 21 places where a page that is open is not told of
a change behind it. The data was right in all of them. One of the 21 was refuted by a measurement: "No songs yet" does not stay
after the first import (see `@Query` in AGENTS.md).

- **An open service kept its triangle** beside a song that had been imported since, and none came beside one that was deleted;
  while a verse of the Bible was next it kept the old words of a song that was edited. It follows `Cues.revision`.
- **"Lines on a slide", the second language, the repeat signs, the language of the labels and of the names of the books**
  reached only some of the pages. Each view had to ask to be told; `TextSettings` tells whoever reads them.
- **"Correct" left the open chapter and, with a verse next, the open song with the old letters.** The window compares what it
  read with what is there, and reads again.
- **A text of a service made from a slide** kept the look and the notes the slide had when it was shown, with no word that
  they had changed.
- Smaller: the title of a window tab after a song was renamed, the inspector of a box that Undo had taken away, the card of a
  scene after its look was changed, deleted things among the recent ones of ⌘K, its preview after a correction, the numbers of
  the history in the settings, the count of ticked themes, "Already in your library" beside slides that were edited.
- Left as it is: a presentation that is replaced by an import while one of its slides is on the screen is not announced as
  changed there, as with songs.

Two readers then looked at these changes and at the two below for what they had broken, and two more tried to refute them.
Seven findings, all confirmed, and none of it had been committed:

- After "End the service" any change of the library made the first slide of that service next again. The page offers only
  while nothing is on the screen.
- At the end of "Correct" the field over the books was made again, without the keyboard: of the letters typed next, H took the
  words off the projector. The open chapter jumped to its top. Only the names and the verses are drawn again now.
- "Correct" let a page of songs in another window say what comes next. The offer is outside of what is drawn again.
- Each word typed in a slide filled in the time and the web addresses again in the text of a service made from it, which then
  "had changed since it was shown". Only the look and the notes of the slide are taken.
- The words on the stream faded into themselves when another part of the song was corrected. `SlideValues.asSeen` is compared
  and drawn there, and by `correct(_:)`.
- The number of the slide as a layer changed in front of people at once, also on a frozen screen.

Two more looked at those corrections, and two tried to refute them: nine findings, all confirmed, none committed.

- The number of the slide switched on as a layer made all words on the stream fade into themselves. What a look and what each
  layer shows is compared by itself. "Update the screen" stayed there after that layer was switched off.
- A slide whose text was on its way with live data appeared with the look it had when it was asked for, also when its look was
  changed meanwhile. In beta.6 too: a text of a service that was edited in that moment was shown as of no service, and → did
  not go on from it.
- A song that was given another first part, or its first words, was not offered from its beginning any more.
- After "End the service", moving or removing an item, or coming back to the page, still made the first slide next.
- The page of a song jumped to its top with every edit. Only its heading is made again now.
- Left as it is: a song that is open in one window and written over by an import says what comes next, over what another
  window only offered. It needs an empty screen, two windows, and nothing chosen.

A third round, two readers and two who tried to refute: six findings, all confirmed, none committed.

- "Correct" announced itself only when it was done, after the last Bible. The page of a service kept the songs as they were
  before, and one could still point at a songbook that "Correct" had deleted.
- Opening a song file while songs were being deleted was taken for the end of the deletion, and songs that were gone later
  could be shown from the page of a service.
- An edit of the first part of a song in one window took "Next" away from the service that is open in another one.
- After "End the service", with its last slide still there, any change of the library made another open service come next.
- In beta.6 too: a service whose first song was missing, or was given another first part, went on offering its second item, or
  the second slide of the song.
- A slide on its way with live data lost a new look when a second slide was corrected in the same go.

And two more in those corrections: a song that was given its first words did not come next while the offer of the page before it
was still there (a page with nothing to show takes that back now), and "Correct", begun in the moment between the end of a
deletion and its notice, went on with rows being remembered.

### From opening a service with 19 items (2026-12-26)

- **The window stood still for 2.5 s at each opening of a service with 19 items** (Release, 53,725 songs). Each row, slide, menu
  and line of facts looked its song up in the library, and read all of it again: 72 % of that time. A song is read once for
  each change of the library (`CurrentRows`). Measured with the same steps: 0.63 s for the first opening, then 0.30–0.34 s.
- The items of a service moved down by 10 points the first time one of them changed.

### From changing the translation (2026-12-26)

- **Each change of the translation held the window for 0.7–1 s** (Release, 70 Bibles). The list of the translations was a query
  over all of them, with a foreword of several pages in each row: it was read again for every letter in the filter and once more
  for the choice, and the 66 books of each were loaded to say "Whole Bible". The list has five short values of each now, read
  once for each change of the Bibles (`BibleNavigator.translations`), and the books are counted by the database. Measured with
  the same steps before the counting was changed: 0.25–0.42 s.
- The languages in that list began with the one of the app, also where another one is read.

### From fields that kept the keyboard (2026-12-26)

Found by using the app (the first), then by two readers and by trying each in the app. In beta.6 too.

- **After a translation was chosen with Return, or its list was closed with a click on the page, Space and B were written into the
  field "Book, chapter, verse"** instead of showing the verse and making the screen black. A popover that closes with the keyboard
  in a field of its own hands it to the first field of the window. The same goes for the songbooks, the questions for the viewers
  and the live data of a slide.
- **The writer of the chat kept the keyboard for good.** After "Show" was clicked, B went into the draft and Return posted it for
  all viewers. The title of the broadcast, the name of a screen, the name of an input of the sound and all fields of the page of a
  slide did the same with what is stored or published there. Escape did not help: the field had it and did nothing.
  There is one rule for the window now (`Typing`).
- The name of an input could be made of blanks, and its line in the mixer had no name.
- The first version of the rule took the keyboard from ⌘K when "Show" was clicked beside it (no key of the search was answered
  then, and Escape hid the words of the output), from the chat when "Send" was clicked, from a title when its box was clicked
  beside the line, and from whoever came back from another program with a click. A reader found the four before it was committed.
- "Answer" on the message that was being answered already did not bring the keyboard into the field.

- **Escape did not hide the words**, though the menu shows it beside "Hide text". macOS 15 does not ask the menu for Escape
  without ⌘. The page takes the key now, as it takes H; an open popover, a sheet, the search and a field have it before.
- **Return in "Insert a passage" and "From the web" inserted nothing.** The default button of a popover does not hear it. The
  fields insert themselves; in "Insert from a song" Return takes the first song that was found.
- **A slide or a text without a title had no proper name.** On its page, on its card and in the file name stood the raw text with
  its braces ("Azi: {{bible:Ioan 3:16}}"), and in a service the row was empty. It is called by its first line now, with the verse
  or the song it quotes by name.
- **A slide shown on one screen only could stand there without its verse or date.** The screen took the words of the slide once, and
  live data is read a moment later: a foyer that goes through slides by itself showed each new one with "{{bible:…}}" the first
  time round. It is shown when its data is there, as in the Room.
- **⌘Q ended an import, an export or "Correct" in the middle without a word.** A part of the songs was missing and nothing said so,
  and the folder of an export looked finished. The app asks now ("Keep Going", "Stop and Quit") and waits until the job has
  stopped; deleting all songs, moving a collection and writing a theme are waited for.
- **A folder of 28,620 songs was looked through for 71 seconds before the import sheet showed it** (Release, 8 GB M1). Each file
  was searched seven times for the signs of a Bible, its start was read twice, 64 KB were cut into lines to look at sixty of
  them, and one file came after the other. A closed sheet did not end it. A file that begins with "{" is no Bible of these
  formats; the start is read once, several files at a time, and cancelling ends it. The place of each file was worked out on the
  main thread, when the list came and again when "Import" was pressed: the window stood for seconds.
- **The Songs settings counted the values of a category while they were drawn**, over all songs, once for every category that was
  open. `SongFacet.ranked(in:)` counts off the main thread; the menu waits for it.
- **While songs were imported, the name of the first file stood beside the count until the end**, and an import of minutes did
  not say how long it still takes. Of an import of several kinds the time was that of the kind before: five Bibles, and 28,000
  songs were about to take 77 hours. It is said for the last kind only. "Already here" was broken into three lines in the card above the list.
- **"Stay on the air" could not take back "Stop and Quit".** The question about the job came before the one about the stream and
  had stopped the import by then. The stream is asked about first.
- **Stop was heard only after a whole group of files.** Of an import of collections with thousands of songs each, up to 96 were
  read to the end, and quitting waited for that. It is looked at before each file, and between the films of a theme. A single
  large file is still read to its end.
- **Photos and films had no small picture for good when the app was quit right after an import.** They are made after the import
  and nothing made them later. Those that are missing are made once per start, after half a minute, without asking for a server or a disk that is away.
- **A song whose title was corrected while it was on the screen had two histories.** It is written down when it is left, by the
  key it had when it came. `HistoryStore` keeps what was renamed until the correction is over.
- **"Black" on a screen that goes on by itself lasted until its next slide**, ten seconds at most; "Hide text" too.
- **A slide chosen for a screen could be lost to that screen's timer**, or lift the "Black" that was pressed after it, while its
  live data was being read; if it was deleted meanwhile, the screen stood still. Nothing on the tile said that it was on its way. A row whose first slide
  was deleted ended at its last one; it goes on with the second.
- "Correct" told the history the new names of songs only after all Bibles. A quit or an error before that left those songs with a
  history of their own under the old name, for good. They are told with each batch.
- A film put on a slide was copied under its final name. A copy cut short was taken for the whole film from then on.
- Escape in the empty filter of a list left the list open; a second one closed it.
- "Cancel" beside an answer left the keyboard in the empty field of the chat, and with the chat open in two windows "Answer" in
  one put the cursor into both.
- In full screen the bar with the buttons is a window of its own, and a click there did not end the typing. Read in the code, not
  tried.

### From other places that read more than they show (2026-12-26)

- A reading whose translation is not installed looked through the names of all translations about ten times for each drawing of a
  service. What is not there is remembered until the translations change. A picture or file of a service is read once, as songs are.
- The list of the 2,049 songbooks was read on the main thread at each opening. After a change of the priorities in Settings, the
  rank of all 53,700 songs was worked out there at the next search.
- Not changed: the menu of the collections has a list of all others under each. With one collection, as in the library that was
  measured, that is nothing; with 100 it would be 10,000 items.

### From saving and opening with the song editor in front (2026-12-26)

- **Save in the song editor stored the song and left the window open.** SwiftUI still had it as a window with changes when
  `dismiss()` was called in the button, and did nothing. It is called after the view was told that there are none.
- **A file opened from Finder while the song editor or Settings was in front waited behind it without a word** until somebody
  clicked the main window. The main window comes forward. Opened twice in the meantime, it was there twice.

### From correcting the song that is on the screen (2026-12-26)

- **"Changed since it was shown" stood there after another part of the song was corrected.** The slide on the screen was compared
  with everything it knows, also with the words sung after it, by which it is found again. What people see of it is compared now.
- That line was under the next slide, 20 points high between its ring and Show, and 6 in a low window. The button is on the line of
  the live slide now, in place of the name of the song.

### From adding songs to an open service (2026-12-26)

- **A song that was added to a service with ⌘K did not appear on its open page, and a deleted one stayed on it**, until the page
  was opened again. Both were stored. The item was attached with `item.schedule = …` and removed with `context.delete`, and
  SwiftData tells nobody who reads the list of either. The same goes for a service that is imported over one that is open. In
  beta.6 too. Found by using the app: the tests read the list anew and saw it right.

### From the review of opened files and native slides

Three readers and a second one for each list; 26 findings, each with its path through the
code. None of this had been released.

- **The space between lines of a PowerPoint slide was taken over in points**, and a box
  counts it in tenths of its letters: lines stood several times too far apart, and the
  letters were made small so that they fit.
- **Pictures were deleted that something could still show.** Closing an opened file,
  deleting a slide or closing the look editor went through the folder at once, and counted
  only the slides of the library: not those of the other open files, not the slide that was
  hidden, not a screen that shows a file by itself, not the editor's own steps back. Now
  the folder is noted and gone through at the next start.
- **What was chosen while a file was read was replaced** by its first slide.
- **Replacing a presentation gave the ids of its slides by number.** With one slide put in
  at the front, every item of a service had the picture of the slide beside its own.
- **A deleted slide took the one behind it out of the running service.** Songs and readings
  remembered what was shown last, slides did not.
- **The file of a slide did not have its id**, so a slide in a service lost its look on
  another Mac, and nothing said so.
- **The look editor, opened and closed, gave a slide a fixed copy** of the app's look when
  that has a background picture, and a step back there took away what had been typed on the
  page of the slide.
- **Numbers that are no sizes** in a `.tpslides` or `.tptheme` file ended the app when the
  text was measured. They are limited where the file is read.
- **"Into the collection" was ignored** for a song whose file names one.
- **A new slide was left out by Next** while the presentation was on the screen: the wall
  that keeps the order was gone before it knew of the slide.
- **A correction of the slide on the screen was not offered** when something else had saved
  it in the moment before.
- **An opened PowerPoint file was read a second time on the main thread** for the picture of
  what comes next.
- Two PowerPoint files of one name in one import: the second was written over the first.
  Pictures of a type the editor takes and the import did not know were left out silently.
  Replace did nothing when only the name or the switch for the look was other.
- "Add to…" named a later service than the next one with more than ten planned. A compared
  translation stayed beside the text after it was deleted. The look window stayed open on a
  deleted slide. "Export the slides…" could be pressed with nothing to export. A click on
  the live verse of an opened Bible, or on a slide of a file that was closed, led nowhere or
  to the wrong page. "Too long, drawn smaller" was never said of an opened Bible.

#### What presentations that are no songs showed

The reader had been written against 9 557 song files, which have hardly a table and few
shapes. 13 presentations full of both were drawn beside what Quick Look makes of them.

- **A text with an empty line was drawn twice**, the second time over the first: a line of
  no characters set the whole rest of the text. Song slides with an empty line had it too.
- **Rows of a table lay on top of each other**: the file gives them no height. Tables had
  no fills, borders or letter colours of their style.
- **Backgrounds that take the colour of the theme were white** or grey, with white letters
  on them.
- **227 "Windows drawings" are pasted screenshots**: one bitmap in an EMF. They are read.
- **The colour a shape's style gives its letters** counted less than the usual one of the
  file, so white words on a dark shape were black.
- **Shapes that were not known were drawn as a box**: brackets, arcs, curved and bent
  arrows, cut corners, flow charts, stars, clouds. 102 were added.
- **Arrows and ticks of Wingdings came out as an empty box** (U+F0E0 and its like, which
  belong to the font a run names beside its own). They are drawn with that font, and in
  words that are sung or edited stands the closest sign of Unicode.
- **A damaged `.pptx` could end the app.** Copies of real files were damaged on purpose:
  97 of about 270 ended the reader at a number that no whole number holds. Every number
  now passes `DeckNode.number`, which limits it; no `.ppt` did (about 330 were tried).
- All pictures of a file were held in memory from the moment it was opened; they are read
  when a slide with them is drawn.

Two readers compared the drawing code with the definitions of the format, a third one the
reader of old files; 24 findings, one refuted.

- **Tints and shades were mixed by their numbers**, and PowerPoint mixes them as light is:
  the rows of its usual table were too dark, the edges of its usual shapes nearly black.
- **Angles were those of a circle** in arcs, pies, chords and curved arrows of a box that is
  no square; stars and polygons did not reach the sides of their box; about 35 shapes had a
  part in another place, or were a box. Lines that lead to a note were filled. Cubes, cans
  and ribbons had no lighter and darker sides.
- **Words stood outside of shapes** such as arrows, stars and clouds: their own area for
  words was that of the box.
- **Tables**: turned cells were read as plain ones, a table that runs from the right began
  at the left, the ground of a table and the lines from corner to corner were left out.
- **Tables and groups that were hidden were drawn.**
- **Shapes with an id above one billion were all the same one for a click.**
- **The small round dot of Wingdings came out as a letter** (it is written as "Ÿ"), and 18
  signs of Symbol, © and ® among them, as other ones.
- **An empty line had the height of the next letters**, and one at the end none.
- **The empty paragraph at the end of 105 texts of old files was left out**: what stands in
  the middle or at the bottom of its box was too low.
- **Old bitmaps with a longer head or a table of colours were shifted**, and drawings that
  only set a palette before their one bitmap were called drawings.

### Removed in pass 8

- Pages and controls that did what another one does: the Account page, the songs' picker in the toolbar, "Hide" beside Clear in two panels, the panel's output section, the "Format" menu of a theme, the import sheet's Simple and Advanced mode and its time estimate, the second Bible export sheet, the buttons that re-read the displays.
- The layouts of customized toolbars: the identifier went from v2 to v5 because the items are others.
- Of `PresentationManager`: the copies of every setting for the frozen output (`frozen…`, `output…`), `contentBackgrounds`, `refStyle`, `verseBoxFrame` and its like, `customTextBoxes`/`mediaBoxes`/`contentOptions` over the edited presenter, the stored `transitionDuration`, `fullscreenVideoFillRaw`, `ScreenMetrics`, `Theme.formatLabel`.
- Texts of the catalogue that no code asks for.
- `DuplicatePolicy.suggested`, `DuplicateResolver.bestVerdict`, `AppState.showError` with its alert, `PinStore.partition`, `ChordTransposer.shapeChord`, `classifyExpanded`, `songSectionTypes`: nothing in the app called them, some had tests (`partitionPreservesOrderAndExcludesPinnedFromRest`, `everyKindIsOfferedInTheEditorPicker`).

### What was unfinished (2026-12-26)

Found by going through every menu, setting and page for something that is offered
and does nothing, says something else, or is called something else elsewhere.

- Looks: the live media box given a file got a second box with its id, which was drawn in its place; "Reset the position" made it small; a box copied from another presenter kept "only with a song"; "Live media" was offered where there is none; the chords had a source that changed nothing; the numbers of verses with the words of Jesus were left out; "First" and "Last" had no meaning for a reading.
- Looks: what was changed on one was gone when another was put on; the ones in use were deleted from Settings ▸ Advanced, which named the reason with the inner keys "song" and "text".
- Menus: the items of "+" in the editor were signs without names; a box that was added stood above the edge of the list.
- History: "Show all" emptied a filter that was empty; a song's page had the numbers of the chosen time over the list of all time.
- Settings: values of the ranking were called "manual" and "ro"; the switch for the category was gone while it was on; the note of "Reindex everything" came after the work.
- Import: files whose songs were there already looked like imported ones.
- Screens: a presentation dropped on one could not go on; "Not connected" where the app was on the display; "On screen" under a service whose slide was not on; "Show again" without a window did nothing.
- Songs: the key of a song in minor was chosen among major ones; `{{song:…}}` took the first of two songs with one title (now with the author as the option); the facts of an arrangement of its own were those of the original; names in a service and in ⌘K stayed after a song was renamed.
- Live: the sign-in ended itself as its code appeared; cameras allowed in System Settings were seen only after a restart; "Take over the places" was offered by cameras that cannot list them; a camera that is away was a spinner.
- Texts: "Fade" was called "Blur", "Fall" was autumn, "Exit" was "Output", a translation was a "module"; the Romanian pages for streaming said "dumneavoastră".

### From the review of the above (2026-12-26)

- Looks: the menu of the Room on the Screens page put the saved look back over the changed one; "Back to how it was saved" gave every presenter text and a background of its own; an imported look that was on stayed on in its old state, which then counted as a change of the new one; ⌘Z did not know the changes of the looks that were not on; the switch for a look each took back text the look has for one presenter; what was made of the Bible while a look for the songs was on was kept nowhere; an exported look was the one without the changes.
- Look cards opened each background at full size on the main thread. They take the small picture of `MediaThumbnailer`.
- Names of parts: an arrangement in another language was named in that of the original; the history counted "Refren" and "Chorus" as two; a change of the setting that changed no word offered "Update the screen".
- "Jud" in Spanish and German is the short form of two books, and the one typed was Judges.
- ⌘K showed the names of the file, which may be in another language than its text.
- The songbook and style of an arrangement of its own listed songs without this one.
- Screens: moving the app's window to another display told nobody; slides added to a presentation did not reach a screen that goes round in it.
- Import: a song left out because it is open in the editor was called "already in the library".
- Cameras were called "Not connected" until they had been looked for; a fault stayed after the camera had answered.

### Lines that nobody sings (2027-01)

Found in the running app: the chords of "1,000 Names" stood on its slides as words.

- Chords above the words, between bars, in brackets, in small letters or as Do Re Mi were lines of the song, and so were "Capo 2", tablature, how a chord is gripped, addresses and credits: 19,000 to 22,600 lines in about 6,500 arrangements.
- 3,128 lines in 2,019 songs were names of parts ("Refren:", "Chorus", "R"). The chorus under one was a part of the verse: it could not be chosen, and was not sung again after the next verse.
- In 835 hymns from older PowerPoint imports each slide had the numbers of the stanza and of the hymn, often its title, and some had two lines of another hymn from the template.
- The title with a ruled line under it was the first verse of about 360 songs.
- "(repeat)" and "(x2)" under the words of a part were sung.
- `ChordTransposer` took "Final Chord" for an F.

From the review of these readers (2027-01-02), before they were in any version:

- "Repeat Verse 1" and "Chorus x4" lost their number and how often; "STR 2:" alone sang verse 1 again.
- The chorus after a part with credits stayed in the order and was sung twice at the end.
- A chorus written a key higher was dropped for having the same words, and its chords with it.
- Chords above a blank line stayed at the end of the part before their words.
- Lone small letters and "Sol la" stayed as words in songs with chords, "B-0- B-3-" became chords, and "B:" (who sings) the chord B.
- "REPITEN CORO", "Half-Chorus", "Pre - Coro", "Giro" and "|2x|" stayed on the slides.
- "Tonalitatea originală: Cm" was thrown away in songs that had a key.
- In the correction, rows deleted for a template came back into the words when the same song had slide numbers, and open windows were not told that the rows they hold are gone.
- A song stored with its chords was not found by a file with another title.

From the second review and from reading whole songs (2027-01-02), also before they were in any version:

- "B:", "C:" and "O: 1 R 2 R C R" of a Romanian hymnal stood on the slides of about 1,000 songs. Of 142 lines with an order 120 are used now and the others are in the notes.
- "[S]" and "[T]" were projected, and "[C4]" became a chord.
- Title, author and address were the first slide; in 69 songs a line had an address.
- The first reading of that took sung lines in capitals for a list of names (two songs).
- "I: Versuri: …" with the words right under it took the words along.
- "|2x|" under a chorus and where it came again was sung four times; a stanza without a blank line before it was repeated with the chorus.
- A stanza inside a chorus was left out where the file wrote both out again.
- Foreign stanzas stood in front of 16 hymns.
- "Capo II", "Gama Mi major", "Bm7 D (stop)", "Acorduri folosite:" and "Turn" stayed among the words.

From the third review (2027-01-02), before they were in any version:

- In ten songs the first stanza went with the lines about the song: two parts had the same key, and both were taken out.
- The full chorus after "Half-Chorus", "Down Chorus" or another one was left out of the order (17 songs).
- A chorus was cut to its first lines by a half chorus elsewhere, by one that breaks off, or by its last lines in a tag (about 20 songs).
- A ruled line with only a credit under it made the last stanza be sung again.

From correcting the whole library in the running app (2027-01-02):

- 4,267 songs had `copyright/">Copyright` or `copyright">` as their copyright, 28 had `Link">` as an author: the end of a link of the page they were taken from.
- In about 220 songs the name of a chord was `G]<div class="chord">D/F#` or `[Am7`, and was shown like that over the words.
- In about 35 songs from the same page one stanza had the page behind it: the other stanzas once more, and in six of them its programs, 25,000 characters in one line. An unclosed bracket ("[E]]") had made the reader go on to the end.
- "<br />", "&amp;", "&#259;" stood among the words of some 20 songs.
- About 100 songs had an address, "Resursă preluată de pe youtube" or the name of a site as their last line.
- The quick look passed over "From: [email protected]" written with a space that does not break.
- A copyright that the song has with other spaces was put in the notes too.
- A chorus was cut a line short where its copy ends with "x2" or in other words, and a stanza that begins with "2." stayed in it.

From reading the presentations again and the fifth review (2027-01-02):

- 1,505 songs that earlier versions read from PowerPoint had "1.", "2." in front of their stanzas, and 13 from other files. Today's reader of presentations leaves them out.
- In 215 songs a chord had been cut in two by `<div class="chord">`: "As" over the words and "us4" behind the last one.
- About 3,800 songs had "Theme(s):", "Tempo:" or the beginning of a tag behind their author.
- In 67 songs the second stanza stood inside the chorus, and was shown and repeated with it: the songs name no part among their words, so nothing looked there.
- "< I love You >" was taken for a tag, a line sung twice behind a line break was left out, and "iube& #351; te" and "[email protected]" inside a line stayed. Before they were in any version.

Left as it is: an order without "O:" before it ("Str1, Ref, Str2", about ten songs), "modulat:", authors without a mark, letters that say who sings, and a part that the file names but leaves empty ("Chorus 2X", 192 songs): it has no slide, and does not ask for the chorus. A stanza that stands in the chorus without a number, in a song whose chorus is written once, stays there.

### Tests replaced in pass 8

These tested behaviour that this pass changed or code that it removed; each has a
successor where there is still something to test.

- Parsers: `pptRecordWalkerDescendsIntoContainers`, three of `SongIdentity`, `usfmExtractsRedLetterRuns`, `usfmExtractsFootnotesAndCrossRefs`, `usfmExtractsStrongsFromWordMarkers`, `cancellingReportsAPartialImport`.
- Search and history: `RankReuseTests`, `clearSearchHistoryLeavesPresentations`.
- Themes and import sheet: `identicalContentIsAlwaysSkippedWhateverTheKind` (of a function the app did not use), `themesFilterByFormat`, `advancedModeAppearsOnlyWhenThereIsSomethingToDecide`, `enableStyleCustomizationSeedsCurrentValues`, `importFillsMissingPresentersFromTheirDefaults`, `theMissingPresentersComeBackAsTheirOwnDefaults`, `theSwitchOnlyChangesResolutionNotStoredState`, `themeHoverPreviewAppliesAndRestores`, `aProfileSavedBeforeTheCaseteExistedStillRenders`, `clearingResetsTheType`.
- Output: `theOutputsHardCodedLayerStandsDownForIt`, `hidingTheCaseteHandsRenderingBackToTheOldPath`, `itDrivesTheClockLikeAnyOtherSpan`, `customBoxResolvesDynamicSources`, the tests of the display index (now `OutputTests.swift`).
- The song editor's, with the editor.

### Found in the running app on 2027-01-02

- 4,353 of the 21,540 songs with several arrangements had two or more of one name in the menu ("Arrangement 1" twice): each file counts its own from one, and the number in the file was shown. The place in the song is shown now, and the key beside it.
- "Show chords on screen" in a look with large words at the left: the words of slides with chords were half the common size, in the middle, and in the place the box had from the start, those of slides without stayed large. The chart takes the frame and the style of the words, until it is given its own.
- In the small pictures of a look on the Media page "What Media is showing" was cut to "What…howing". Where it has no room only the symbol is drawn.
- A right click did nothing on a presentation made of slides in the list, on the slides of a service, and on the pages of a PDF or PowerPoint file. `CueMenu` has the three entries every slide begins with, `MadeDeckMenu` those of the presentation.

- The ✕ of a message did nothing when it was clicked at the height of 862 in the window, and did at 861 and 863: the line round the message took the click. SwiftUI asks the drawn line whether a point is in it, and for about one size in fourteen it says so of its exact middle. 65 such lines lie over buttons, fields, sliders and cards; in the filter field of a list (30 high, a line of 2 while it has the keyboard) a click in its middle did not set the cursor. In all versions. They take no clicks now (`edge`).
- Words typed into the filter of Songs right after the page opened were gone again when a song had been asked for from another page ("Open in Songs", ⌘K, a service) and the list was still being made: what hides the song that was asked for is taken away, and the new words counted as that. Only what the list was narrowed to when the song was asked for is taken away.
- In the sheet of an import the words beside the signs did not begin under each other. Items of a menu that only ask for a yes ended in "…" on five pages and not on nine; none does now.
- Settings: "Repeats" was a menu of two lists with a look of its own beside the menus of macOS; it is one list now, each choice as it will stand on the slide. The rows on the page of the songs were a third higher than on the other pages, only the page of the files had signs in its headings, and the counts of songs and verses had no separators.

From the sixth review (2027-01-02), none of them in a song of the library but the last:

- A last word that reads like a chord ("Amin", "sus", the end of "Isus") could be taken from the words where a chord over it was broken. Not in any version.
- In a song with a program of a web page every other stanza lost what stood behind a line break; and a stanza lost its last line where a chorus of one line has the same words.
- 13 authors ended in "Them", "The", "Th" or "T": the page was cut within the name of its next field.
- The numbers of stanzas stayed in about 70 songs: written "1A.", "1 /:", "1|" or "1Tu", in front of a part that is a chorus, and in presentations with several stanzas in one part. In 61174, 61918 and 62735 the stanzas went on inside the chorus after two of them in the first part.
- In 15 songs the next stanza stood under a stanza with its number ("3. Călătoria …" in the second), since no blank line was between them. 4 songs write "1}".
- A number without a sign was taken off beside others that have one: "3 Crai …" after "1. …" and "2. …". In no song of the library, and not in any version.
- "7 ZILE …" and "12 UCENICI …" in front of two stanzas, and "1 Corinteni 13", were taken for such numbers. In no song of the library, and not in any version.

From the seventh review (2027-01-02):

- A service finds its arrangement by the name where the song has another id, as on another Mac: of several with that name the first was shown, in up to 4,353 songs. The item keeps the place too (`versionPlace`), and the export adds it to older items.
- ⌘0 on a slide with chords did nothing where the chart had its size from the words, and the letters of the chords were at full opacity over dimmed words. The chart could not be put where it stands from the start ("55" as the height became "80"). Not in any version.
- The song editor showed "Arrangement 2" in the menu and "Versiunea 1" in the field under it. The field is empty until somebody gives a name.

From "Correct" on 54,047 songs in the Release copy (2027-01-02: 9,091 songs in 3 min 50 s, at most 343 MB), its store compared with what the readers give:

- 61 songs, most from worshiptogether.com, had their copyright a second time in the notes: the field had been cut at 160 letters, in two of them within a "&#x27;", and the whole line stood among the words. The whole one takes the place of the part.
- A second run said "Corrected: 1 songs". "Eº" of a chord stood in an English arrangement of a Romanian song and stays there; the search text has the words of all arrangements and was read as Romanian. It is made of the words and no longer counts.
- The bar stood at 1 % for three minutes: all songs were one step of 71, beside 70 Bibles. They weigh as much as they take now, and the strip says no "1/71".

Repeat marks (2027-01-02), from a look at the page of the songs:

- "//: Ține-mă …" and "… ://" stood on the slides of songs imported as `.tpsong`, and the setting for repeats had no effect on them: only the import of a presentation read the marks. 10,942 arrangements of the library read otherwise (after the two reviews below); in 10,040 parts the marks are a count now, and where they stay they had been written in one of some twenty other ways ("|:", ": /", "/;", ":\\", "%", "x2" alone) and have them one way. The words that are sung are the same in all of them.
- "/:" on one slide and ":/" on the next (29 songs) were read each by itself: the first part was sung twice, and then the second.
- Left alone: a slash without its other half (about 500 lines), "2X :/:" (44594), "R; /Doar … / X2" (61411).
- A review of it: a part with only a closing mark was counted as a whole, one opened twice and closed once too, and
  "x2" in a last line by the number of spaces before it. The pages these songs came from are saved, and say otherwise:
  ":/" that nothing opens was from the beginning in 578 of 683 choruses and bridges and in 163 of 997 verses. All three
  stay in the words now. Also changed: "[: … : ]", slashes on lines with chords, a repeat over three parts, chords that
  moved with a mark behind them, "Refren x2" at the end of a song whose chorus is marked too (it was sung four times),
  and a stanza on two slides with "(3x)" (it was two stanzas).
- A second review: "x2/ … /x2" around the last lines of a stanza counted all of it, and the sign stayed in the words
  (13 parts); "( … ) x3" and "(Repeat x 5)" are read, and "(: … :)", which 256 songs of two hymnals have for "/: … :/";
  a count behind a line is read beside other marks too; the chords of "3x /: … :/" stayed where they were while the
  words moved; a part with the count 0 in a `.tpsong` ended the app in `repeatMarked`, and the count of a file is kept
  between 1 and 20 now.
- **Stanzas stored as sung twice that are not.** An earlier version of the scraper took the marks out of a stanza
  wherever they stood, and wrote 2. Of 32,300 such stanzas that can be looked up, 7,144 are repeated as a whole on
  their page, 25,150 in some of their lines. Of 24,000 verses 1,622 are. The files of 24 December have the
  marks; a library imported before them keeps the wrong counts until they are imported with "Replace". Nothing in the
  library itself says which are wrong, so "Correct" leaves them.
- **"Replace" wrote over the wrong arrangement.** Seen in that import, on a copy of the library: of two arrangements
  with the same words, one from resursecrestine.ro and one from melodia.ro, the file of the first was written over the
  second in 17,219 songs, and the one it corrects stayed. The words and the key are the same in both, and the name
  decided: "Versiunea 1" in the file, and in the library for whatever was added second. The web page decides first now
  (`KnownSong.Version.page`), without "www." and the title behind its number, which 1,920 pages had changed; a name that
  is only a number counts for nothing.
- A review of that change, on the same library, found what "Replace" took besides: with the files of three sites each
  site wrote over the arrangements of the others (22,337 by the folder of cantaricrestine.ro alone, 21,541 of them the
  original of their song, with its author); a file without chords took the chords, the key and the capo (632 in the
  trial, 205 with the page first); 36 songs whose title and words were both corrected were not found by their page; 23
  were passed over for another song that had the corrected words; "Versiunea 1" was written over a given name. Another
  page is no place now, what a file does not say stays, and the page is looked up.
- The same import of 28,620 files with that state, on a copy of the same library, before against after: arrangements that
  now hold another site's text 0 (17,219 in the first trial), songs without their author 0 (2,389), arrangements without
  their chords 0 (632), names 0 (7,364); 28,212 replaced, 300 new, 28 added to, 80 left as the same words from another page.
- A second review of it, by reading and with the files of all five sites: the original of a song kept its old book and
  notes, which hid the ones the file corrects (8,750 songs); themes went where the song stands in two books; lines and
  parts of chords alone were lost where the text beside them was cut otherwise, or were not in the play order; a hymn
  that was there from another page went over the next best arrangement, one of no page (352 files); chords of one page
  were put on the words of another, and the next import added them again; files compared before the page's own file
  had corrected the text were added by the next import (64). Changed in `SongKeeping`, `KnownSong.places`, `SongMatch`
  and `SongImport.Later`, each with a case in `SongLibraryTests`.
- The list of an import was told of each of 28,620 results by itself, 1.4 s at the end. They are entered together.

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
