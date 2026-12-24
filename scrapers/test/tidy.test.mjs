// Older files read again without their site. Invented songs only.

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { VERSION } from '../lib/tpsong.mjs';
import { chartHeading } from '../lib/song-text.mjs';
import { line, spelled, tidy, unbroken, withoutPage, withoutTheNext } from '../tidy.mjs';

const older = (source, song) => ({ schemaVersion: '1.0.0', format: 'TopPresenter Song', exportInfo: { source, exportDate: '2026-06-22', exporterVersion: '1.0.0' }, song });
const section = (id, type, label, ...lines) => ({ id, type, label, order: 0, lines: lines.map(l => (typeof l === 'string' ? { text: l } : l)) });

test('a chord stays at its letter when letters before it change', () => {
  assert.deepEqual(line({ text: 's\u0327i ca\u0302nt', chords: [{ sym: 'G', pos: 4 }] }), { text: 'și cânt', chords: [{ sym: 'G', pos: 3 }] });
  assert.deepEqual(line({ text: 'Un rând', chords: [{ sym: 'E<div class="chord">A', pos: 3 }, { sym: '[D', pos: 6 }] }).chords, [{ sym: 'E', pos: 3 }, { sym: 'A', pos: 5 }, { sym: 'D', pos: 6 }]);
});

test('bars are chords, and words are words', () => {
  assert.deepEqual(line({ text: '|  Em / / / | D/F# / / / |' }), { text: '', chords: [{ sym: 'Em', pos: 0 }, { sym: 'D/F#', pos: 3 }] });
  assert.deepEqual(line({ text: 'C // G // D/F#' }).chords.map(c => c.sym), ['C', 'G', 'D/F#']);
  for (const text of ['A', 'E', 'Amin', 'Amin Amin', 'Da / Da', 'Am un Domn']) assert.deepEqual(line({ text }), { text });
});

test('headings of a chart', () => {
  const kind = text => { const h = chartHeading(text); return h && [h.kind, h.number, h.repeat]; };
  assert.deepEqual(kind('Verse 1 (Agnus Dei)'), ['verse', 1, 1]);
  assert.deepEqual(kind('Final Chorus'), ['chorus', null, 1]);
  assert.deepEqual(kind('Bridge |2X|'), ['bridge', null, 2]);
  assert.deepEqual(kind('Half-Chorus'), ['chorus', null, 1]);
  for (const text of ['Corona de espinas', 'Final mente libre', 'Tag along with me', 'Versuri noi']) assert.equal(chartHeading(text), null, text);
});

test('a song of worshiptogether.com: the fields that ran into one another', () => {
  const { song, exportInfo } = tidy(older('worshiptogether.com', {
    title: 'A Line', language: 'en', author: 'Ann Example, Ben Sample Theme(s):', copyright: 'copyright/">Copyright', ccliNumber: '1', themes: ['Praise', 'Slow', 'Some Label'],
    versions: [{ name: '', language: 'en', key: 'G', tempo: '70', arrangement: ['i1', 'v1', 'v2', 'v1'], sections: [
      section('i1', 'intro', 'Intro', '| G / / / | C |'), section('v1', 'verse', 'Verse 1', 'The first line of it', 'and the second'), section('v2', 'verse', 'Verse', 'Final Chorus', 'You are the one we sing to'),
    ] }],
    _extensions: { worshipTogether: { url: 'https://www.worshiptogether.com/songs/a-line/', slug: 'a-line', artists: 'Ann Example', tempoLabel: 'Slow', scripture: 'Psalm 1:1' } },
  }));
  assert.deepEqual([song.author, song.copyright, song.themes, song.notes], ['Ann Example, Ben Sample', undefined, ['Praise'], 'Scripture: Psalm 1:1']);
  assert.deepEqual(song.versions[0].sections.map(s => [s.id, s.label]), [['i', 'Intro'], ['v1', 'Verse 1'], ['c', 'Final Chorus']]);
  assert.deepEqual(song.versions[0].arrangement, ['i', 'v1', 'c', 'v1']);
  assert.equal(exportInfo.exporterVersion, '1.0.0', 'its page may still replace it');
});

