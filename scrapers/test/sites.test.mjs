// Each site's pages, in the shape they had in December 2026, with made-up words.

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { song as cantaricrestine } from '../sites/cantaricrestine.mjs';
import ebiblia, { about, book, catalogue, quoted, targets, translation } from '../sites/ebiblia.mjs';
import { page as melodia } from '../sites/melodia.mjs';
import { chordsPage, lyricsPage, title as uploadTitle } from '../sites/resursecrestine.mjs';
import { page as worshiptogether } from '../sites/worshiptogether.mjs';

const text = document => Object.fromEntries(document.song.versions[0].sections.map(s => [s.id, s.lines.map(l => l.text).join(' / ')]));

test('cantaricrestine: number, title, book, order', () => {
  const { song } = cantaricrestine({
    id: '9', denumire: '012 Un rand despre camp', numar: '', categoria_simbol: 'lpdag', categoria: 'Laudati pe Domnul', url: 'https://example.org/9',
    descriere: '1. Un rând despre câmp\r\nşi despre ţară\r\n\r\nR: Refrenul câmpului\r\n\r\n2. Alt rând despre câmp',
  });
  assert.equal(song.title, 'Un rând despre câmp', 'the title is spelled as in the lyrics');
  assert.deepEqual([song.songNumber, song.songbook], ['12', { name: 'Laudati pe Domnul (Groza)', number: '12' }]);
  assert.deepEqual(text({ song }), { v1: 'Un rând despre câmp / și despre țară', c: 'Refrenul câmpului', v2: 'Alt rând despre câmp' });
  assert.deepEqual(song.versions[0].arrangement, ['v1', 'c', 'v2', 'c']);
  assert.equal(cantaricrestine({ id: '1', denumire: 'x', descriere: '' }), null);
});

const page = (body, title = 'Un cântec - Mi maj') => `<meta property="og:title" content="${title}"><meta property="og:url" content="https://www.resursecrestine.ro/cantece/5/un-cantec">
<div class="dottedSection clearfix">Autor: <a href="/a">Ion Exemplu - traducere Ana Probă</a> | Album: <a href="/b">fără album</a> | Tematica: <a href="/c">Laudă</a></div><div class="star-box">${body}`;
const item = { id: '5', slug: 'un-cantec', url: 'https://www.resursecrestine.ro/cantece/5/un-cantec' };

test('resursecrestine: what the author wrote, without its instructions', () => {
  const document = lyricsPage(item, page(`<script>window.cantecContent = ${JSON.stringify('I: Capo 2\nMuzica: Dan Probă\n\nO: 1 R 2 R R\n1. Primul rând\n\nR: Refrenul lui\n\n2. Al doilea rând')};</script>`));
  const { song } = document;
  assert.equal(song.title, 'Un cântec');
  assert.deepEqual([song.author, song.authorTranslation, song.authorMusic, song.themes], ['Ion Exemplu', 'Ana Probă', 'Dan Probă', ['Laudă']]);
  assert.ok(!song.songbook, '"fără album" is not a book');
  assert.deepEqual([song.versions[0].key, song.versions[0].capo], ['E', 2]);
  assert.deepEqual(song.versions[0].arrangement, ['v1', 'c', 'v2', 'c', 'c']);
  assert.ok(!JSON.stringify(text(document)).includes('Capo'));
});

