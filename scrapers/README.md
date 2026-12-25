# Songs and Bibles from websites

| Site | What | How |
|---|---|---|
| cantaricrestine.ro | songs, PowerPoint files | command or browser |
| resursecrestine.ro | songs, chords | command or browser |
| ebiblia.ro | Bibles | command or browser |
| melodia.ro | songs with chords | browser only |
| worshiptogether.com | songs with chords | browser only |

Everything is written as `.tpsong` and `.tpbible`, which TopPresenter imports
with all that is in them.

## With the command

Node 22 or newer, nothing to install. In this folder's parent:

```bash
node scrapers/scrape.mjs cantaricrestine --new
```

Without `--out` the files go to `ExtraAssets/`. `node scrapers/scrape.mjs` alone
lists the sites and their options.

- `--new` asks only for what is not in the folder yet.
- Without it every song is read again, and only what changed is written.
- `--cache pages/cantaricrestine` keeps the pages as they came. With `--offline`
  the files are made again from those, and the site is not asked.
- One request at a time, about one a second. A run that was stopped goes on with
  `--new`.
- `_completeness.json` says what the site has, what was read and what was not.

## In the browser: melodia.ro and worshiptogether.com

These two turn programs away. The scripts for them do nothing on their own: they
open no page and ask the site for nothing. You open the songs, and they save
what you have open.

1. Install a userscript manager: Tampermonkey (Chrome, Edge, Firefox, Safari) or
   Userscripts (Safari). In Chrome also turn on "Allow user scripts" on the
   page of the extension.
2. In it make a new script and paste `melodia.user.js` or
   `worshiptogether.user.js`, whole.
3. Open the site, sign in if it wants you to, and open a song. A panel stands in
   the corner of the page.
4. Press "Choose the folder…" once and choose the folder with the songs of that
   site. The panel then knows which ones you have. In lists they are marked ✓,
   and the others "new".
5. With "Save every song I open" on, opening a song is enough. "Next new song"
   goes to the next one on the page that you do not have.

Safari and Firefox cannot write into a folder; there each song is a download.

## Files of an earlier version

```bash
node scrapers/tidy.mjs ExtraAssets/Songs/melodia.ro --dry
```

The files go through the same reading of stanzas, chords and letters as a page of
today, without asking the site. `--dry` only counts; leave it out to write.

A song whose document names verses under `addedFromPowerPoint` was completed from the
site's own PowerPoint file. A run leaves it as it is until the page has more lines.

## Letters

Romanian text is written with ș and ț. Files get them in the place of ş and ţ,
and ă in the place of ã or ǎ. Other languages keep their letters.