test('a song of melodia.ro: letters, language, and nothing the page only gave as an example', () => {
  const made = tidy(older('melodia.ro', {
    title: 'Glorie Ţie', language: 'ro', themes: [], author: 'Link">', authorMusic: '', authorWords: '', copyright: '',
    versions: [{ name: '', language: 'ro', key: 'C', capo: 0, tempo: '', timeSignature: '', source: 'https://melodia.ro/cantari/Glorie-Ţie', arrangement: ['v1', 'c1', 'v2', 'c1'],
      sections: [section('v1', 'verse', 'Strofa 1', 'Îţi cânt şi azi'), section('c1', 'chorus', 'Refren 1', 'Glorie Ţie'), section('v2', 'verse', 'Strofa 2', 'Un rând nou')] }],
    _extensions: { melodia: { id: '1', slug: 'Glorie-Ţie', availableCapos: [0], anatomiaEvangheliei: { score: 4 } } },
  }));
  assert.deepEqual([made.song.title, made.song.author, made.song._extensions.melodia], ['Glorie Ție', undefined, { id: '1', slug: 'Glorie-Ţie' }]);
  assert.deepEqual(made.song.versions[0].sections.map(s => s.lines[0].text), ['Îți cânt și azi', 'Glorie Ție', 'Un rând nou']);
  assert.deepEqual(made.song.versions[0].arrangement, ['v1', 'c', 'v2', 'c']);
});

test('a Bible: its text in today’s letters, its notes as they are', () => {
  const bible = spelled({ format: 'TopPresenter Bible', translation: { language: 'ro', name: 'Ediţia' }, books: [{ name: 'Facerea', chapters: [{ number: 1, verses: [{ number: 1, text: 'şi ºi mã', footnotes: [{ marker: 'a', text: 'ebr. ṭov, şi' }] }] }] }] });
  const [verse] = bible.books[0].chapters[0].verses;
  assert.deepEqual([bible.translation.name, verse.text, verse.footnotes[0].text], ['Ediția', 'și și mă', 'ebr. ṭov, și']);
});

test('a second time changes nothing', () => {
  const sections = [section('v1', 'verse', 'Verse 1', 'The first line of it', 'and the second'), section('c1', 'chorus', 'Chorus 2X', 'You are the one we sing to'), section('b', 'bridge', 'Bridge', 'And we will sing it, x2')];
  const chart = older('worshiptogether.com', {
    title: 'A Line', language: 'en', author: 'Ann Example', copyright: '', ccliNumber: '1', themes: [],
    versions: [{ name: '', language: 'en', key: 'G', tempo: '70', arrangement: ['v1', 'c1', 'b', 'c1'], sections }],
    _extensions: { worshipTogether: { url: 'https://www.worshiptogether.com/songs/a-line/', slug: 'a-line', artists: 'Ann Example', tempoLabel: 'Slow', scripture: '' } },
  });
  const page = older('melodia.ro', {
    title: 'Glorie Ţie', language: 'ro', themes: [], author: '', authorMusic: '', authorWords: '', copyright: '',
    versions: [{ name: '', language: 'ro', key: 'C', capo: 0, tempo: '', timeSignature: '', source: '', arrangement: ['v1', 'c1'],
      sections: [section('v1', 'verse', 'Strofa 1', 'Îţi cânt şi azi', 'cu tot ce am'), section('c1', 'chorus', 'Refren 1', '/: Glorie Ţie, Domnul meu', 'în veci de veci :/ x3')] }],
    _extensions: { melodia: { id: '1', slug: 'Glorie-Ţie' } },
  });
  for (const document of [chart, page]) {
    const once = tidy(document);
    assert.ok(once.song.versions[0].sections.some(s => s.repeat > 1));
    assert.deepEqual(tidy(once), once);
  }
});

