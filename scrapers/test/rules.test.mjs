// The rules every site shares. Every text here is made up.
//   node --test scrapers/test/

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { chart, chord, chordLine, key } from '../lib/chords.mjs';
import { attributes, byClass, elements, linkedData } from '../lib/html.mjs';
import { heading, nameChoruses, orderLine, outline, repeats, stanzas, textLines } from '../lib/song-text.mjs';
import { entities, language, plain, romanian } from '../lib/text.mjs';
import { songDocument } from '../lib/tpsong.mjs';
import { verse } from '../lib/bible-text.mjs';

const read = (text, options) => outline(nameChoruses(stanzas(textLines(text)), options?.title), options);
const first = shape => Object.fromEntries(shape.sections.map(s => [s.id, s.lines[0].text]));

test('entities, tags and the two ways to write ș', () => {
  assert.equal(entities('a &amp; b &#537; &#x21B; &icirc;'), 'a & b ș ț î');
  assert.equal(plain('<p>un\n <b>rând</b></p>'), 'un rând');
  assert.equal(romanian('şi ţara'), 'și țara');
});

test('a language is named only when the words show it', () => {
  assert.equal(language('Astăzi mergem pe câmpul acesta verde și cântăm împreună pentru că este frumos'), 'ro');
  assert.equal(language('Today we walk along the green field and sing together because the day is lovely'), 'en');
  assert.equal(language('la la la'), '');
});

test('what is a heading and what is a line of lyrics', () => {
  assert.deepEqual(['2. Un rând', 'R: Un rând', '[Chorus 2]', 'STROFA 3:', 'Refren x2'].map(l => { const h = heading(l); return [h.kind, h.number, h.repeat, h.rest]; }), [
    [null, 2, 1, 'Un rând'], ['chorus', null, 1, 'Un rând'], ['chorus', 2, 1, ''], ['verse', 3, 1, ''], ['chorus', null, 2, '']]);
  for (const line of ['E o zi nouă', 'Corul cântă lin', 'C. S. Popescu', '3 zile am mers']) assert.equal(heading(line)?.kind ?? null, null, line);
});

test('a hymn sings its chorus after every verse', () => {
  const shape = read('1. Unu merge\nîncet\n\nR: Refrenul nostru\n\n2. Doi merge\n\n3. Trei merge');
  assert.deepEqual(first(shape), { v1: 'Unu merge', c: 'Refrenul nostru', v2: 'Doi merge', v3: 'Trei merge' });
  assert.deepEqual(shape.arrangement, ['v1', 'c', 'v2', 'c', 'v3', 'c']);
  assert.equal(shape.inferred, true);
});

test('the order a site gives wins over the one it is written in', () => {
  const { lines, order } = orderLine(textLines('Ordine: 1 R 2 R R\n1. Unu\n\nR: Refren aici\n\n2. Doi'));
  const shape = outline(nameChoruses(stanzas(lines)), { order });
  assert.deepEqual(shape.arrangement, ['v1', 'c', 'v2', 'c', 'c']);
  assert.ok(!JSON.stringify(shape.sections).includes('Ordine'));
});

test('a stanza written again is sung again and not stored again', () => {
  const shape = read('Primul rând aici\n\nAl doilea fel\n\nAlt rând aici\n\nAl doilea fel');
  assert.equal(shape.sections.length, 3);
  assert.equal(shape.arrangement.length, 4);
  assert.equal(shape.sections.find(s => s.type === 'chorus').lines[0].text, 'Al doilea fel');
});

test('two sections never share an id', () => {
  const shape = read('1. Unu\n\n1. Alt unu\n\nR: Refren\n\nR: Alt refren');
  assert.equal(new Set(shape.sections.map(s => s.id)).size, shape.sections.length);
});

test('a repeat of the whole stanza is a number, one of some lines stays in the text', () => {
  const whole = repeats(textLines('/: Un rând\nalt rând :/ x3'));
  assert.equal(whole.repeat, 3);
  assert.deepEqual(whole.lines.map(l => l.text), ['Un rând', 'alt rând']);
  const some = repeats(textLines('Un rând\n/: alt rând :/'));
  assert.equal(some.repeat, 1);
  assert.match(some.lines[1].text, /\/: alt rând :\//);
});

test('chords in letters, in solfège, and what only looks like one', () => {
  assert.deepEqual(['G', 'F#m7', 'C/E', 'Sol', 'Bb', 'e', 'N.C.'].map(t => chord(t)), ['G', 'F#m7', 'C/E', 'G', 'Bb', 'Em', 'N.C.']);
  assert.equal(chord('lam', { lowerIsMinor: true }), 'Am');
  for (const word of ['Domn', 'Bine', 'mare', 'Gata']) assert.equal(chord(word), null, word);
  assert.equal(chordLine('La mi se pare', ''), null);
  assert.equal(key('Re major'), 'D');
});

test('chords stand over the letters they were written over', () => {
  const [line] = chart('G      C\nUn rând nou').filter(l => l.text);
  assert.deepEqual(line, { text: 'Un rând nou', chords: [{ sym: 'G', pos: 0 }, { sym: 'C', pos: 7 }] });
});

test('elements are found whatever their other attributes are', () => {
  const html = '<div data-x="1" class="a  row"><div>in</div></div><div class=\'row\' id=z>two</div><p class="rowing">no</p>';
  assert.deepEqual(byClass(html, 'row').map(e => e.inner), ['<div>in</div>', 'two']);
  assert.deepEqual(attributes('a="1" b=\'2\' c=3 d'), { a: '1', b: '2', c: '3', d: '' });
  assert.equal(elements('<a title="x > y">z</a>', e => e.tag === 'a')[0].inner, 'z');
  assert.equal(linkedData('<script type="application/ld+json">{"@type":"Song","name":"N"}</script><script type="application/ld+json">{bad</script>').Song.name, 'N');
});

test('a verse: its text is its runs joined', () => {
  const read = verse('Un <span class="isus">cuvânt rostit</span> aici<sup>1</sup>', { book: 43 });
  assert.equal(read.runs.map(r => r.text).join(''), read.text);
  assert.equal(read.text, 'Un cuvânt rostit aici');
  assert.deepEqual(read.runs.filter(r => r.kind === 'woc').map(r => r.text.trim()), ['cuvânt rostit']);
});

test('a document leaves out what the site does not say', () => {
  const document = songDocument({ source: 'example.org', outline: read('Un rând'), song: { title: 'T', author: '', themes: [], songbook: null }, version: { key: '' }, extra: { key: 'x', fields: { id: '1', none: '' } } });
  assert.equal(document.format, 'TopPresenter Song');
  assert.ok(!('author' in document.song) && !('themes' in document.song) && !('songbook' in document.song));
  assert.deepEqual(document.song._extensions.x, { id: '1' });
});

test('no space is left before the end of a line of poetry', () => {
  for (const html of ['Un rând, <br> al doilea', 'Un rând, <span class="isus"> <br>al doilea</span>', 'Un rând,<br/>al doilea ']) {
    const read = verse(html);
    assert.equal(read.text, 'Un rând,\nal doilea', html);
    assert.equal(read.runs.map(r => r.text).join(''), read.text);
  }
});

test('where a site writes out every time a section is sung, nothing is added', () => {
  const units = nameChoruses(stanzas(textLines('1. Unu\n\nR: Refren aici\n\n2. Doi\n\n3. Trei')));
  assert.deepEqual(outline(units, { isSung: true }).arrangement, ['v1', 'c', 'v2', 'v3']);
});