test('resursecrestine: chords at their letters', () => {
  const document = chordsPage(item, page(`<script>x = { songContent: ${JSON.stringify('Capo: 3\n\nG       D\nPrimul rând nou\nEm\nmerge')} }</script>`, 'Un cântec'));
  const [line, next] = document.song.versions[0].sections[0].lines;
  assert.deepEqual(line, { text: 'Primul rând nou', chords: [{ sym: 'G', pos: 0 }, { sym: 'D', pos: 8 }] });
  assert.equal(next.chords[0].sym, 'Em');
  assert.equal(document.song.versions[0].capo, 3);
  // Chords behind the number of a verse, a <br /> somebody typed, and the capo in a whole sentence.
  const typed = chordsPage(item, page(`<script>x = { songContent: ${JSON.stringify('capodastrul la bara 2 => transpose (2) respectiv D\n1. G       D\nPrimul rând nou\nși încă unul...<br />\n\n2. Cm    Fm     GM\n Al doilea rând nou')} }</script>`, 'Un cântec')).song.versions[0];
  assert.equal(typed.capo, 2);
  assert.deepEqual(typed.sections.map(s => [s.id, s.lines.map(l => [l.text, (l.chords ?? []).map(c => c.sym).join(' ')])]), [
    ['v1', [['Primul rând nou', 'G D'], ['și încă unul...', '']]], ['v2', [['Al doilea rând nou', 'Cm Fm G']]],
  ]);
  assert.equal(chordsPage(item, page('<script>x = { songContent: "" }</script>')), null);
});

test('ebiblia: a book with its words of Christ, headings, notes and a merged verse', () => {
  const read = book(43, {
    '43:003:001': 'Primul verset^ aici', '43:003:002': 'El a zis: <span class="isus">rostire</span>', '43:003:004': 'Al patrulea',
  }, { '43:003:001t': 'Un titlu', '43:003:001f': 'O notă' }, { language: 'ro', names: Array.from({ length: 80 }, (_, i) => `Cartea ${i + 1}`), short: Array.from({ length: 80 }, (_, i) => `C${i + 1}`) });
  const [chapter] = read.book.chapters;
  assert.equal(read.book.number, 43);
  assert.deepEqual(chapter.verses.map(v => v.number), [1, 2, 4]);
  assert.equal(chapter.verses[0].text, 'Primul verset aici');
  assert.deepEqual(chapter.verses[1].runs.filter(r => r.kind === 'woc').map(r => r.text), ['rostire']);
  for (const v of chapter.verses) if (v.runs) assert.equal(v.runs.map(r => r.text).join(''), v.text);
});

test('ebiblia: a list of chapters keeps its book', () => {
  const short = Array.from({ length: 66 }, (_, i) => `C${i + 1}`);
  assert.deepEqual(targets('26:26;27;30:1:9;10:15-18', short), ['C26 26', 'C26 27', 'C30 1:9', 'C10 15-18']);
  assert.deepEqual(targets('62:3:18;63:1:3;64', short), ['C62 3:18', 'C63 1:3', 'C64 1']);
});

test('ebiblia: says so when its script has changed', () => {
  assert.throws(() => catalogue('', 'app.OTHER={}'), /not where it was/);
});

const segment = (note, lyric) => `<div class="chord-pro-segment"><div class="chord-pro-note"><span class="matchedChord">${note}</span></div>${lyric === null ? '' : `<div class="chord-pro-lyric">${lyric}</div>`}</div>`;
const line = (...segments) => `<div class="chord-pro-line">${segments.map(([note, lyric]) => segment(note, lyric)).join('')}</div>`;
const detail = (label, value) => `<div class="detail"><span>${label}</span> ${value}</div>`;

test('worshiptogether: facts in the language of the page, repeats, chords', () => {
  const html = `<h1 class="x">Un rand (Some Line)</h1><p class="large">A Band</p>`
    + line(['&nbsp;', 'Verso 1']) + line(['', 'A '], ['C', 'line of '], ['G/B', 'words']) + line(['', 'Coro']) + line(['F', 'Sing the '], ['Am7', 'line'])
    + line(['', 'Verso 2']) + line(['C', 'Another line']) + line(['', 'REPITEN CORO'])
    + detail('Compositor(es):', '<a>Ann B</a>\n, <a>Carl D</a>') + detail('BPM:', '72.5') + detail('Clave original:', '<a>Bb</a>') + detail('Clave recomendada:', 'A, Bb') + detail('CCLI #:', '1234567');
  const { song } = worshiptogether('/es/canciones/un-rand/', html, 'es'), [version] = song.versions;
  assert.deepEqual([song.author, song.ccliNumber, version.key, version.tempo, song._extensions.worshipTogether.artists], ['Ann B, Carl D', '1234567', 'Bb', '72.5', 'A Band']);
  assert.deepEqual(song._extensions.worshipTogether.recommendedKeys, ['A', 'Bb']);
  assert.deepEqual(version.arrangement, ['v1', 'c', 'v2', 'c']);
  assert.deepEqual(version.sections[0].lines, [{ text: 'A line of words', chords: [{ sym: 'C', pos: 2 }, { sym: 'G/B', pos: 10 }] }]);
  assert.equal(worshiptogether('/songs/x/', '<h1>X</h1>', 'en'), null);
});