test('a second time keeps what only the first one could know', () => {
  const once = {
    schemaVersion: '1.0.0', format: 'TopPresenter Song', exportInfo: { source: 'cantaricrestine.ro', exporterVersion: '1.0.0', tidied: '2.0.0' },
    song: {
      title: 'Glorie Ție', language: 'ro', songNumber: '7', songbook: { name: 'Un caiet', number: '7' }, notes: 'Pe melodia altei cântări',
      versions: [{ name: '', language: 'ro', source: 'https://example.org/7', arrangement: ['v1', 'c', 'v2', 'c'],
        sections: [section('v1', 'verse', 'Strofa 1', 'Îți cânt și azi, Domnul meu'), section('c', 'chorus', 'Refren', 'Glorie Ție în veci'), section('v2', 'verse', 'Strofa 2', 'Un rând nou pentru Tine')] }],
      _extensions: { cantaricrestine: { id: '7', category: 'cn', categoryName: 'Un caiet', sungOrder: '1 R 2 R' } },
    },
  };
  const { song, exportInfo } = tidy(once);
  const said = ({ songbook, songNumber, notes, versions: [{ source, arrangement, sections }], _extensions: { cantaricrestine: { id, category, sungOrder } } }) =>
    ({ songbook, songNumber, notes, source, arrangement, words: sections.map(s => s.lines.map(l => l.text)), id, category, sungOrder });
  assert.deepEqual(said(song), said(once.song));
  assert.deepEqual([exportInfo.exporterVersion, exportInfo.tidied], ['1.0.0', VERSION]);
});

test('a link or an author under the last verse is no line of the song', () => {
  const page = older('melodia.ro', {
    title: 'Glorie Ție', language: 'ro', themes: [], author: '', authorMusic: '', authorWords: '', copyright: '',
    versions: [{ name: '', language: 'ro', key: 'C', capo: 0, tempo: '', timeSignature: '', source: '', arrangement: ['v1', 'v2'],
      sections: [section('v1', 'verse', 'Strofa 1', 'Îți cânt și azi, Domnul meu', 'Celui ve?nic, via?a mea'), section('v2', 'verse', 'Strofa 2', 'Versuri: Ion Popescu', 'https:/www. youtube. com/watch? v=abc')] }],
    _extensions: { melodia: { id: '1', slug: 'glorie-tie' } },
  });
  const once = tidy(page), { song } = once;
  assert.deepEqual(song.versions[0].sections.map(s => s.lines.map(l => l.text)), [['Îți cânt și azi, Domnul meu', 'Celui veșnic, viața mea']]);
  assert.match(song.notes, /Versuri: Ion Popescu\nhttps:\/\/www\.youtube\.com\/watch\?v=abc/);
  assert.deepEqual(tidy(once), once);
});

test('headings typed into the words, and halves of chords', () => {
  const page = older('melodia.ro', {
    title: 'Tată din cer', language: 'ro', themes: [], author: '', authorMusic: '', authorWords: '', copyright: '',
    versions: [{ name: '', language: 'ro', key: 'C', capo: 0, tempo: '', timeSignature: '', source: '', arrangement: ['v1', 'v2', 'v3'],
      sections: [section('v1', 'verse', 'Strofa 1', 'Din adâncul inimii mele'), section('v2', 'verse', 'Strofa 2', '[Refren]', 'Tată din cer, Tu ești sfânt'), section('v3', 'verse', 'Strofa 3', '[Strofa 2]', 'Mi-ai dat destul în viață', '[C]', 'Tată din cer, Tu ești sfânt')] }],
    _extensions: { melodia: { id: '1', slug: 'tata-din-cer' } },
  });
  const [version] = tidy(page).song.versions;
  assert.deepEqual(version.sections.map(s => [s.type, s.lines.map(l => l.text)]), [
    ['verse', ['Din adâncul inimii mele']], ['chorus', ['Tată din cer, Tu ești sfânt']], ['verse', ['Mi-ai dat destul în viață']]]);
  assert.equal(version.arrangement.length, 4);
  const half = text => unbroken({ text }).map(l => [l.text, ...(l.chords ?? []).map(c => `${c.sym}@${c.pos}`)]);
  assert.deepEqual(half('te-am iubit[B7'), [['te-am iubit', 'B7@11']]);
  assert.deepEqual(half('de aș fius2]]'), [['de aș fi']]);
  assert.deepEqual(half('Tu să rămâi]\nNimeni ca Tine'), [['Tu să rămâi'], ['Nimeni ca Tine']]);
  assert.deepEqual(half('[Şi Duhul zice'), [['[Şi Duhul zice']]);
});

