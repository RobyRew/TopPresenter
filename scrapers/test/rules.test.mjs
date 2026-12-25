// The rules every site shares. Every text here is made up.
//   node --test scrapers/test/

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { bars, chart, chord, chordLine, key } from '../lib/chords.mjs';
import { attributes, byClass, elements, linkedData } from '../lib/html.mjs';
import { credits, heading, nameChoruses, orderLine, outline, repeats, stanzas, textLines } from '../lib/song-text.mjs';
import { entities, language, letters, plain, romanian, spelledAsIn } from '../lib/text.mjs';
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

test('chords that players write in their own way, and words that look like chords', () => {
  const symbols = line => chordLine(line, '')?.chords.map(c => c.sym).join(' ') ?? null;
  assert.equal(symbols('F G C /B Am'), 'F G C C/B Am', 'a bass that goes on under the chord');
  assert.equal(symbols('C \\ F C F'), 'C F C F');
  assert.equal(symbols('[inter] G Bm7 | Bm7 Cadd9 | Cadd9 D |'), 'G Bm7 Bm7 Cadd9 Cadd9 D');
  assert.equal(symbols('DSUS EAug Gma7 Cdom7 Gisdim E⁷ C*'), 'Dsus Eaug Gmaj7 C7 G#dim E7 C');
  assert.equal(symbols('Bm7(b5) G(sus4) D(D7) (A)'), 'Bm7(b5) G(sus4) D D7 A', 'a bracket belongs to the chord or stands around it');
  assert.equal(symbols('La, la, la'), null, 'sung');
  assert.deepEqual(chart('C /G\nDoamne, Ție\nE /Am\nȚi-aducem').map(l => l.chords.map(c => c.sym).join(' ')), ['C G', 'E Am'], 'a chart whose slash is no bass');
  assert.equal(chart('Inter: D Bm7\nUn rând').find(l => l.text)?.text, 'Interludiu:');
  assert.deepEqual(bars('D, A, F#m, E').map(c => c.sym), ['D', 'A', 'F#m', 'E']);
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

const labels = shape => shape.sections.map(s => [s.id, s.type, s.repeat ?? 1]);

test('headings with something drawn around them, or a count before them', () => {
  const said = line => { const h = heading(line); return h && [h.kind, h.number, h.repeat, h.rest]; };
  assert.deepEqual(['Pre-Refren:', 'PRE CHORUS 1:', '-CHORUS-', '- refren -', '*Chorus*', 'Strofa #2', 'x3 R: Un rând', 'Ref. 2 /: Un rând :/', 'R. : /Un rând', '» STROFA 1', '» REFREN ↻', 'Pod :'].map(said), [
    ['prechorus', null, 1, ''], ['prechorus', 1, 1, ''], ['chorus', null, 1, ''], ['chorus', null, 1, ''], ['chorus', null, 1, ''], ['verse', 2, 1, ''],
    ['chorus', null, 3, 'Un rând'], ['chorus', 2, 1, '/: Un rând :/'], ['chorus', null, 1, '/Un rând'],
    ['verse', 1, 1, ''], ['chorus', null, 1, ''], ['bridge', null, 1, '']]);
  for (const line of ['- Domnul e-nălțat', '— E Domnul care-o spune —', '2x mai bun', 'preamărit să fie', '• Domnul e aproape', 'Pod peste ape']) assert.equal(said(line), null, line);
});

test('repeat marks as people write them', () => {
  const repeated = text => { const r = repeats(textLines(text)); return [r.repeat, r.lines.map(l => l.text)]; };
  for (const text of ['/ Un rând\nalt rând /', '/Un rând\nalt rând /:', '/: Un rând\nalt rând:  /', '. /: Un rând\nalt rând :/', '//: Un rând\nalt rând ://']) {
    assert.deepEqual(repeated(text), [2, ['Un rând', 'alt rând']], text);
  }
  assert.deepEqual(repeated('Un rând\n/ alt rând / x3'), [1, ['Un rând', '/: alt rând :/ x3']]);
  assert.deepEqual(repeated('El zice: /: Vino :/'), [1, ['El zice: /: Vino :/']]);
  // With no other half it can be anything.
  for (const text of ['/ Un rând\nalt rând', 'Un rând / alt rând', 'Un rând /\nalt rând']) assert.deepEqual(repeated(text), [1, text.split('\n')], text);
});

test('repeat marks with a slip, and one that closes what nothing opened', () => {
  const repeated = text => { const r = repeats(textLines(text)); return [r.repeat, r.lines.map(l => l.text), r.isUneven]; };
  assert.deepEqual(repeated('/; Un rând\nalt rând ;/'), [2, ['Un rând', 'alt rând'], false]);
  assert.deepEqual(repeated('Un rând\nalt rând:  /'), [2, ['Un rând', 'alt rând'], true], 'from the beginning, and noted');
  assert.deepEqual(repeated('Un rând\nalt rând. /X3'), [3, ['Un rând', 'alt rând.'], true]);
  assert.deepEqual(repeated('Un rând :/\nalt rând'), [1, ['Un rând :/', 'alt rând'], true]);
  assert.deepEqual(repeated('Un rând 1/2\nalt rând'), [1, ['Un rând 1/2', 'alt rând'], false]);
});

test('the second half of a title names the chorus of a numbered song too', () => {
  const lyrics = '1. Unu merge pe câmp\n\nCât timp va fi lumină\n\n2. Doi merge pe câmp\n\nAlt text aici';
  assert.deepEqual(labels(read(lyrics, { title: 'Unu merge - Cat timp va fi' })).map(l => l[0]), ['v1', 'c', 'v2', 'c2']);
  assert.deepEqual(read(lyrics, { title: 'Unu merge - Cat timp va fi' }).arrangement, ['v1', 'c', 'v2', 'c2'], 'each verse has its own');
  assert.deepEqual(labels(read(lyrics, { title: 'Unu merge' })).map(l => l[0]), ['v1', 'v1b', 'v2', 'v2b']);
});

test('a sung order in one letter', () => {
  const said = text => { const { lines, order } = orderLine(textLines(text)); return [lines.length, order?.join(' ') ?? null]; };
  assert.deepEqual(said('R: Refren\nO: 1 B R 2 B R C'), [1, '1 B R 2 B R C']);
  assert.deepEqual(said('O: Doamne mare'), [1, null]);
  assert.deepEqual(said('O: A venit'), [1, null]);
});

test('a stanza written again with a count is sung that often', () => {
  assert.deepEqual(read('Unu merge\n\nDoi merge\n\nTrei merge\n\n/: Doi merge :/ x3').arrangement, ['v1', 'c', 'v2', 'c', 'c', 'c']);
});

test('what stands before "1." is not a second first verse', () => {
  assert.deepEqual(labels(read('//: Un rând ://\n\n1. Unu\n\n2. Doi')), [['c', 'chorus', 2], ['v1', 'verse', 1], ['v2', 'verse', 1]]);
  assert.deepEqual(labels(read('Un rând\n\n1. Unu\n\nR: Refren\n\n2. Doi')).map(l => l[0]), ['i', 'v1', 'c', 'v2']);
});

test('an answer in the chorus belongs to it, and a bridge at the end stays there', () => {
  assert.deepEqual(read('1. Unu\n\nR: Refren aici\nE: Vino!\n\n2. Doi\n\n3. Trei').arrangement, ['v1', 'c', 'v2', 'c', 'v3', 'c']);
  assert.deepEqual(read('1. Unu\n\nR: Refren aici\n\n2. Doi\n\nB: Punte').arrangement, ['v1', 'c', 'v2', 'c', 'b1']);
  assert.deepEqual(read('1. Unu\n\n2. Doi\n\nR: Refren aici\n\n3. Trei').arrangement, ['v1', 'v2', 'c', 'v3', 'c']);
});

test('who wrote it is not sung', () => {
  const { lines, about } = credits(textLines('1. Un rând\nCuvinte de aur\nText și muzica: Ion Exemplu\nAutor versuri: Ana Probă\nTradus de: Dan Probă\nPe englezește aici:\nhttps://example.org/x'));
  assert.deepEqual(lines.map(l => l.text), ['1. Un rând', 'Cuvinte de aur']);
  assert.deepEqual(about, ['Text și muzica: Ion Exemplu', 'Autor versuri: Ana Probă', 'Tradus de: Dan Probă', 'Pe englezește aici:', 'https://example.org/x']);
});

test('chords above "R: text" stand over its words', () => {
  const [line] = chart('D         Em\nR: Să răsune iar').filter(l => l.text);
  assert.deepEqual([line.text, line.chords], ['R: Să răsune iar', [{ sym: 'D', pos: 0 }, { sym: 'Em', pos: 10 }]]);
  const shape = outline(nameChoruses(stanzas(chart('1. Unu merge\n\nD         Em\nR: Să răsune iar\n\n2. Doi merge'))));
  assert.deepEqual(shape.sections.map(s => s.id), ['v1', 'c', 'v2']);
  assert.deepEqual(shape.sections[1].lines, [{ text: 'Să răsune iar', chords: [{ sym: 'D', pos: 0 }, { sym: 'Em', pos: 7 }] }]);
  assert.deepEqual(shape.arrangement, ['v1', 'c', 'v2', 'c']);
});

test('a chord in two words, and a major one that says so', () => {
  assert.deepEqual(chordLine('Re min         Sol', 'Un rând despre câmp').chords, [{ sym: 'Dm', pos: 0 }, { sym: 'G', pos: 15 }]);
  assert.deepEqual(chordLine('CM            GM          FM-GM', 'Un rând despre câmp').chords.map(c => c.sym), ['C', 'G', 'F', 'G']);
  assert.equal(chord('CM7'), 'CM7');
});

test('chords in small letters, with a dot, beside a name, played twice', () => {
  assert.deepEqual(['f#m', 'bm', 'c#m7'].map(t => chord(t)), ['F#m', 'Bm', 'C#m7']);
  const symbols = (line, next) => chordLine(line, next)?.chords.map(c => c.sym) ?? null;
  assert.deepEqual(symbols('G. Am'), ['G', 'Am']);
  assert.deepEqual(symbols('D///  A/ E/'), ['D', 'A', 'E']);
  assert.deepEqual(symbols('[INTRO]: Em G D'), ['Em', 'G', 'D']);
  for (const word of ['Amin', ' Amin.', 'Amin! Amin!']) assert.equal(symbols(word, 'Un rând'), null, word);
  const played = chart('Refren: G D\nUn rând nou\n\n2x Em G\n\nIntro: Am G x2');
  assert.deepEqual(played.filter(l => l.text || l.chords).map(l => [l.text, (l.chords ?? []).map(c => c.sym).join(' ')]),
    [['Refren:', ''], ['Un rând nou', 'G D'], ['', 'Em G Em G'], ['Intro x2:', ''], ['', 'Am G']]);
  assert.deepEqual(labels(outline(nameChoruses(stanzas(played)))), [['c', 'chorus', 1], ['int1', 'interlude', 1], ['i', 'intro', 2]]);
});

test('letters that were lost on the way are put back, and a question stays one', () => {
  assert.deepEqual(['glori?ed', 'satis?ed', 'over?ows', 'a?ection', 'Are you satisfied?Yes'].map(letters), ['glorified', 'satisfied', 'overflows', 'affection', 'Are you satisfied?Yes']);
  assert.deepEqual(['ve?nic', 'via?a', 'gre?urile', 'Cine ești?Tu', 'ce?pentru', 'watch?v=abc'].map(t => romanian(t, '')), ['veșnic', 'viața', 'greșurile', 'Cine ești?Tu', 'ce?pentru', 'watch?v=abc']);
});