test('melodia: one of the two copies of each section, with its chords', () => {
  const section = (key, kind, body) => `<div class="${kind}" data-section-key="${key}" data-part-order="1">${body}</div>`;
  const bare = 'Un rând nou', chords = 'Un <div class="chord">F</div>rând <div class="chord">Dm</div>nou<br>al doilea';
  const html = `<div data-song-id="7" data-bpm="70" data-beats="3"></div><script type="application/ld+json">{"@type":"MusicComposition","name":"Un rând (A Line)"}</script>`
    + section('verse-1', 'verse hidden', bare) + section('chorus-1', 'chorus hidden', 'Refrenul') + section('verse-2', 'verse hidden', 'Alt rând') + section('verse-3', 'verse hidden', 'Încă unul')
    + section('verse-1', 'with-chords verse', chords) + section('chorus-1', 'with-chords chorus', 'Refrenul');
  const { song } = melodia('Un-rand', html), [version] = song.versions;
  assert.deepEqual([song.title, song.titles, version.tempo, version.timeSignature], ['Un rând (A Line)', ['A Line'], '70', '3/4']);
  assert.deepEqual(version.sections[0].lines, [{ text: 'Un rând nou', chords: [{ sym: 'F', pos: 3 }, { sym: 'Dm', pos: 8 }] }, { text: 'al doilea' }]);
  assert.equal(version.arrangement, undefined, 'the chorus is sung where the page has it, which is the order of the sections');
});

test('cantaricrestine: both halves of a title, and who wrote it', () => {
  const { song } = cantaricrestine({ id: '2', denumire: 'Un rand nou - Refrenul campului', descriere: '1. Un rând nou\r\n\r\nRefrenul câmpului\r\n\r\n2. Alt rând\r\nTraducere: Ana Probă' });
  assert.equal(song.title, 'Un rând nou - Refrenul câmpului');
  assert.equal(song.notes, 'Traducere: Ana Probă');
  assert.ok(!JSON.stringify(text({ song })).includes('Probă'));
});

test('resursecrestine: what people write in place of a field', () => {
  const read = (body, title) => lyricsPage(item, page(`<script>window.cantecContent = ${JSON.stringify(body)};</script>`, title)).song;
  assert.equal(read('I: 29.12. 2024, Si major.\n\n1. Un rând').versions[0].key, 'B');
  assert.equal(read('I: Gama Mi bemol\n\n1. Un rând').versions[0].key, 'Eb');
  assert.equal(read('I: Capodastru pe fretul 3\n\n1. Un rând').versions[0].capo, 3);
  assert.equal(read('I: Capo II\n\n1. Un rând').versions[0].capo, 2);
  const credited = read('1. Un rând\n\nText: Ion Exemplu\n\nMuzica: Dan Probă');
  assert.deepEqual([credited.authorWords, credited.authorMusic, credited.versions[0].sections.length], ['Ion Exemplu', 'Dan Probă', 1]);
  assert.equal(read('1. Un rând\n\nCor: doi trei').versions[0].sections[1].label, 'Cor');
});

test('resursecrestine: a key at the end of a title only when the chart has it', () => {
  assert.deepEqual(uploadTitle('Un cântec - D', ['D', 'G']), { title: 'Un cântec', key: 'D', capo: 0 });
  assert.deepEqual(uploadTitle('Un cântec (Sol)', ['G']), { title: 'Un cântec', key: 'G', capo: 0 });
  assert.equal(uploadTitle('Un cântec (B)', ['D', 'G']).title, 'Un cântec (B)');
  assert.deepEqual(uploadTitle('Un cântec Gama Do major', []), { title: 'Un cântec', key: 'C', capo: 0 });
});