test('the page behind the last words is no part of the song', () => {
  const cut = (...texts) => withoutPage(texts.map(text => ({ text }))).map(l => l.text);
  assert.deepEqual(cut('Tot de tine', 'eu mă țin\n      \n\n  \n   S1\n   R\n   S2\n  \n\n  // Copy handler for song lyrics', " and\n  document.addEventListener('DOMContentLoaded', function() {", '}'), ['Tot de tine', 'eu mă țin']);
  assert.deepEqual(cut('Tot de tine\n   \n\n   S1\n   R\n   S2'), ['Tot de tine']);
  assert.deepEqual(cut('Cu tot ce sunt\nȚie mă închin\n\n   \nÎn brațul Tău'), ['Cu tot ce sunt\nȚie mă închin\n\n   \nÎn brațul Tău']);
});

test('a section ends where a line goes on with the first line of another', () => {
  const run = (...sections) => withoutTheNext(sections.map(lines => ({ lines: lines.map(text => ({ text })) }))).map(s => s.lines.map(l => l.text));
  assert.deepEqual(run(['Doamne, ia inima mea', 'Tu pe mine mă-nconjori\nNu mă lăsa, ține-mă', 'Nu mă lăsa'], ['Nu mă lăsa, ține-mă', 'Nu mă lăsa']),
    [['Doamne, ia inima mea', 'Tu pe mine mă-nconjori'], ['Nu mă lăsa, ține-mă', 'Nu mă lăsa']]);
  assert.deepEqual(run(['Aleluia', 'Slavă Lui\nCântați'], ['Alt vers']), [['Aleluia', 'Slavă Lui', 'Cântați'], ['Alt vers']]);
  // The one that follows was cut short itself: what it lacks is behind it here.
  assert.deepEqual(run(['Și peste ani', 'cum altul nu-i!\n\nÎn toate se vede', 'Și dragostea-Ți[G', 'Iar stelele-mi spun'], ['În toate se vede', 'Și dragostea-Ți[G']),
    [['Și peste ani', 'cum altul nu-i!'], ['În toate se vede', 'Și dragostea-Ți', 'Iar stelele-mi spun']]);
});

test('a chord stuck to the last word goes over it', () => {
  const read = text => { const [l] = unbroken({ text }); return [l.text, ...(l.chords ?? []).map(c => `${c.sym}@${c.pos}`)]; };
  assert.deepEqual(read('Sufletul meu însetează după TineG'), ['Sufletul meu însetează după Tine', 'G@32']);
  assert.deepEqual(read('Azi este lumină și cerul senin,C#m'), ['Azi este lumină și cerul senin,', 'C#m@31']);
  assert.deepEqual(read('m-ai scos din întuneric la lumina7'), ['m-ai scos din întuneric la lumina']);
  assert.deepEqual(read('Așa eu Te doresc./B'), ['Așa eu Te doresc.']);
  for (const same of ['E sol#m', 'Tu ești A și Z', 'Psalmul 119', 'Isus, Mesia', 'Slavă Lui x2', 'ISUS DOMNUL']) assert.deepEqual(read(same), [same]);
});
