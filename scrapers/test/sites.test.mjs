// Each site's pages, in the shape they had in December 2026, with made-up words.

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { song as cantaricrestine } from '../sites/cantaricrestine.mjs';
import { book, catalogue, targets } from '../sites/ebiblia.mjs';
import { page as melodia } from '../sites/melodia.mjs';
import { chordsPage, lyricsPage } from '../sites/resursecrestine.mjs';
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