test('resursecrestine: the address with its name, whatever was asked for', () => {
  const html = page('<a href="https://www.facebook.com/sharer/sharer.php?u=https://www.resursecrestine.ro/cantece/5/un-cantec"></a><script>window.cantecContent = "1. Un rând";</script>').replace('/5/un-cantec">\n', '/5/x">\n');
  assert.equal(lyricsPage(item, html).song.versions[0].source, 'https://www.resursecrestine.ro/cantece/5/un-cantec');
});

const forty = Array.from({ length: 80 }, (_, i) => `C${i + 1}`);

test('ebiblia: a note in a heading, and references that are not whole', () => {
  const read = book(43, { '43:007:053': 'Un verset* aici%' }, { '43:007:053:t1': 'Titluf + fr 7:53 ft O notă f*', '43:007:053:x1': '40:1:1', '43:007:053:f1': 'Altă notă' }, { language: 'ro', names: forty, short: forty });
  const [chapter] = read.book.chapters, [verse] = chapter.verses;
  assert.equal(chapter.headings[0].text, 'Titlu');
  assert.deepEqual(verse.footnotes.map(n => n.text), ['Altă notă', 'O notă']);
  assert.deepEqual(verse._extensions, { notesAt: [14], referencesAt: [9] });
  assert.deepEqual(targets('[12:8:3];:66:21:5', forty), ['C12 8:3', 'C66 21:5']);
});

test('ebiblia: the quotation marks of TLRC', () => {
  assert.equal(quoted('zice: îCare e camera?î” Îl vor omorî și urî, ca îPetruî). îEu sunt Regele iudeilorî”! îȚi'), 'zice: «Care e camera?»” Îl vor omorî și urî, ca «Petru»). «Eu sunt Regele iudeilor»”! «Ți');
  const verse = code => book(41, { '41:014:014': 'zice: îUnde este?î”' }, {}, { language: 'ro', names: forty, short: forty, code }).book.chapters[0].verses[0].text;
  assert.deepEqual([verse('tlrc'), verse('vdc')], ['zice: «Unde este?»”', 'zice: îUnde este?î”']);
});

test('ebiblia: what a translation does not have, and facts without a table', () => {
  const read = book(65, { '65:001:001': 'Un verset' }, {}, { language: 'ro', names: forty, short: forty });
  const { exportInfo, translation: said } = translation({ code: 'heb', language: 'ro' }, { article: '<p>Copyright: Ion Exemplu</p><p>Un cuvânt înainte.</p>' }, [read]);
  assert.equal(exportInfo.missingBooks.length, 26);
  assert.ok(!exportInfo.missingChapters);
  assert.equal(said.name, 'Română (HEB)');
  assert.deepEqual([said.copyright, said.about], ['Ion Exemplu', 'Un cuvânt înainte.']);
  assert.equal(about('<p>Un cuvânt: și încă unul</p>').foreword, 'Un cuvânt: și încă unul');
});

test('ebiblia: a copyright inside a sentence, and marks of another notation', () => {
  assert.equal(about('<p>Biblia de probă (2007) - Copyright: Editura Exemplu</p>').copyright, 'Editura Exemplu');
  assert.equal(about('<p>The Example Bible is a registered copyright of Example Press. All rights kept.</p>').copyright, 'Example Press');
  assert.equal(about('<p>O traducere fără nimic despre drepturi</p>').copyright, '');
  const names = Array.from({ length: 80 }, (_, i) => `Cartea ${i + 1}`);
  const { book: read } = book(25, { '25:001:001': 'Un verset' }, { '25:001:001:t1': 'Un titlu qa Alef', '25:001:001:f1': 'Vezi xt Lc. 21:38xt* aici' }, { language: 'ro', names, short: names });
  assert.deepEqual(read.chapters[0].headings.map(h => h.text), ['Un titlu', 'Alef']);
  assert.deepEqual(read.chapters[0].verses[0].footnotes.map(n => n.text), ['Vezi Lc. 21:38 aici']);
  assert.equal(read.expectedChapters, 5, 'of the book, not of what came');
});

