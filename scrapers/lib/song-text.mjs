// The lyrics of a song as a site has them → sections and the order they are
// sung in. The same rules as SongOutline.swift in the app: a heading is a whole
// word and what may follow it, a stanza that comes back is one section, and no
// two sections have one id.

import { fold, words } from './text.mjs';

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
export function heading(line) {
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
export function repeats(lines) {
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
export function trimmed(line) {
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
export function stanzas(lines) {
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
export function nameChoruses(units, title = '') {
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
export function outline(units, { names = 'ro', order = null, isSung = false } = {}) {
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
export function orderLine(lines) {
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
export const textLines = text => String(text ?? '').replace(/\r\r\n/g, '\n\n').replace(/\r\n?/g, '\n').replace(/\u00a0/g, ' ')
  .split('\n').map(text => ({ text: text.replace(/\s+$/, '') }));
