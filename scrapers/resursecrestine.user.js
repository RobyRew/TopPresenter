// ==UserScript==
// @name         resursecrestine.ro → TopPresenter
// @namespace    toppresenter.resursecrestine
// @version      3.0.0
// @description  Lyrics and chord charts of resursecrestine.ro: the open song or all of them.
// @match        https://www.resursecrestine.ro/*
// @match        https://resursecrestine.ro/*
// @run-at       document-idle
// @noframes
// @grant        none
// ==/UserScript==

// Made by build-userscripts.mjs from lib/, sites/ and userscript/: change those.

(() => {
'use strict';
const modules = {};

modules['lib/text.mjs'] = (() => {
// What every site needs of text: entities, tags, Romanian letters, comparing
// words, and which language a song is in.

const NAMED = {
  amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ', hellip: '…', ndash: '–', mdash: '—', rsquo: '’', lsquo: '‘',
  rdquo: '”', ldquo: '“', bdquo: '„', sbquo: '‚', laquo: '«', raquo: '»', copy: '©', reg: '®', deg: '°', middot: '·', bull: '•',
  para: '¶', sect: '§', iexcl: '¡', iquest: '¿', ordf: 'ª', ordm: 'º', frac12: '½', times: '×', shy: '', zwnj: '', zwj: '',
  aacute: 'á', agrave: 'à', acirc: 'â', auml: 'ä', atilde: 'ã', aring: 'å', aelig: 'æ', abreve: 'ă', ccedil: 'ç', eacute: 'é',
  egrave: 'è', ecirc: 'ê', euml: 'ë', iacute: 'í', igrave: 'ì', icirc: 'î', iuml: 'ï', ntilde: 'ñ', oacute: 'ó', ograve: 'ò',
  ocirc: 'ô', ouml: 'ö', otilde: 'õ', oslash: 'ø', oelig: 'œ', scedil: 'ş', scaron: 'š', szlig: 'ß', tcedil: 'ţ', uacute: 'ú',
  ugrave: 'ù', ucirc: 'û', uuml: 'ü', yacute: 'ý', zcaron: 'ž',
};

function entities(text) {
  return String(text ?? '').replace(/&(?:#x([0-9a-f]+)|#(\d+)|([a-z][a-z0-9]*));/gi, (all, hex, dec, name) => {
    if (name) {
      if (name in NAMED) return NAMED[name];
      const lower = NAMED[name.toLowerCase()];
      return lower && /^[A-Z]/.test(name) ? lower.toUpperCase() : all;
    }
    const code = hex ? parseInt(hex, 16) : +dec;
    return code > 0 && code <= 0x10ffff ? String.fromCodePoint(code) : '';
  });
}

/** One line of text out of a piece of HTML. */
const plain = html => entities(String(html ?? '').replace(/<[^>]+>/g, ' ')).replace(/[\s\u00a0]+/g, ' ').trim();

/** The letters Romanian is written with: ş and ţ with a comma, not a cedilla. */
const romanian = text => String(text ?? '').replace(/[\u015e\u015f\u0162\u0163]/g, c => ({ Ş: 'Ș', ş: 'ș', Ţ: 'Ț', ţ: 'ț' })[c]);

const fold = text => String(text ?? '').normalize('NFD').replace(/\p{M}+/gu, '').toLowerCase();

/** The words alone, to tell whether two stanzas are the same one. */
const words = text => fold(text).replace(/[^\p{L}\p{N}]+/gu, ' ').trim();

/**
 * A title as the lyrics spell it. Sites keep titles without diacritics
 * ("Aduceti-i"), while the same words stand in the first verse with them.
 */
function spelledAsIn(title, lyrics) {
  const wanted = words(title);
  if (!wanted || /[^\x00-\x7f]/.test(title)) return title;
  // Each folded word of the lyrics with where it stands.
  const found = [...String(lyrics).matchAll(/[\p{L}\p{N}\p{M}]+/gu)].map(m => ({ word: words(m[0]), from: m.index, to: m.index + m[0].length }));
  const parts = wanted.split(' ');
  for (let i = 0; i + parts.length <= found.length; i++) {
    if (!parts.every((part, k) => found[i + k].word === part)) continue;
    // The title's own punctuation and capitals, with the letters of the lyrics.
    let k = i;
    return title.replace(/[\p{L}\p{N}]+/gu, word => {
      const { from, to } = found[k++] ?? {};
      if (from === undefined) return word;
      const letters = String(lyrics).slice(from, to);
      return [...letters].map((c, at) => {
        const own = word[at];
        return own && own === own.toUpperCase() && own !== own.toLowerCase() ? c.toUpperCase() : c.toLowerCase();
      }).join('');
    });
  }
  return title;
}

const COMMON = {
  ro: 'si sa in cu pe la ce nu ca din mai tu te eu ne lui este domnul sfant isus esti meu mea numai pentru cand toate slava',
  en: 'the and of to in is you your my i that with for lord we all me his are be holy jesus will from love',
  es: 'el la de que y en los tu mi se por con las su eres senor para una santo jesus gloria',
  pt: 'o a de que e em os teu meu eu por com seu nao senhor para uma santo jesus voce',
  it: 'il la di che e in gli tuo mio per con sei signore una santo gesu non sono nel',
  fr: 'le la de que et en les ton mon je par avec est seigneur pour une saint jesus nous vous dans',
  de: 'der die das und ist in du dein mein ich mit herr fur ein nicht wir jesus dich zu den',
  hu: 'a az es hogy nem te en is az isten uram jezus van mert ki minden csak mint meg',
};
const TABLE = Object.fromEntries(Object.entries(COMMON).map(([code, list]) => [code, new Set(list.split(' '))]));

/** '' when it could be two languages: an empty one is asked for later, a wrong one is believed. */
function language(text) {
  const lines = String(text).split('\n'), quarter = Math.ceil(lines.length / 4);
  // A song printed in two languages, one after the other.
  const parts = new Set([0, 1, 2, 3].map(i => guess(lines.slice(i * quarter, (i + 1) * quarter).join('\n'))).filter(Boolean));
  return parts.size > 1 ? '' : guess(text);
}

function guess(text) {
  const all = words(text).split(' ').filter(Boolean);
  if (all.length < 8) return '';
  if (/[\u0400-\u04ff]/.test(text)) return /[ыэъё]/i.test(text) ? 'ru' : /[їєґ]/i.test(text) ? 'uk' : '';
  const scores = Object.entries(TABLE).map(([code, table]) => [code, all.filter(w => table.has(w)).length / all.length]);
  // Letters only one of them has.
  for (const score of scores) {
    if (score[0] === 'ro' && /[ăâîșțşţ]/i.test(text)) score[1] += 0.25;
    if (score[0] === 'hu' && /[őű]/i.test(text)) score[1] += 0.25;
    if (score[0] === 'es' && /[ñ¿¡]/i.test(text)) score[1] += 0.25;
    if (score[0] === 'pt' && /[ãõ]/i.test(text)) score[1] += 0.25;
  }
  scores.sort((a, b) => b[1] - a[1]);
  return scores[0][1] >= 0.12 && scores[0][1] >= scores[1][1] * 1.4 ? scores[0][0] : '';
}
return { entities, plain, romanian, fold, words, spelledAsIn, language };
})();

modules['lib/song-text.mjs'] = (() => {
// The lyrics of a song as a site has them → sections and the order they are
// sung in. The same rules as SongOutline.swift in the app: a heading is a whole
// word and what may follow it, a stanza that comes back is one section, and no
// two sections have one id.

const { fold, words } = modules['lib/text.mjs'];

// ── Headings ────────────────────────────────────────────────────────────────

const KINDS = {
  verse: 'v verse vers verset verso versul strofa strophe estrofa couplet versszak куплет строфа',
  chorus: 'c r ref refren refrenul refrain refrao chorus cor corul coro estribillo припев приспів',
  bridge: 'b bridge punte puntea puente pont ponte bruecke brucke мост',
  prechorus: 'p prechorus prerefren prerefrain prestribillo preestribillo precoro prerefrao',
  intro: 'i intro introducere introduccion introduction introducao introduzione',
  ending: 'e ending end outro final finale coda incheiere',
  tag: 't tag',
  interlude: 'interlude interludiu interludio instrumental solo vamp turnaround channel breakdown',
  other: 's special',
};
const KIND = new Map(Object.entries(KINDS).flatMap(([kind, list]) => list.split(' ').map(word => [fold(word), kind])));
const ROMAN = { i: 1, ii: 2, iii: 3, iv: 4, v: 5, vi: 6, vii: 7, viii: 8 };

/**
 * "2. Text", "R: Text", "[Chorus 2]", "Refren x2", "STROFA 3:" → {kind, number,
 * part, repeat, label, rest, at}, or null for a line of lyrics. `at` is where
 * `rest` starts in the line: chords above it count their columns from there.
 */
function heading(line) {
  let text = line.trim();
  const wrapped = /^[[(].*[\])]:?$/.test(text) && text.length > 2;
  const inner = wrapped ? text.replace(/^[[(]\s*/, '').replace(/\s*[\])]:?$/, '') : text.replace(/^[#*]+\s*/, '');
  const whole = out => ({ number: null, part: '', repeat: 1, rest: '', at: line.length, label: '', ...out });
  const rest = after => ({ rest: after.trim(), at: after.trim() ? line.lastIndexOf(after.trim()) : line.length });

  let m = inner.match(/^(\d{1,3})\s*(?:[.)]\s*(?!\d)(.*))?$/s);
  if (m) return whole({ kind: null, number: +m[1], ...rest(m[2] ?? '') });

  m = inner.match(/^(pre[\s-]?)?(\p{L}{1,16})(?!\p{L})(.*)$/su);
  if (!m) return null;
  const word = fold((m[1] ?? '').replace(/[\s-]/g, '') + m[2]);
  const kind = KIND.get(word) ?? (word.startsWith('pre') && KIND.get(word.slice(3)) === 'chorus' ? 'prechorus' : undefined);
  if (!kind) return null;
  let tail = m[3], number = null, part = '', repeat = 1, marked = false;
  const take = re => { const hit = tail.match(re); if (hit) tail = tail.slice(hit[0].length); return hit; };

  let hit = take(/^\s*(\d{1,3})(?!\s*[x×])([a-z](?!\p{L}))?/iu);
  if (hit) { number = +hit[1]; part = (hit[2] ?? '').toLowerCase(); }
  else if ((hit = take(/^\s+([ivx]{1,4})(?![\p{L}])/iu)) && ROMAN[hit[1].toLowerCase()]) number = ROMAN[hit[1].toLowerCase()];
  else if (hit) tail = hit[0] + tail;
  if (take(/^\s*[.:]+/)) marked = true;
  if ((hit = take(/^\s*\(?\s*(?:[x×]\s*(\d{1,2})|(\d{1,2})\s*[x×]|bis)\s*\)?(?![\p{L}\d])/iu))) {
    repeat = +(hit[1] ?? hit[2] ?? 2);
    if (take(/^\s*[.:]+/)) marked = true;
  }
  if (tail.trim()) {
    if (!marked) return null;
    // "C. S. Lewis" is a name, "R. Aleluia" a response.
    if (word.length === 1 && word !== 'r' && number === null && !/^\S*\s*:/.test(inner)) return null;
  } else if (word.length === 1 && m[2] !== 'R' && !wrapped && number === null && !marked) {
    return null;                                            // "E" is a word
  }
  return whole({ kind, number, part, repeat, word, label: tail.trim() || word.length === 1 ? '' : text.replace(/^[[(#*\s]+|[\])\s:.]+$/g, ''), ...rest(tail) });
}

// ── Repeats ─────────────────────────────────────────────────────────────────

const OPEN = /(?:\/{1,2}|\|{1,2}|\[)\s?:/g;
const CLOSE = /:\s?(?:\/{1,2}|\|{1,2}|\])/g;
const COUNT = String.raw`\(?\s*\/?\s*(?:[x×]\s*(\d{1,2})|(\d{1,2})\s*[x×]|bis(?:\s*(\d{1,2}))?)(?:\s*ori)?\s*\)?`;

/**
 * Marks written one way, "/: … :/ x3", and `repeat` for a stanza that is
 * repeated whole. Marks around some of its lines stay in the text: as a repeat
 * of the whole stanza they made the congregation sing the rest twice too.
 */
function repeats(lines) {
  let out = lines.map(raw => {
    // "/ … / 2x" is the same thing without its colons.
    const bare = raw.text.match(/^\s*\/(?![:/])\s*(.+?)\s*\/\s*(\d)\s*[x×]\s*$/);
    const line = bare && !raw.chords?.length ? { ...raw, text: `/: ${bare[1]} :/ x${bare[2]}` } : raw;
    // An opening mark that ends a line was meant to close it.
    const text = line.text.replace(/(?:\/{1,2}|\|{1,2}):\s*$/, m => (/:\s?[/|]/.test(line.text) ? m : ':/'))
      .replace(CLOSE, ':/').replace(OPEN, '/:');
    return shifted(line, text);
  });
  const all = out.map(l => l.text).join('\n');
  const opens = all.split('/:').length - 1, closes = all.split(':/').length - 1;
  let repeat = 1;

  const alone = out.length > 1 && out.at(-1).text.trim().match(new RegExp(`^${COUNT}$`, 'i'));
  if (alone && !opens && !closes) return { lines: out.slice(0, -1), repeat: +(alone[1] ?? alone[2] ?? alone[3] ?? 2), isUneven: false };

  const end = all.match(new RegExp(String.raw`:\/\s*(?:${COUNT})?\s*[.,;!]?\s*$`, 'i'));
  if (opens === 1 && closes === 1 && /^\s*\/:/.test(all) && end) {
    repeat = +(end[1] ?? end[2] ?? end[3] ?? 2);
    const last = out.findLastIndex(l => l.text.includes(':/'));
    out = out.slice(0, last + 1).map((line, i) => {
      let text = line.text;
      if (i === last) text = text.slice(0, text.lastIndexOf(':/'));
      if (i === 0) text = text.replace('/:', '');
      return trimmed(shifted(line, text, i === 0 ? line.text.indexOf('/:') : 0, i === 0 ? 2 : 0));
    }).filter(line => line.text || line.chords?.length);
  }
  return { lines: out, repeat: Math.min(Math.max(repeat, 1), 20), isUneven: opens !== closes };
}

/** `line` with another text; chords at or after `from` move left by `by`. */
function shifted(line, text, from = 0, by = 0) {
  if (!line.chords?.length) return { ...line, text };
  return { ...line, text, chords: line.chords.map(c => ({ ...c, pos: Math.max(0, c.pos > from ? c.pos - by : c.pos) })) };
}

/** Without the spaces at either end, chords still above their letters. */
function trimmed(line) {
  const lead = line.text.length - line.text.trimStart().length;
  const text = line.text.trim();
  if (!line.chords?.length) return { ...line, text };
  return { ...line, text, chords: text ? line.chords.map(c => ({ ...c, pos: Math.max(0, c.pos - lead) })) : line.chords };
}

// ── Stanzas ─────────────────────────────────────────────────────────────────

/**
 * Lines → stanzas: {kind, number, part, label, repeat, lines}. A heading starts
 * one also in the middle of a paragraph; a verse number only when it goes on
 * from the one before (songs do skip one, or leave the first without).
 */
function stanzas(lines) {
  const out = [];
  let open = null, carried = null, lastNumber = 0;
  // "---", "***" and arrows are drawn between stanzas and sung by nobody.
  lines = singleSpaced(lines.map(line => (/[\p{L}\p{N}]|[:/|]/u.test(line.text) || line.chords?.length ? line : { text: '' })));
  const close = () => {
    if (!open) return;
    if (open.lines.some(l => l.text || l.chords?.length)) { out.push(open); }
    else if (open.kind || open.number) {
      // "Refren:" in a paragraph of its own: the words are in the next one,
      // unless they have been given already and it asks for them again.
      if (carried) out.push(carried);
      const { kind, number } = open, isAsked = out.some(u => u.kind === kind && u.lines.length && (number === null || u.number === number));
      carried = isAsked ? null : open;
      if (isAsked) out.push(open);
    }
    open = null;
  };
  for (const line of lines) {
    if (!line.text.trim() && !line.chords?.length) { close(); continue; }
    const head = line.text.trim() ? heading(line.text) : null;
    const starts = head && (head.kind || !open?.lines.length || (head.number > lastNumber && head.number <= lastNumber + 3));
    if (starts) {
      close();
      open = { kind: head.kind, number: head.number, part: head.part, label: head.label, word: head.word, repeat: head.repeat, lines: [] };
      if (carried) { out.push(carried); carried = null; }
      if (head.kind === null || head.kind === 'verse') lastNumber = head.number ?? lastNumber;
      if (head.rest) open.lines.push(trimmed(shifted({ ...line, text: head.rest }, head.rest, -1, head.at)));
      continue;
    }
    if (!open) {
      open = carried ? { ...carried, lines: [] } : { kind: null, number: null, part: '', label: '', repeat: 1, lines: [] };
      carried = null;
    }
    open.lines.push(trimmed(line));
  }
  close();
  if (carried) out.push(carried);
  // "S1." is a stanza ("strofă") in a song whose verses are marked with nothing
  // else, and a part of its own ("special") beside numbered ones.
  const hasVerses = out.some(u => u.number !== null && (u.kind === null || u.kind === 'verse'));
  return hasVerses ? out : out.map(u => (u.word === 's' && u.number !== null ? { ...u, kind: 'verse', label: '' } : u));
}

/** Text with an empty line after every line: only two of them end a stanza. */
function singleSpaced(lines) {
  const isEmpty = line => !line.text.trim() && !line.chords?.length;
  const full = lines.filter(line => !isEmpty(line)).length;
  const together = lines.filter((line, i) => i > 0 && !isEmpty(line) && !isEmpty(lines[i - 1])).length;
  const hasPairs = lines.some((line, i) => i > 0 && i < lines.length - 1 && isEmpty(line) && isEmpty(lines[i - 1]));
  if (full < (hasPairs ? 4 : 6) || together > full * 0.15) return lines;
  return lines.filter((line, i) => !isEmpty(line) || (i > 0 && isEmpty(lines[i - 1])));
}

/**
 * Which of the stanzas a site leaves unmarked is the chorus. In a song with
 * numbered verses it is the one between them; without numbers, the one that
 * comes back, or that begins with the second half of a title "A - B".
 */
function nameChoruses(units, title = '') {
  const has = unit => unit.lines.length > 0;
  const text = unit => words(unit.lines.map(l => l.text).join(' '));
  const seen = new Map();
  for (const unit of units) if (has(unit)) seen.set(text(unit), (seen.get(text(unit)) ?? 0) + 1);
  const isMarked = units.some(u => u.kind === 'chorus');
  const isNumbered = units.some(u => u.number !== null && (u.kind === null || u.kind === 'verse'));

  if (!isNumbered) {
    const second = title.includes(' - ') ? words(title.split(' - ').slice(1).join(' ')) : '';
    return units.map((unit, i) => {
      if (unit.kind || !has(unit)) return unit;
      const named = second.length > 5 && i > 0 && text(unit).startsWith(second);
      return !isMarked && (named || seen.get(text(unit)) > 1) ? { ...unit, kind: 'chorus' } : unit;
    });
  }

  // The stanzas after each verse that have no number.
  const runs = [];
  let verse = null;
  for (const unit of units) {
    if (unit.number !== null && unit.kind !== 'chorus') { verse = unit; runs.push([]); }
    else if (unit.kind) verse = null;
    else if (verse && has(unit)) runs.at(-1).push(unit);
  }
  const filled = runs.filter(run => run.length);
  const isOnce = filled.length === 1 && filled[0].length <= 2;
  let last = null, parts = 0;
  return units.map(unit => {
    if (unit.number !== null || unit.kind) { last = unit; parts = 0; return unit; }
    if (!has(unit)) return unit;
    const comesBack = seen.get(text(unit)) > 1;
    if (!isMarked && last && (comesBack || isOnce)) return { ...unit, kind: 'chorus' };
    if (!last || last.number === null || last.kind === 'chorus') return unit;
    // Verses of several stanzas: 1, 1b, 1c.
    parts += 1;
    return { ...unit, kind: 'verse', number: last.number, part: String.fromCharCode(97 + parts) };
  });
}

// ── Sections and their order ────────────────────────────────────────────────

const PREFIX = { verse: 'v', chorus: 'c', bridge: 'b', prechorus: 'p', intro: 'i', ending: 'e', tag: 't', interlude: 'int', other: 's' };
const NAMES = {
  ro: { verse: 'Strofa', chorus: 'Refren', bridge: 'Punte', prechorus: 'Pre-refren', intro: 'Intro', ending: 'Final', tag: 'Tag', interlude: 'Interludiu', other: 'Special' },
  en: { verse: 'Verse', chorus: 'Chorus', bridge: 'Bridge', prechorus: 'Pre-Chorus', intro: 'Intro', ending: 'Ending', tag: 'Tag', interlude: 'Interlude', other: 'Special' },
};

/**
 * Stanzas in the order they are written → {sections, arrangement, written,
 * inferred, uneven}. `order`: tokens of a sung order the site gives.
 * `isSung`: the site writes a section out every time it is sung.
 */
function outline(units, { names = 'ro', order = null, isSung = false } = {}) {
  const table = NAMES[names] ?? NAMES.en, sections = [], sung = [], known = new Map(), count = {}, uneven = [];
  const meta = new Map();
  const byKind = (kind, number) => {
    const same = sections.filter(s => meta.get(s.id).kind === kind);
    return number === null ? same.at(-1) : same.find(s => meta.get(s.id).number === number);
  };
  for (const unit of units) {
    const { lines, repeat, isUneven } = repeats(unit.lines);
    const key = words(lines.map(l => l.text).join(' ')) || JSON.stringify(lines.flatMap(l => l.chords ?? []).map(c => c.sym));
    if (!lines.length) {                                    // "Refren" alone: the chorus again
      const again = byKind(unit.kind ?? 'verse', unit.number);
      if (again) sung.push(again.id);
      continue;
    }
    if (known.has(key)) { sung.push(known.get(key)); continue; }
    const kind = unit.kind ?? 'verse';
    count[kind] = Math.max((count[kind] ?? 0) + 1, unit.number ?? 0);
    const number = unit.number ?? count[kind];
    const short = `${number === 1 && !unit.part ? '' : number}${unit.part ?? ''}`;
    const wanted = PREFIX[kind] + (['chorus', 'intro', 'ending'].includes(kind) ? short : `${number}${unit.part ?? ''}`);
    let id = wanted;
    for (let n = 2; meta.has(id); n++) id = `${wanted}-${n}`;
    const label = unit.label || `${table[kind]} ${kind === 'verse' ? `${number}${unit.part ?? ''}` : short}`.trim();
    const section = { id, type: kind, label, order: sections.length };
    const times = Math.max(repeat, unit.repeat ?? 1);
    if (times > 1) section.repeat = times;
    section.lines = lines.map(({ text, chords }) => (chords?.length ? { text, chords } : { text }));
    if (isUneven) uneven.push(id);
    meta.set(id, { kind, number, word: unit.word });
    sections.push(section);
    known.set(key, id);
    sung.push(id);
  }

  const written = [...sung];
  let arrangement = sung, inferred = false;
  const asked = order && order.map(token => find(token, sections, meta)).filter(Boolean);
  if (asked?.length && asked.length === order.length) arrangement = asked;
  else if (!isSung) {
    // A hymn prints its chorus once, after the first verse, and sings it after
    // every one. Left as printed it was projected once.
    const choruses = sections.filter(s => s.type === 'chorus');
    const verses = sections.filter(s => s.type === 'verse');
    const at = choruses.length === 1 ? sung.indexOf(choruses[0].id) : -1;
    const others = sections.every(s => ['verse', 'chorus'].includes(s.type));
    if (others && at === 1 && verses.length > 1 && sung.filter(id => id === choruses[0].id).length === 1 && sung.length === sections.length) {
      arrangement = verses.flatMap((verse, i) => {
        const next = verses[i + 1];                         // 1, 1b: the chorus after the last part
        return next && meta.get(next.id).number === meta.get(verse.id).number ? [verse.id] : [verse.id, choruses[0].id];
      });
      inferred = true;
    }
  }
  return { sections, arrangement, written, inferred, uneven };
}

/** A token of a sung order ("1", "R", "R2", "B", "C") → a section's id. */
function find(token, sections, meta) {
  const m = String(token).trim().match(/^(\p{L}*)\s*(\d*)([a-z]?)$/iu);
  if (!m) return null;
  const number = m[2] ? +m[2] : null, letter = fold(m[1]);
  // "C" beside "R" is the "Cor", a section of its own when a song has both.
  const named = letter ? sections.filter(s => fold(meta.get(s.id).word ?? '').startsWith(letter)) : [];
  const kind = letter ? KIND.get(letter) : 'verse';
  const pool = named.length ? named : sections.filter(s => meta.get(s.id).kind === kind);
  if (number === null) return pool[0]?.id ?? null;
  return (pool.find(s => meta.get(s.id).number === number) ?? (number === 1 && pool.length === 1 ? pool[0] : null))?.id ?? null;
}

/** "Ordine: 1 R 2 R C R" among the lyrics → the order, and the lyrics without it. */
function orderLine(lines) {
  let order = null;
  const kept = lines.filter(line => {
    const m = line.text.match(/^\s*(?:ordinea?|order)(?:\s+\p{L}+)?\s*:\s*(.+)$/iu);
    const tokens = m?.[1].split(/[\s,;.–-]+/).filter(Boolean) ?? [];
    if (!tokens.length || !tokens.every(token => /^\p{L}{0,8}\d{0,2}[a-z]?$/iu.test(token))) return true;
    order = tokens;
    return false;
  });
  return { lines: kept, order };
}

/** Text with one line per line → lines, for sites that have no chords. */
const textLines = text => String(text ?? '').replace(/\r\r\n/g, '\n\n').replace(/\r\n?/g, '\n').replace(/\u00a0/g, ' ')
  .split('\n').map(text => ({ text: text.replace(/\s+$/, '') }));
return { heading, repeats, trimmed, stanzas, nameChoruses, outline, orderLine, textLines };
})();

modules['lib/chords.mjs'] = (() => {
// Chord charts written as text: a line of chords above its line of lyrics.

const { textLines } = modules['lib/song-text.mjs'];

const SOLFEGE = { do: 'C', re: 'D', mi: 'E', fa: 'F', sol: 'G', la: 'A', si: 'B' };
const QUALITY = /^(?:maj|min|sus|add|dim|aug|omit|no|m|M|[0-9]|[#b♯♭+\-°øΔ△()])*$/;

/**
 * "G", "F#m7", "C/E", "e" (E minor), "Sol", "lam" → a chord as the app writes
 * it, or null. `lowerIsMinor`: "la" beside "Sol" and "Do" is A minor; in a chart
 * with no capitals at all it only says A.
 */
function chord(token, { lowerIsMinor = false } = {}) {
  const text = token.replace(/♯/g, '#').replace(/♭/g, 'b').replace(/^\((.*)\)$/, '$1');
  if (/^N\.?C\.?$/.test(text)) return 'N.C.';
  const [head, ...basses] = text.split('/');
  const read = part => {
    let m = part.match(/^(do|re|mi|fa|sol|la|si)(#|b|is|es)?(.*)$/i);
    if (m && QUALITY.test(m[3])) {
      const isMinor = m[1][0] === m[1][0].toLowerCase() && !/^m(?!aj)/.test(m[3]) && m[1] !== m[1].toUpperCase();
      return { root: SOLFEGE[m[1].toLowerCase()] + (m[2] ? (/^(#|is)$/i.test(m[2]) ? '#' : 'b') : ''), rest: m[3], isSolfege: true, isMinor };
    }
    m = part.match(/^([A-H])([#b]?)(.*)$/);
    if (m && QUALITY.test(m[3])) return { root: m[1] + m[2], rest: m[3] };
    m = part.match(/^([a-h])([#b]?)([0-9]*)$/);
    return m ? { root: m[1].toUpperCase() + m[2], rest: m[3], isMinor: true } : null;
  };
  const main = read(head);
  if (!main) return null;
  const bass = basses.map(part => (/^[0-9]+$/.test(part) ? part : read(part)));
  if (bass.some(part => part === null)) return null;
  const minor = main.isMinor && (!main.isSolfege || lowerIsMinor) ? 'm' : '';
  return main.root + minor + main.rest + bass.map(part => '/' + (typeof part === 'string' ? part : part.root + part.rest)).join('');
}

/**
 * The chords of a line that holds nothing else, each at its column; null for a
 * line of lyrics. `next`: the line below. One chord alone ("a", "E", "La") is
 * also a word, and is a chord only above lyrics and out at a column.
 */
function chordLine(line, next = '', options = {}) {
  const label = line.match(/^\s*((?:intro|final|outro|interludiu|interlude|instrumental|solo|coda|ending)\w*)\s*:?\s+(?=\S)/i);
  const body = label ? ' '.repeat(label[0].length) + line.slice(label[0].length) : line;
  const chords = [];
  let repeat = 1;
  for (const m of body.matchAll(/[^\s|]+/g)) {
    if (/^(?:[-–—.,:/*%]+|\(|\)|\/{1,2}:|:\/{1,2})$/.test(m[0])) continue;
    const times = m[0].match(/^\(?(?:[x×](\d{1,2})|(\d{1,2})[x×]|bis)\)?$/i);
    if (times) { repeat = +(times[1] ?? times[2] ?? 2); continue; }
    // "Fa    7": the seventh of the chord before it, played later.
    if (/^(?:7|4|6|9)$/.test(m[0]) && chords.length) { chords.push({ sym: chords.at(-1).sym.match(/^[A-H][#b]?m?/)[0] + m[0], pos: m.index, raw: m[0] }); continue; }
    // "D-A-E": three chords, one token.
    let at = m.index;
    for (const part of m[0].split(/(?<=[A-Ha-h0-9m#b)])[-–](?=[A-Ha-h])|,/)) {
      const from = body.indexOf(part, at), sym = part && chord(part.replace(/^[(:]+|[),:]+$/g, ''), options);
      if (!part) continue;
      if (!sym) return null;
      chords.push({ sym, pos: from, raw: part });
      at = from + part.length;
    }
  }
  if (!chords.length) return null;
  const looksLikeWords = chords.every(c => /^(?:[a-h]|[AE]|Am|La|Mi|Re|Si|la|mi|re|si|do|sol|fa)$/.test(c.raw));
  if (chords.length < 2 && looksLikeWords && !(next.trim() && !chordTokensOnly(next) && (line.length - line.trimStart().length > 0 || line.trim().length < 4))) return null;
  // "La mi" as a line of lyrics: solfège words in lower-case prose.
  return { chords: chords.map(({ sym, pos }) => ({ sym, pos })), label: label ? label[1] : '', repeat };
}

const chordTokensOnly = line => line.trim().split(/\s+/).every(token => chord(token));

/** Columns, with tabs opened up: the site prints both lines with the same stops. */
const untabbed = line => {
  let out = '';
  for (const c of line) out += c === '\t' ? ' '.repeat(8 - (out.length % 8)) : c;
  return out;
};

/** A chart → lines {text, chords}: the chords over the words they stand above. */
function chart(text) {
  const raw = textLines(text).map(l => untabbed(l.text)), out = [];
  const options = { lowerIsMinor: raw.some((line, i) => chordLine(line, raw[i + 1] ?? '') && /(?:^|\s)(?:Do|Re|Mi|Fa|Sol|La|Si)(?![a-zăâîșț])/.test(line)) };
  for (let i = 0; i < raw.length; i++) {
    const found = raw[i].trim() ? chordLine(raw[i], raw[i + 1] ?? '', options) : null;
    if (!found) { out.push({ text: raw[i] }); continue; }
    if (found.label) out.push({ text: '' }, { text: `${found.label}:` });
    const next = raw[i + 1] ?? '';
    const isOverWords = next.trim() && !chordLine(next, raw[i + 2] ?? '') && !found.label;
    if (isOverWords) { out.push({ text: next, chords: found.chords }); i++; }
    else out.push({ text: '', chords: found.chords.map((c, k) => ({ ...c, pos: k })) });
    if (found.label) out.push({ text: '' });
  }
  return out;
}

const NOTE = /(do|re|mi|fa|sol|la|si|[A-H])\s?(#|b|diez|bemol|is|es)?\s?(major|minor|M(?![a-z])|m(?![a-z]))?/i;

/** "Eb", "Mi minor", "Fa M", "Si major" → "Eb", "Em", "F", "B". */
function key(text) {
  const m = String(text ?? '').trim().match(new RegExp(`^${NOTE.source}`, 'i'));
  if (!m) return '';
  const root = SOLFEGE[m[1].toLowerCase()] ?? m[1].toUpperCase();
  const sign = m[2] ? (/^(#|diez|is)$/i.test(m[2]) ? '#' : 'b') : '';
  return root + sign + (m[3] && (m[3] === 'm' || /^min/i.test(m[3])) ? 'm' : '');
}

/** The key a chart is most likely in: the one that most of its chords belong to. */
function likelyKey(chords) {
  const semitone = { C: 0, 'C#': 1, Db: 1, D: 2, 'D#': 3, Eb: 3, E: 4, F: 5, 'F#': 6, Gb: 6, G: 7, 'G#': 8, Ab: 8, A: 9, 'A#': 10, Bb: 10, B: 11, H: 11 };
  const read = chords.map(sym => sym.match(/^([A-H][#b]?)(m(?!aj))?/)).filter(Boolean).map(m => ({ at: semitone[m[1]], name: m[1], minor: !!m[2] }));
  if (!read.length) return '';
  let best = { score: -1, name: '' };
  for (const tonic of read.filter((c, i) => read.findIndex(o => o.name === c.name && o.minor === c.minor) === i)) {
    const major = tonic.minor ? (tonic.at + 3) % 12 : tonic.at;
    const inKey = c => [[0, 5, 7], [2, 4, 9]][c.minor ? 1 : 0].includes((c.at - major + 12) % 12);
    const score = read.filter(inKey).length / read.length + (read[0] === tonic ? 0.1 : 0) + (read.at(-1).name === tonic.name && read.at(-1).minor === tonic.minor ? 0.1 : 0);
    if (score > best.score) best = { score, name: tonic.name + (tonic.minor ? 'm' : '') };
  }
  return best.name;
}
return { chord, chordLine, untabbed, chart, key, likelyKey };
})();

modules['lib/tpsong.mjs'] = (() => {
// A song → the document TopPresenter imports. Empty fields are left out.

const VERSION = '3.0.0';

const filled = value => {
  if (value === null || value === undefined || value === '' || value === false) return false;
  if (Array.isArray(value)) return value.length > 0;
  return typeof value === 'object' ? Object.keys(value).length > 0 : true;
};
const compact = object => Object.fromEntries(Object.entries(object)
  .map(([key, value]) => [key, value && typeof value === 'object' && !Array.isArray(value) ? compact(value) : value])
  .filter(([, value]) => filled(value)));

/** `source`: the site. `extra`: what the format has no field for, under the site's own name. */
function songDocument({ source, song, version, outline, extra }) {
  const { sections, arrangement, written, inferred, uneven } = outline;
  const isPlain = arrangement.join() === sections.map(s => s.id).join();
  const document = compact({
    ...song,
    versions: null,
    _extensions: { [extra.key]: compact({ ...extra.fields, writtenOrder: inferred ? written : null, unevenRepeats: uneven }) },
  });
  document.versions = [{ name: '', ...compact(version), ...(isPlain ? {} : { arrangement }), sections }];
  return {
    schemaVersion: '1.0.0', format: 'TopPresenter Song',
    exportInfo: { source, exportDate: new Date().toISOString(), exporterVersion: VERSION },
    song: document,
  };
}
return { VERSION, compact, songDocument };
})();

modules['sites/resursecrestine.mjs'] = (() => {
// resursecrestine.ro: lyrics (/cantece) and chord charts (/acorduri).
//
// A page prints the song in blocks, and the author's own text in a script
// beside them. The text is read: the blocks leave out the sung order (O:), the
// information (I:) and any verse that stands directly under one of those lines.

const { chart, chordLine, key: readKey, likelyKey } = modules['lib/chords.mjs'];
const { heading, nameChoruses, outline, stanzas, textLines } = modules['lib/song-text.mjs'];
const { entities, language, plain, romanian, words } = modules['lib/text.mjs'];
const { songDocument } = modules['lib/tpsong.mjs'];

const HOST = 'https://www.resursecrestine.ro';

const attribute = (html, name) => entities(html.match(new RegExp(`<meta property="${name}" content="([^"]*)"`))?.[1] ?? '').trim();
/** A JSON string literal in a script of the page. */
const literal = (html, before) => {
  const m = html.match(new RegExp(`${before}\\s*("(?:[^"\\\\]|\\\\.)*")`, 's'));
  try { return m ? JSON.parse(m[1]) : null; } catch { return null; }
};
const isNoName = text => /^\W*$|^(?:album|albun|autor)?\s*(?:ne|anec)?(?:cunoscut|unoscut)\.?$|^anonim$|^f[aă]r[aă]\s+(?:alb\w*|volum)$/iu.test(text.trim());

/** "I:" and "O:" lines, wherever the author put them, out of the lyrics. */
function separate(text) {
  const lyrics = [], about = [], order = [];
  const lines = textLines(text.replace(/[\u200e\u200f\u200b\ufeff]/g, '')).map(l => l.text);
  let inside = null;
  for (const [i, line] of lines.entries()) {
    const m = line.match(/^\s*([IO])\s*:\s*(.*)$/);
    if (m) { inside = m[1]; (inside === 'I' ? about : order).push(m[2].trim()); if (lyrics.at(-1)) lyrics.push(''); continue; }
    if (!line.trim()) { inside = null; lyrics.push(''); continue; }
    if (inside === 'I' && !chordLine(line, lines[i + 1] ?? '') && !/^\s*(?:\d{1,2}\s*[.)]|[RCBS]\d?\s*[.:]|ref|cor\s*[:.]|str)/i.test(line)) { about.push(line.trim()); continue; }
    inside = null;
    lyrics.push(line);
  }
  return { lyrics: lyrics.join('\n'), about: about.filter(Boolean), order: order.join(' ').split(/[\s,;–-]+/).filter(Boolean) };
}

/** What an "I:" block says of the song, by its labels; the whole of it stays in the notes. */
function information(lines) {
  const out = {};
  const take = (name, value) => { const text = value.trim().replace(/[.;,]+$/, ''); if (text && !out[name]) out[name] = text; };
  for (const line of lines.flatMap(l => l.split(/\s*[|;]\s*/))) {
    const m = line.match(/^\s*([\p{L} și/&]+?)\s*:\s*(.+)$/u);
    const label = m ? words(m[1]) : '';
    if (/^(text|versuri|autor text|cuvinte)$/.test(label)) take('authorWords', m[2]);
    else if (/^(muzica|melodie|melodia|compozitor)$/.test(label)) take('authorMusic', m[2]);
    else if (/^(text|versuri) si (muzica|melodie)$|^(muzica|melodie) si (text|versuri)$|^autor$/.test(label)) { take('authorWords', m[2]); take('authorMusic', m[2]); }
    else if (/^traduce|^traducator/.test(label)) take('authorTranslation', m[2]);
    else if (/^titlu(l)? original$/.test(label)) take('original', m[2]);
    else if (/^(gama|tonalitate|tonalitatea|key|ton)$/.test(label)) take('key', readKey(m[2]));
    else if (/^capo/.test(label)) take('capo', m[2].match(/\d+/)?.[0] ?? '');
    else if (!m && /^(?:do|re|mi|fa|sol|la|si|[A-H])\s?(?:#|b|diez|bemol)?\s*(?:M|m|major|minor)?\s*$/i.test(line)) take('key', readKey(line));
    const number = line.match(/c[âa]ntarea\s+(?:nr\.?\s*)?(\d+)/i) ?? line.match(/\bnr\.?\s*(\d+)/i);
    if (number) take('number', number[1]);
    const capo = line.match(/\bcapo\s*:?\s*(\d{1,2})/i);
    if (capo) take('capo', capo[1]);
  }
  return out;
}

/** The parts of a page both sections have. */
function header(html) {
  const line = html.match(/<div class="dottedSection clearfix">([\s\S]*?)<div class="star-box/)?.[1] ?? '';
  const link = label => {
    const m = line.match(new RegExp(`${label}:\\s*<a href="([^"]*)"[^>]*>([\\s\\S]*?)</a>`));
    return m ? { href: m[1], name: romanian(plain(m[2])) } : null;
  };
  const added = line.match(/adaugat[aă] de\s*<a[^>]*>([\s\S]*?)<\/a>[\s\S]*?<span class="date">\s*(\d{2})\/(\d{2})\/(\d{4})/i);
  const references = [...html.matchAll(/<a [^>]*id="ref_\d+"[^>]*>([\s\S]*?)<\/a>/g)].map(m => romanian(plain(m[1]))).filter(Boolean);
  const related = [], seen = new Set();
  const tabs = html.slice(html.search(/<div id="tab_(?:linked|duplicated)"/) >>> 0);
  for (const m of tabs.matchAll(/<a href="([^"]+)"\s+class="listingTitleLink"/g)) {
    const at = m[1].match(/^(?:https?:)?\/\/(www|audio)\.resursecrestine\.ro\/(?:(cantece|acorduri|partituri|powerpoint)\/)?(\d+)/);
    if (!at || (at[1] === 'www' && !at[2]) || seen.has(m[1])) continue;
    seen.add(m[1]);
    related.push({ kind: at[2] ?? 'audio', id: at[3], url: m[1] });
  }
  return {
    title: romanian(attribute(html, 'og:title')), url: attribute(html, 'og:url'),
    author: link('Autor')?.name ?? '', album: link('Album')?.name ?? '', theme: link('Tematica')?.name ?? '',
    addedBy: added ? plain(added[1]) : '', added: added ? `${added[4]}-${added[3]}-${added[2]}` : '', references, related,
    youtube: entities(html.match(/class="youtubeLinkSection"[\s\S]{0,400}?href="([^"]+)"/)?.[1] ?? ''),
  };
}

/** "Kenneth Morris - Traducere RO" → the author, and that this is a translation. */
function author(name) {
  const m = name.match(/^(.*?)[\s,-]*\b(?:traducere(?:a)?|trad)\b\.?\s*(?:ro\b|rom[aâ]n[aă]\b)?\s*[:.-]?\s*(.*)$/iu);
  return m ? { name: m[1].trim(), translator: m[2].trim(), isTranslation: true } : { name, translator: '', isTranslation: false };
}

/**
 * What people add to a title for lack of a field: "- Mi maj", "CAPO4 G",
 * "- Acorduri". Kept there, one song had as many titles as it had uploads.
 */
function title(text) {
  const out = { title: text, key: '', capo: 0 };
  let m = out.title.match(/^(.{3,}?)[\s,(-]*\bcapo\s*:?\s*(\d{1,2})\b(.*)$/i);
  if (m) { out.capo = +m[2]; out.title = m[1]; out.key = readKey(m[3].replace(/^[\s),-]+/, '').match(/^[A-H][#b]?m?(?=\s|$|\))/)?.[0] ?? ''); }
  m = out.title.match(/^(.{3,}?)\s+[-–(]\s*((?:do|re|mi|fa|sol|la|si)\s?(?:#|b|diez|bemol)?\s+(?:maj|min)\w*)\.?\)?\s*$/i);
  if (m) { out.title = m[1]; out.key ||= readKey(m[2]); }
  out.title = out.title.replace(/\s*[-–(]\s*(?:cu\s+)?acorduri\)?\s*$/i, '').trim();
  if (out.title === out.title.toLowerCase()) out.title = out.title.replace(/\p{L}/u, c => c.toUpperCase());
  return out;
}

function document(section, item, html, { lines, about, order, version = {} }) {
  const page = header(html), named = title(page.title);
  const told = information(about);
  const who = author(isNoName(page.author) ? '' : page.author);
  let units = stanzas(lines);
  // "C:" is the "Cor": the chorus, or, in a song that has a "Refren" too, what ends it.
  const isCor = unit => unit.word === 'c' || unit.word === 'cor' || unit.word === 'corul';
  if (units.some(isCor) && units.some(u => u.kind === 'chorus' && !isCor(u))) {
    units = units.map(u => (isCor(u) ? { ...u, kind: 'tag', label: u.label.length > 1 ? u.label : 'Cor' } : u));
  }
  const shape = outline(nameChoruses(units, named.title), { order: order.length ? order : null });
  if (!shape.sections.some(s => s.lines.some(l => l.text))) return null;

  const text = shape.sections.flatMap(s => s.lines).map(l => l.text).join('\n');
  const original = named.title.match(/^.+?\s*\(((?!orig|melodi|pe melodi|vers|variant|acord|live|psalm|capo|instr)[^()]*\p{L}\s+\p{L}[^()]*)\)\s*$/iu);
  const chords = shape.sections.flatMap(s => s.lines).flatMap(l => l.chords ?? []);
  const known = version.key || told.key || named.key;
  const notes = [about.join('\n'), page.references.length ? `Referințe biblice: ${page.references.join('; ')}` : ''].filter(Boolean).join('\n\n');
  const spoken = language(text);
  return songDocument({
    source: `resursecrestine.ro/${section}`,
    outline: shape,
    song: {
      title: named.title || item.slug,
      titles: [told.original, original?.[1]].filter((t, i, all) => t && all.indexOf(t) === i),
      language: spoken, author: who.name, authorWords: told.authorWords, authorMusic: told.authorMusic,
      authorTranslation: told.authorTranslation || who.translator,
      themes: page.theme && !/^diverse$/i.test(page.theme) ? [page.theme] : [],
      tags: who.isTranslation ? 'traducere' : '',
      songbook: page.album && !isNoName(page.album) ? { name: page.album, number: told.number } : null,
      notes,
    },
    version: {
      language: spoken, source: page.url || item.url, key: known || (chords.length ? likelyKey(chords.map(c => c.sym)) : ''),
      capo: version.capo || +told.capo || named.capo,
    },
    extra: {
      key: 'resursecrestine',
      fields: {
        section, id: item.id, siteTitle: named.title === page.title ? '' : page.title, theme: page.theme, addedBy: page.addedBy, added: page.added, references: page.references, related: page.related,
        youtube: page.youtube, sungOrder: order.join(' '), keyInferred: !known && chords.length > 0,
      },
    },
  });
}

/** A page of /cantece. */
function lyricsPage(item, html) {
  const source = literal(html, 'window\\.cantecContent\\s*=') ?? plain(html.match(/<div class="resized-text"[^>]*>([\s\S]*?)<\/div>/)?.[1]?.replace(/<br\s*\/?>/g, '\n') ?? '');
  if (!source.trim()) return null;
  const { lyrics, about, order } = separate(romanian(entities(source)));
  return document('cantece', item, html, { lines: textLines(lyrics), about, order });
}

/** A page of /acorduri. */
function chordsPage(item, html) {
  const source = literal(html, 'songContent:');
  if (!source?.trim()) return null;
  const { lyrics, about, order } = separate(romanian(entities(source)));
  const version = {};
  let kept = [];
  for (const line of lyrics.split('\n')) {
    const capo = line.match(/\bcapo\w*\D{0,8}(\d{1,2})/i), key = line.match(/^\s*(?:key|gama|tonalitate\w*|ton)\s*[:=]?\s+(.+)$/i);
    if (capo && line.trim().length < 40) version.capo = +capo[1];
    if (key && readKey(key[1])) version.key = readKey(key[1]);
    const isAbout = (capo && line.trim().length < 40) || (key && readKey(key[1]));
    if (!isAbout) { kept.push(line); continue; }
    // "The chords as posted by …:" above the capo is about the chart too.
    const before = kept.filter(l => l.trim());
    if (before.length && before.length < 4 && !before.some((l, i) => chordLine(l, before[i + 1] ?? '') || heading(l))) { about.push(...before); kept = []; }
  }
  return document('acorduri', item, html, { lines: chart(kept.join('\n')), about, order, version });
}

const site = {
  name: 'resursecrestine.ro', folder: 'Songs/resursecrestine.ro', delay: 1000,
  options: { section: 'cantece, acorduri or both (both)' },
  id: d => {
    const now = d.song?._extensions?.resursecrestine, before = d.song?._extensions?.resursecrestineAcorduri;
    if (now) return `${now.section}-${now.id}`;
    const old = d.song?.versions?.[0]?._extensions?.resursecrestine?.id ?? d.song?.versions?.[0]?.source?.match(/\/cantece\/(\d+)/)?.[1];
    return before ? `acorduri-${before.id}` : old ? `cantece-${old}` : null;
  },

  /** The newest first, twenty to a page. */
  async *list(client, { section = 'both' }) {
    for (const name of section === 'both' ? ['cantece', 'acorduri'] : section.split(',')) {
      let last = 1, total = 0;
      for (let page = 1; page <= last; page++) {
        const html = await client.text(`${HOST}/${name}/index-ultimele${page > 1 ? `/pagina/${page}` : ''}`);
        if (html === null) { yield { failed: `${name}, page ${page}` }; continue; }
        if (page === 1) {
          total = +(html.match(/displayResults">\s*<strong>\s*([\d.]+)/)?.[1] ?? '0').replace(/\./g, '');
          yield { total, of: name };
        }
        for (const m of html.matchAll(/\/pagina\/(\d+)/g)) last = Math.max(last, +m[1]);
        for (const m of html.matchAll(new RegExp(`href="(${HOST}/${name}/(\\d+)/([^"]*))"\\s+class="listingTitleLink"`, 'g'))) {
          yield { key: `${name}-${m[2]}`, of: name, section: name, id: m[2], slug: m[3], url: m[1] };
        }
      }
    }
  },
  one: key => {
    const [section, id] = key.includes('-') ? key.split('-') : ['cantece', key];
    return { key: `${section}-${id}`, section, id, slug: 'x', url: `${HOST}/${section}/${id}/x` };
  },
  matches: ['https://www.resursecrestine.ro/*', 'https://resursecrestine.ro/*'], isWhole: true,
  at(url) {
    const m = url.pathname.match(/^\/(cantece|acorduri)\/(\d+)\//);
    return m ? this.one(`${m[1]}-${m[2]}`) : null;
  },
  choices: async () => ({ option: 'section', items: [{ key: 'cantece', name: 'Cântece' }, { key: 'acorduri', name: 'Acorduri' }] }),

  async read(client, item) {
    const html = await client.text(item.url);
    const document = html && (item.section === 'acorduri' ? chordsPage : lyricsPage)(item, html);
    return document ? { document, folder: item.section, name: `${document.song.title} ${item.id}` } : null;
  },
};
return { default: site, separate, information, title, lyricsPage, chordsPage };
})();

modules['lib/client.mjs'] = (() => {
// One request at a time, with a pause between them, and an end to it when a
// site says no.

const NAME = 'TopPresenter-Scraper/3.0';
const pause = ms => new Promise(done => setTimeout(done, ms));

/** The site refuses, or asks for a person: nothing here tries to get past it. */
class Refused extends Error {}

class Client {
  constructor({ delay = 1000, retries = 3, log = () => {}, transport = null } = {}) {
    Object.assign(this, { delay: Math.max(delay, 300), retries, log, transport: transport ?? viaFetch, last: 0, requests: 0 });
  }

  /** The body of a page, or null when there is no such page. */
  async text(url) {
    const bytes = await this.bytes(url);
    if (bytes === null) return null;
    const body = new TextDecoder().decode(bytes);
    if (body.length < 40_000 && /<title>[^<]*(?:just a moment|attention required|verific[aă]|are you (?:a )?human)/i.test(body.slice(0, 4000))) {
      throw new Refused(`${new URL(url).host} shows a page for people only: stopped.`);
    }
    return body;
  }

  async bytes(url) {
    for (let attempt = 0; ; attempt++) {
      await pause(Math.max(0, this.last + this.delay - Date.now()));
      this.last = Date.now();
      this.requests += 1;
      let answer;
      try { answer = await this.transport(url); } catch (error) {
        if (this.transport === viaFetch && typeof process !== 'undefined' && (error.cause?.code ?? '') === 'EBADF') {
          // Node without a network of its own (a macOS that keeps it out).
          this.transport = viaCurl;
          attempt -= 1;
          continue;
        }
        if (attempt >= this.retries) throw new Error(`${url}: ${error.cause?.code ?? error.message}`);
        await pause(1000 * 2 ** attempt);
        continue;
      }
      const { status, body, retryAfter } = answer;
      if (status === 404 || status === 410) return null;
      if (status === 429 && attempt < this.retries && retryAfter && retryAfter <= 300) {
        this.log(`the site asks to wait ${retryAfter} s`);
        await pause(retryAfter * 1000);
        continue;
      }
      if (status === 401 || status === 403 || status === 429) throw new Refused(`${new URL(url).host} answered ${status}: stopped. Use the userscript in your own browser, or ask the site.`);
      if (status >= 200 && status < 300) return body;
      if (attempt >= this.retries) throw new Error(`${url}: ${status}`);
      await pause(1000 * 2 ** attempt);
    }
  }

  async json(url) {
    const body = await this.text(url);
    return body === null ? null : JSON.parse(body);
  }
}

async function viaFetch(url) {
  // A browser sets its own name, and refuses to have it changed.
  const headers = typeof window === 'undefined' ? { 'User-Agent': NAME } : {};
  // In a userscript the page is asked for as the person who reads it.
  const answer = await fetch(url, { headers, credentials: 'same-origin' });
  return { status: answer.status, body: new Uint8Array(await answer.arrayBuffer()), retryAfter: +answer.headers.get('retry-after') || 0 };
}

async function viaCurl(url) {
  const { execFile } = await import('node:child_process');
  const mark = '\n--toppresenter--';
  const out = await new Promise((done, fail) => execFile('/usr/bin/curl',
    ['-sSL', '--compressed', '--max-time', '120', '-A', NAME, '-w', `${mark}%{http_code} %header{retry-after}`, '--', url],
    { maxBuffer: 1 << 28, encoding: 'buffer' }, (error, stdout, stderr) => (error ? fail(new Error(String(stderr).trim() || error.message)) : done(stdout))));
  const at = out.lastIndexOf(mark), [status, wait] = out.subarray(at + mark.length).toString().split(' ');
  return { status: +status, body: new Uint8Array(out.subarray(0, at)), retryAfter: +wait || 0 };
}
return { Refused, Client };
})();

modules['lib/library.mjs'] = (() => {
// What a site is saved into. A song is known by its id on the site, never by
// its file name: two songs of one book with the same title overwrote each
// other, and a song that was renamed on the site became a second file.
//
// The disk is given: a folder for the command (lib/disk.mjs), a folder or an
// archive in the browser (userscript/disk.mjs). Paths are relative, with "/".

/** What a file says, without when it was made. */
async function content(document) {
  const { exportInfo, ...rest } = document;
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(JSON.stringify(rest)));
  return [...new Uint8Array(digest)].map(byte => byte.toString(16).padStart(2, '0')).join('');
}

class Library {
  /** `id`: reads the site's id out of a document. */
  constructor(disk, id) { Object.assign(this, { disk, id, known: new Map(), taken: new Set(), written: 0, updated: 0, same: 0 }); }

  async open() {
    for await (const { path, text } of this.disk.files()) {
      if (!/\.(?:tpsong|tpbible)$/i.test(path)) continue;
      this.taken.add(this.#key(path));
      try {
        const document = JSON.parse(await text()), id = this.id(document);
        if (id) this.known.set(String(id), { path, hash: await content(document) });
      } catch { /* not one of ours */ }
    }
    return this;
  }

  /** "written", "updated" or "same". Files are never deleted here. */
  async save(id, document, folder, name) {
    const before = this.known.get(String(id)), hash = await content(document);
    const base = [...folder.split('/').filter(Boolean), name].map(fileName).join('/');
    const wanted = this.#free(base, document.format === 'TopPresenter Bible' ? '.tpbible' : '.tpsong', id, before?.path);
    if (before?.hash === hash && before.path === wanted) { this.same += 1; return 'same'; }
    if (before && before.path !== wanted) { await this.disk.move(before.path, wanted); this.taken.delete(this.#key(before.path)); }
    await this.disk.write(wanted, JSON.stringify(document, null, 2));
    this.taken.add(this.#key(wanted));
    this.known.set(String(id), { path: wanted, hash });
    if (before) { this.updated += 1; return 'updated'; }
    this.written += 1;
    return 'written';
  }

  // The usual macOS volume does not tell "Domnul" from "domnul".
  #key(path) { return path.normalize('NFC').toLowerCase(); }

  #free(base, extension, id, own) {
    const isFree = path => path === own || !this.taken.has(this.#key(path));
    return isFree(base + extension) ? base + extension : `${base} (${id})${extension}`;
  }
}

const fileName = name => String(name).replace(/[/\\:?%*|"<>\u0000-\u001f]+/g, '-').replace(/\s+/g, ' ').replace(/^\.+/, '').trim().slice(0, 120) || 'x';
return { Library, fileName };
})();

modules['lib/run.mjs'] = (() => {
// One site into one library, for the command and for the userscripts.

const { Refused } = modules['lib/client.mjs'];
const { fileName } = modules['lib/library.mjs'];

/**
 * `options`: ids, limit, new, and the site's own. `control.next()` is awaited
 * before every item, and ends the run when it gives false.
 * → the report that is also written as _completeness.json.
 */
async function run(site, { client, library, options = {}, say = () => {}, control = null }) {
  const totals = {}, seen = {}, failed = [], empty = [], limit = +(options.limit ?? Infinity);
  let read = 0, skipped = 0, stopped = null;
  const items = options.ids ? String(options.ids).split(',').map(id => site.one(id.trim(), options)) : site.list(client, options);
  try {
    for await (const item of items) {
      if (item.total !== undefined) { totals[item.of] = item.total; say(`${item.of}: ${item.total} on the site`, { total: Object.values(totals).reduce((a, b) => a + b, 0) }); continue; }
      if (item.failed) { failed.push(item.failed); continue; }
      const of = item.of ?? 'all';
      seen[of] ??= new Set();
      if (seen[of].has(item.key)) continue;
      if (control && !(await control.next())) { stopped = 'stopped'; break; }
      seen[of].add(item.key);
      if (options.new && library.known.has(String(item.key))) { skipped += 1; continue; }
      try {
        const result = await site.read(client, item, options);
        if (result) await save(result, item.key); else empty.push(item.key);
      } catch (error) {
        if (error instanceof Refused || isFull(error)) throw error;
        failed.push(`${item.key}: ${error.message}`);
      }
      read += 1;
      say(null, { done: read + skipped });
      if (read % 100 === 0) say(`  ${read} read, ${library.written} new, ${library.updated} changed`);
      if (read >= limit) break;
    }
  } catch (error) {
    if (!(error instanceof Refused) && !isFull(error)) throw error;
    stopped = error.message;
  }

  async function save({ document, folder, name, files = [] }, key) {
    await library.save(key, document, folder, name);
    for (const file of files) {
      const bytes = await client.bytes(file.url);
      if (bytes) await library.disk.write([...file.folder.split('/'), file.name].map(fileName).join('/'), bytes);
      else failed.push(file.url);
    }
  }

  const listed = Object.fromEntries(Object.entries(seen).map(([of, keys]) => [of, keys.size]));
  const isWhole = !options.ids && limit === Infinity && !stopped;
  const missing = isWhole ? Object.entries(totals).filter(([of, total]) => (listed[of] ?? 0) < total).map(([of, total]) => `${of}: ${listed[of] ?? 0} of ${total}`) : [];
  const report = {
    date: new Date().toISOString(), site: site.name, onSite: totals, listed, requests: client.requests,
    new: library.written, changed: library.updated, unchanged: library.same, skipped, withoutContent: empty, failed, missing, stopped,
  };
  await library.disk.write('_completeness.json', JSON.stringify(report, null, 2));
  return report;
}

const isFull = error => error.code === 'ENOSPC' || error.name === 'QuotaExceededError';

/** The report in one line, and what a person has to know under it. */
function summary(report) {
  return [
    `${report.new} new, ${report.changed} changed, ${report.unchanged} unchanged, ${report.skipped} skipped, ${report.withoutContent.length} without content, ${report.failed.length} failed`,
    ...report.missing.map(line => `not all listed: ${line}`), ...report.failed.slice(0, 10), ...(report.stopped ? [report.stopped] : []),
  ];
}
return { run, summary };
})();

modules['userscript/disk.mjs'] = (() => {
// Where a userscript writes: a folder the person picks (Chrome and Edge), or
// one ZIP that is downloaded at the end (everywhere).

class PickedFolder {
  constructor(handle) { this.handle = handle; }

  async *files(folder = this.handle, prefix = '') {
    for await (const [name, entry] of folder.entries()) {
      if (entry.kind === 'directory') yield* this.files(entry, `${prefix}${name}/`);
      else yield { path: prefix + name, text: async () => (await entry.getFile()).text() };
    }
  }

  async #folder(parts, create) {
    let folder = this.handle;
    for (const part of parts) folder = await folder.getDirectoryHandle(part, { create });
    return folder;
  }

  async write(path, data) {
    const parts = path.split('/'), name = parts.pop();
    const file = await (await this.#folder(parts, true)).getFileHandle(name, { create: true });
    // The browser puts it in place on close(), whole.
    const stream = await file.createWritable();
    await stream.write(data);
    await stream.close();
  }

  async move(from, to) {
    const parts = from.split('/'), name = parts.pop(), folder = await this.#folder(parts, false);
    await this.write(to, await (await folder.getFileHandle(name)).getFile());
    await folder.removeEntry(name);
  }

  async finish() {}
}

const TABLE = Uint32Array.from({ length: 256 }, (_, n) => { for (let i = 0; i < 8; i++) n = n & 1 ? 0xedb88320 ^ (n >>> 1) : n >>> 1; return n >>> 0; });
function crc32(bytes) {
  let c = 0xffffffff;
  for (const byte of bytes) c = TABLE[(c ^ byte) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}

/** Files → the parts of a ZIP, stored as they are. */
function zip(files) {
  const parts = [], directory = [];
  let at = 0;
  for (const [path, data] of files) {
    const name = new TextEncoder().encode(path), sum = crc32(data);
    // Version 2.0, UTF-8 names, no compression, 1 January 2026.
    const common = [[2, 20], [2, 0x0800], [2, 0], [2, 0], [2, 0x5c21], [4, sum], [4, data.length], [4, data.length], [2, name.length], [2, 0]];
    const local = record(0x04034b50, common);
    directory.push(record(0x02014b50, [[2, 20], ...common, [2, 0], [2, 0], [2, 0], [4, 0], [4, at]]), name);
    parts.push(local, name, data);
    at += local.length + name.length + data.length;
  }
  if (at > 0xffffffff || files.size > 0xffff) throw new Error('too much for one ZIP');
  const size = directory.reduce((n, part) => n + part.length, 0);
  return [...parts, ...directory, record(0x06054b50, [[2, 0], [2, 0], [2, files.size], [2, files.size], [4, size], [4, at], [2, 0]])];
}
function record(signature, fields) {
  const out = new Uint8Array(4 + fields.reduce((n, [size]) => n + size, 0)), view = new DataView(out.buffer);
  view.setUint32(0, signature, true);
  let at = 4;
  for (const [size, value] of fields) { if (size === 2) view.setUint16(at, value, true); else view.setUint32(at, value, true); at += size; }
  return out;
}

function download(parts, name, type) {
  const link = document.createElement('a');
  link.href = URL.createObjectURL(new Blob(parts, { type }));
  link.download = name;
  link.click();
  // Safari still reads it after the click.
  setTimeout(() => URL.revokeObjectURL(link.href), 60_000);
}

class Archive {
  constructor(name) { this.name = name; this.held = new Map(); this.number = 0; }

  async *files() {}
  async write(path, data) {
    this.held.set(path, typeof data === 'string' ? new TextEncoder().encode(data) : new Uint8Array(data));
    // A ZIP numbers its files in two bytes, and a tab has only so much memory.
    const bytes = [...this.held.values()].reduce((n, part) => n + part.length, 0);
    if (this.held.size >= 5000 || bytes > 300e6) await this.finish();
  }
  async move(from, to) { const data = this.held.get(from); if (data) { this.held.delete(from); this.held.set(to, data); } }
  async finish() {
    if (!this.held.size) return;
    this.number += 1;
    download(zip(this.held), `${this.name}${this.number > 1 ? ` ${this.number}` : ''}.zip`, 'application/zip');
    this.held.clear();
  }
}
return { PickedFolder, crc32, zip, download, Archive };
})();

modules['userscript/panel.mjs'] = (() => {
// The panel of a userscript: the open song, or everything the site has. It is
// the command in a page, with the same modules under it.

const { Client } = modules['lib/client.mjs'];
const { fileName, Library } = modules['lib/library.mjs'];
const { run, summary } = modules['lib/run.mjs'];
const { Archive, download, PickedFolder } = modules['userscript/disk.mjs'];

const EN = {
  open: 'Save to TopPresenter', this: 'Save this song', all: 'Everything on this site', choose: 'Choose what to save', search: 'Search', everything: 'All', only: 'Only what is not in the folder yet',
  start: 'Start', pause: 'Pause', go: 'Continue', stop: 'Stop', close: 'Close', saved: 'Saved', none: 'There is no song on this page.', reading: 'Reading the list…',
  of: 'of', keep: 'Leave this tab open until it is done.', ready: 'Import the result in TopPresenter with File ▸ Import.',
};
const RO = {
  open: 'Salvează pentru TopPresenter', this: 'Salvează cântarea', all: 'Tot ce are site-ul', choose: 'Alege ce salvezi', search: 'Caută', everything: 'Toate', only: 'Doar ce nu e încă în dosar',
  start: 'Începe', pause: 'Pauză', go: 'Continuă', stop: 'Oprește', close: 'Închide', saved: 'Salvat', none: 'Pe pagina aceasta nu e nicio cântare.', reading: 'Citesc lista…',
  of: 'din', keep: 'Lasă fila deschisă până la sfârșit.', ready: 'Importă rezultatul în TopPresenter din Fișier ▸ Import.',
};
const STYLE = `
:host { all: initial; position: fixed; right: 16px; bottom: 16px; z-index: 2147483000; color-scheme: light dark;
  --ground: light-dark(#fff, #1f1f22); --text: light-dark(#1d1d1f, #f5f5f7); --quiet: light-dark(#5f5f66, #a1a1a8); --line: light-dark(#d8d8de, #3c3c42); --accent: light-dark(#0062cc, #0a72e0); }
* { box-sizing: border-box; font: 13px/1.45 system-ui, sans-serif; color: inherit; }
button, input { border-radius: 8px; border: 1px solid var(--line); background: transparent; padding: 6px 12px; }
button { cursor: pointer; } button:disabled { opacity: .5; cursor: default; }
button.main { background: var(--accent); border-color: transparent; color: #fff; font-weight: 600; }
:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
.open { box-shadow: 0 4px 16px #0004; }
section { width: 320px; max-height: 70vh; display: flex; flex-direction: column; gap: 10px; padding: 14px; border-radius: 14px; border: 1px solid var(--line);
  background: var(--ground); color: var(--text); box-shadow: 0 10px 36px #0005; }
header, .row { display: flex; gap: 8px; align-items: center; } header { justify-content: space-between; } b { font-weight: 600; }
.row > button { flex: 1; } input[type=search] { width: 100%; } label { display: flex; gap: 8px; align-items: baseline; } label small { color: var(--quiet); }
.list { overflow: auto; min-height: 60px; max-height: 240px; border: 1px solid var(--line); border-radius: 8px; padding: 6px 8px; }
progress { width: 100%; accent-color: var(--accent); } p { margin: 0; color: var(--quiet); overflow-wrap: anywhere; } [hidden] { display: none !important; }`;

const make = (tag, props = {}, ...children) => { const e = Object.assign(document.createElement(tag), props); e.append(...children); return e; };

function start(site) {
  const text = /^ro/i.test(navigator.language) ? RO : EN;
  const host = make('div'), root = host.attachShadow({ mode: 'closed' });
  const say = make('p', { role: 'status' }), bar = make('progress', { hidden: true });
  const client = () => new Client({ delay: site.delay, log: line => { say.textContent = line; } });
  const here = () => site.at?.(new URL(location.href), document) ?? null;

  // The song on the page.
  const one = make('button', { className: 'main', textContent: text.this });
  one.onclick = () => guarded(one, async () => {
    const item = here(), result = item && await site.read(client(), item, {});
    if (!result) { say.textContent = text.none; return; }
    download([JSON.stringify(result.document, null, 2)], `${fileName(result.name)}.${result.document.format === 'TopPresenter Bible' ? 'tpbible' : 'tpsong'}`, 'application/json');
    say.textContent = `${text.saved}: ${result.name}`;
  });

  // Many of them.
  const search = make('input', { type: 'search', placeholder: text.search, hidden: true, ariaLabel: text.search }), list = make('div', { className: 'list', hidden: true });
  const only = make('input', { type: 'checkbox', checked: true }), canPick = typeof window.showDirectoryPicker === 'function';
  const begin = make('button', { textContent: text.start, className: 'main' }), pause = make('button', { textContent: text.pause, hidden: true }), stop = make('button', { textContent: text.stop, hidden: true });
  const state = { isPaused: false, isStopped: false, wake: null };
  const control = { async next() { while (state.isPaused && !state.isStopped) await new Promise(done => { state.wake = done; }); return !state.isStopped; } };
  pause.onclick = () => { state.isPaused = !state.isPaused; pause.textContent = state.isPaused ? text.go : text.pause; if (!state.isPaused) state.wake?.(); };
  stop.onclick = () => { state.isStopped = true; state.wake?.(); };
  search.oninput = () => { const wanted = search.value.toLowerCase(); for (const row of list.children) row.hidden = !row.textContent.toLowerCase().includes(wanted); };

  let choices = null;
  const showChoices = async () => {
    if (!site.choices || choices) return;
    say.textContent = text.reading;
    choices = await site.choices(client());
    list.append(...choices.items.map(({ key, name, note = '' }) => make('label', {}, make('input', { type: 'checkbox', value: key }), make('span', { textContent: name }), make('small', { textContent: note }))));
    list.hidden = false; search.hidden = choices.items.length < 12; say.textContent = '';
  };
  begin.onclick = () => guarded(begin, async () => {
    // Asked for first: a browser shows the folder dialog only right after a click.
    const disk = canPick ? new PickedFolder(await window.showDirectoryPicker({ mode: 'readwrite', id: 'toppresenter' })) : new Archive(site.name);
    const chosen = [...list.querySelectorAll('input:checked')].map(box => box.value);
    Object.assign(state, { isPaused: false, isStopped: false });
    for (const button of [pause, stop, bar]) button.hidden = false;
    bar.removeAttribute('value'); say.textContent = text.keep;
    window.addEventListener('beforeunload', hold);
    try {
      const library = await new Library(disk, site.id).open();
      const options = { ...(chosen.length && { [choices.option]: chosen.join(',') }), ...(canPick && only.checked && { new: true }) };
      let total = options.ids ? chosen.length : 0;
      const report = await run(site, { client: client(), library, options, control, say: (_, at) => {
        if (at?.total) total = at.total;
        if (at?.done !== undefined) { if (total) { bar.max = total; bar.value = at.done; } say.textContent = `${at.done} ${text.of} ${total || '…'}. ${text.keep}`; }
      } });
      await disk.finish();
      say.textContent = [...summary(report), ...(report.new + report.changed ? [text.ready] : [])].join('\n'); say.style.whiteSpace = 'pre-wrap';
    } finally {
      window.removeEventListener('beforeunload', hold);
      for (const button of [pause, stop, bar]) button.hidden = true;
      pause.textContent = text.pause;
    }
  });
  const hold = event => event.preventDefault();
  async function guarded(button, work) {
    button.disabled = true;
    try { await work(); } catch (error) { if (error.name !== 'AbortError') say.textContent = error.message; } finally { button.disabled = false; }
  }

  const many = [make('b', { textContent: site.choices ? text.choose : text.all }), search, list, ...(canPick ? [make('label', {}, only, text.only)] : []), make('div', { className: 'row' }, begin, pause, stop)];
  const close = make('button', { textContent: text.close });
  const panel = make('section', { hidden: true, ariaLabel: 'TopPresenter' }, make('header', {}, make('b', { textContent: `${site.name} → TopPresenter` }), close), one, ...(site.isWhole ? many : []), bar, say);
  const open = make('button', { className: 'open main', textContent: text.open });
  open.onclick = () => { panel.hidden = false; open.hidden = true; one.hidden = !here(); close.focus(); if (site.isWhole) guarded(begin, showChoices); };
  close.onclick = () => { panel.hidden = true; open.hidden = false; open.focus(); };
  // Sites that change the page without loading it again.
  setInterval(() => { if (!panel.hidden) one.hidden = !here(); }, 1000);
  root.append(make('style', { textContent: STYLE }), open, panel);
  document.body.append(host);
}
return { start };
})();

modules['userscript/panel.mjs'].start(modules['sites/resursecrestine.mjs'].default);
})();