test('ebiblia: headings and notes that were not answered are said', async () => {
  const answers = { 'nkeys/ebx:*:001:001/': '["01:001:001"]', 'range/ebx:01:*/': '{"01:001:001":"Un verset"}', 'count/ebx:*': '1' };
  const client = {
    text: async url => {
      if (url.endsWith('/app/')) return '<script src="js/app.js?1"></script>';
      if (url.includes('app.js')) return 'app.BIBLES={x:{lang:"ro"}};app.BOOKS=["Geneza"];app.SBOOKS=["Gen"];';
      return answers[url.split('.net/')[1]] ?? null;
    },
  };
  const { incomplete } = await ebiblia.read(client, { key: 'x' });
  assert.match(incomplete, /headings and notes not answered for any book/);
});

test('cantaricrestine: a sung order in one letter', () => {
  const { song } = cantaricrestine({ id: '3', denumire: 'Un rand', descriere: '1. Unu\r\n\r\nR: Refren\r\n\r\n2. Doi\r\n\r\nB: Punte\r\nO: 1 R 2 R B R' });
  assert.deepEqual(song.versions[0].arrangement, ['v1', 'c', 'v2', 'c', 'b1', 'c']);
  assert.ok(!JSON.stringify(text({ song })).includes('O:'));
});

test('resursecrestine: translated into what, and from which song', () => {
  const read = who => lyricsPage(item, page(`<script>window.cantecContent = "1. Un rând";</script>`).replace('Ion Exemplu - traducere Ana Probă', who)).song;
  const said = who => { const song = read(who); return [song.author ?? '', song.authorTranslation ?? '', (song.titles ?? []).join()]; };
  assert.deepEqual(said('Ion Exemplu (Traducere - RO)'), ['Ion Exemplu', '', '']);
  assert.deepEqual(said('Ion Exemplu - Traducere RO - Blessings'), ['Ion Exemplu', '', 'Blessings']);
  assert.deepEqual(said('Ion Exemplu - Traducere RO - Ana Probă'), ['Ion Exemplu', 'Ana Probă', '']);
  const capo = line => lyricsPage(item, page(`<script>window.cantecContent = ${JSON.stringify(`I: ${line}\n\n1. Un rând`)};</script>`)).song.versions[0].capo;
  assert.deepEqual(['Capo 4th fret.', 'Capo pe primul fret', 'Capo / Transpose +1'].map(capo), [4, 1, 1]);
});

test('cantaricrestine: the place of a slide and the title over the words are not sung', () => {
  const lines = raw => cantaricrestine({ id: '4', ...raw })?.song.versions[0].sections.map(s => s.lines.map(l => l.text));
  assert.deepEqual(lines({ denumire: 'Rand nou', descriere: '1 / 2\r\nPrimul rând\r\nal doilea\r\n\r\n2 / 2\r\nAlt rând\r\nși altul' }), [['Primul rând', 'al doilea'], ['Alt rând', 'și altul']]);
  assert.deepEqual(lines({ denumire: 'Rand nou', descriere: 'Primul rând\r\n\r\n3 / 4\r\n\r\nAlt rând' }), [['Primul rând'], ['3 / 4'], ['Alt rând']]);
  assert.deepEqual(lines({ denumire: 'Rand nou I', descriere: 'Rând nou (I)\r\n\r\nRând nou de cântec,\r\nîncă un rând' }), [['Rând nou de cântec,', 'încă un rând']]);
  assert.deepEqual(lines({ denumire: 'Rand nou', descriere: 'Rând nou\r\n\r\nCu totul altul\r\nși încă unul' }), [['Rând nou'], ['Cu totul altul', 'și încă unul']]);
});
