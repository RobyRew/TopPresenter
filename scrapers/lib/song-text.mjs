// The lyrics of a song as a site has them → sections and the order they are
// sung in. The same rules as SongOutline.swift in the app: a heading is a whole
// word and what may follow it, a stanza that comes back is one section, no two
// sections have one id, and a chorus written once is sung after every verse.
// What a site leaves unmarked is only guessed here (nameChoruses): the app takes
// a file as it is.

import { fold, words } from './text.mjs';

// ── Headings ────────────────────────────────────────────────────────────────

const KINDS = {
  verse: 'v verse vers verset verso versul strofa strophe estrofa couplet versszak куплет строфа',
  chorus: 'c r ref refren refrenul refrain refrao chorus cor corul coro estribillo припев приспів',
  bridge: 'b bridge pod punte puntea puente pont ponte bruecke brucke мост',
  prechorus: 'p pre prechorus prerefren prerefrain prestribillo preestribillo precoro prerefrao',
  intro: 'i intro intr introducere introduccion introduction introducao introduzione',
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
  // "-CHORUS-", "*Refren*", "- refren", "» REFREN ↻": drawn around a heading, not sung.
  const drawn = line.trim().match(/^[-–—*=~_#»►▶•]+\s*(\p{L}[^-–—*=~_»↻⟳]*?)\s*[-–—*=~_«↻⟳]*$/u);
  if (drawn && drawn[1] !== line.trim()) {
    const head = heading(drawn[1]);
    if (head?.kind && !head.rest) return { ...head, at: line.length };
  }
  // "x3 R: Text": how often, before what.
  const times = line.match(/^\s*(?:[x×]\s*(\d)|(\d)\s*[x×])\s+(?=\p{L})/u);
  if (times) {
    const head = heading(line.slice(times[0].length));
    if (head?.kind) return { ...head, at: head.at + times[0].length, repeat: Math.max(head.repeat, +(times[1] ?? times[2])) };
  }
  let text = line.trim();
  const wrapped = /^[[(].*[\])]:?$/.test(text) && text.length > 2;
  const inner = wrapped ? text.replace(/^[[(]\s*/, '').replace(/\s*[\])]:?$/, '') : text.replace(/^[#*]+\s*/, '');
  const whole = out => ({ number: null, part: '', repeat: 1, rest: '', at: line.length, label: '', ...out });
  const rest = after => ({ rest: after.trim(), at: after.trim() ? line.lastIndexOf(after.trim()) : line.length });

  // "2: Un stâlp de nor", and not "2:8" or "3 :/".
  let m = inner.match(/^(\d{1,3})\s*(?:(?:[.)]|:(?!\s*[/|\d]))\s*(?!\d)(.*))?$/s);
  if (m) return whole({ kind: null, number: +m[1], ...rest(m[2] ?? '') });

  m = inner.match(/^(pre[\s-]?)?(\p{L}{1,16})(?!\p{L})(.*)$/isu);
  if (!m) return null;
  const word = fold((m[1] ?? '').replace(/[\s-]/g, '') + m[2]);
  const kind = KIND.get(word) ?? (word.startsWith('pre') && KIND.get(word.slice(3)) === 'chorus' ? 'prechorus' : undefined);
  if (!kind) return null;
  let tail = m[3], number = null, part = '', repeat = 1, marked = false;
  const take = re => { const hit = tail.match(re); if (hit) tail = tail.slice(hit[0].length); return hit; };

  let hit = take(/^\s*#?\s*(\d{1,3})(?!\s*[x×])([a-z](?!\p{L}))?/iu);
  if (hit) { number = +hit[1]; part = (hit[2] ?? '').toLowerCase(); }
  else if ((hit = take(/^\s+([ivx]{1,4})(?![\p{L}])/iu)) && ROMAN[hit[1].toLowerCase()]) number = ROMAN[hit[1].toLowerCase()];
  else if (hit) tail = hit[0] + tail;
  // Not the ":" of a repeat mark written with a space, ": /".
  if (take(/^\s*(?:[.:](?!\s*\/{1,2}\s*$)\s*)+/)) marked = true;
  // "Ref. 2 /: Text"
  if (marked && number === null && (hit = take(/^\s*(\d{1,2})\s*(?=[.:)]|\/{1,2}\s?:|$)[.:)]*/))) number = +hit[1];
  // "C: 3x/: cu tine :/ Isuse" repeats three words of a line and not the chorus.
  if ((hit = take(/^\s*\(?\s*(?:[x×]\s*(\d{1,2})|(\d{1,2})\s*[x×]|bis)\s*\)?(?![\p{L}\d]|\s*(?:\/{1,2}|\|{1,2})\s?:)/iu))) {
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
  return whole({ kind, number, part, repeat, word, label: tail.trim() || word.length === 1 ? '' : text.replace(/[\s(]*(?:[x×]\s*\d{1,2}|\d{1,2}\s*[x×]|(?<=\s)bis)[\s):.]*$/i, '').replace(/^[[(#*\s]+|[\])\s:.]+$/g, ''), ...rest(tail) });
}

const BESIDE = new Set('half chord chords reprise freely build out up down to same as mod rap together with oh spontaneous espontaneo espontanea y and'.split(' '));

/**
 * A line that stands where a chart has its headings: "Verse 1 (Agnus Dei)",
 * "Intro Chorus", "Half-Chorus", "Bridge |2X|" → as `heading`, with the whole of
 * it for a label; null when it has words no heading has ("Corona de espinas").
 * `isSure`: the site says that it is one.
 */
export function chartHeading(line, { isSure = false } = {}) {
  const own = heading(line);
  if (own?.kind && !own.rest) return own;
  const count = /[(|]?\s*(?:(\d{1,2})\s*[x×]|[x×]\s*(\d{1,2}))\s*[)|]?(?![\p{L}\d])/iu, times = line.match(count);
  const label = line.replace(count, ' ').replace(/\s+/g, ' ').replace(/^[\s[]+|[\]\s:.<|]+$/g, '');
  const said = fold(label.replace(/\([^)]*\)?/g, ' ').replace(/pre[\s-]+(?=\p{L})/giu, 'pre')).match(/\p{L}+/gu) ?? [];
  // "Final Chorus" is a chorus, "Final Chord" an ending.
  const known = said.filter(word => word.length > 1 && KIND.has(word)), first = known.find(word => KIND.get(word) !== 'ending') ?? known[0];
  if (!label || (!isSure && (!first || !said.every(word => (word.length > 1 && KIND.has(word)) || word.length === 1 || BESIDE.has(word))))) return null;
  const number = label.match(/\p{L}\s*(\d{1,2})(?!\d)/u)?.[1];
  return { kind: KIND.get(first) ?? 'other', number: number ? +number : null, part: '', repeat: +(times?.[1] ?? times?.[2] ?? 1), word: first ?? '', label, rest: '', at: line.length };
}

// ── Repeats ─────────────────────────────────────────────────────────────────

const OPEN = /(?:\/{1,2}|\|{1,2}|\[)\s?:/g;
// With spaces between, and not where the slash opens the next one: "zice: /: Text".
const CLOSE = /:(?:\/{1,2}|\|{1,2}|\]|\s{1,3}(?:\/{1,2}|\|{1,2}|\])(?!\s?:))/g;
const COUNT = String.raw`\(?\s*\/?\s*(?:[x×]\s*(\d{1,2})|(\d{1,2})\s*[x×]|bis(?:\s*[x×]?\s*(\d{1,2}))?)(?:\s*ori)?\s*\)?`;

/**
 * Marks written one way, "/: … :/ x3", and `repeat` for a stanza that is
 * repeated whole. Marks around some of its lines stay in the text: as a repeat
 * of the whole stanza they made the congregation sing the rest twice too.
 */
export function repeats(lines) {
  // "|2x|" and "… | 3x |" of a chart.
  lines = lines.map(line => (/\|\s*\d{1,2}\s*[x×]\s*\|\s*$/i.test(line.text) ? { ...line, text: line.text.replace(/\|\s*(\d{1,2})\s*[x×]\s*\|\s*$/i, 'x$1') } : line));
  // ". /: Text": what is left of a number.
  lines = lines.map((line, i) => (i === 0 && /^\s*[.,;]\s+(?=\/|\p{L})/u.test(line.text) && !line.chords?.length ? { ...line, text: line.text.replace(/^\s*[.,;]\s+/, '') } : line));
  // ";/" and "/;" are ":/" and "/:" with a slip of the finger.
  if (lines.some(line => /\/;\s*\p{L}/u.test(line.text)) && lines.some(line => /;\/(?![:/])/.test(line.text))) {
    lines = lines.map(line => ({ ...line, text: line.text.replace(/\/;(?=\s*\p{L})/gu, '/:').replace(/;\/(?![:/])/g, ':/') }));
  }
  // "… împăcat! : \\": the other slash.
  lines = percents(lines.map(line => (/:\s*\\|\\\s*:/.test(line.text) ? { ...line, text: line.text.replace(/\s*:\s*\\/g, ' :/').replace(/\\\s*:/g, '/:') } : line)));
  // "3x /: cu tine :/ Isuse": how often, behind what is repeated.
  lines = lines.map(line => (line.chords?.length ? line : { ...line, text: line.text.replace(/(?<![\p{L}\d])(\d)\s*[x×]\s*((?:\/{1,2}|\|{1,2})\s?:[^:]+:\s?(?:\/{1,2}|\|{1,2}))(?!\s*[x×]?\s*\d)/giu, '$2 x$1') }));
  // "… viață. /X3" under a stanza without marks closes it.
  const last = lines.at(-1);
  if (last && /\S\s*\/\s*(?:[x×]\s*\d{1,2}|\d{1,2}\s*[x×])\s*$/i.test(last.text) && !lines.some((line, i) => (/[:/|]\s*\S*[:/|]/.test(line.text) || (i < lines.length - 1 && line.text.includes('/'))))) {
    lines = [...lines.slice(0, -1), { ...last, text: last.text.replace(/\s*\/\s*(\S+\s*\S*)\s*$/, ' :/ $1') }];
  }
  let out = colons(lines).map(raw => {
    // "/ … / 2x" is the same thing without its colons.
    const bare = raw.text.match(/^\s*\/(?![:/])\s*(.+?)\s*\/\s*(\d)\s*[x×]\s*$/);
    const line = bare && !raw.chords?.length ? { ...raw, text: `/: ${bare[1]} :/ x${bare[2]}` } : raw;
    // An opening mark that ends a line was meant to close it.
    const text = line.text.replace(ENDS_OPEN, (m, count) => (/:\s?[/|]/.test(line.text.slice(0, -m.length)) ? m : `:/ ${count ?? ''}`.trimEnd()))
      .replace(CLOSE, ':/').replace(OPEN, '/:');
    return shifted(line, text);
  });
  // Opened twice and closed once, at the very end; or opened and never closed.
  const count = mark => out.reduce((sum, l) => sum + l.text.split(mark).length - 1, 0), slips = [count('/:'), count(':/')];
  if (slips[0] === 2 && slips[1] === 1 && /^\s*\/:/.test(out[0].text) && /:\/\s*(?:\(?\s*(?:[x×]\s*\d|\d\s*[x×])\s*\)?)?[\s.,;!]*$/i.test(out.at(-1).text)) {
    const at = out.findLastIndex(l => l.text.includes('/:')), from = out[at].text.lastIndexOf('/:');
    if (at || from > out[0].text.indexOf('/:')) out[at] = shifted(out[at], (out[at].text.slice(0, from) + out[at].text.slice(from + 2)).replace(/ {2,}/g, ' '), from, 2);
  } else if (slips[0] === 1 && slips[1] === 0) {
    const last = out.findLastIndex(l => l.text.trim());
    out[last] = { ...out[last], text: `${out[last].text.trimEnd()} :/` };
  }
  out = counted(out);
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
  // Closed at its very end and opened nowhere: from the beginning, as in a score.
  if (opens === 0 && closes === 1 && end) {
    repeat = +(end[1] ?? end[2] ?? end[3] ?? 2);
    out = out.map(line => (line.text.includes(':/') ? trimmed({ ...line, text: line.text.slice(0, line.text.lastIndexOf(':/')) }) : line)).filter(line => line.text || line.chords?.length);
  }
  // What stands between two marks is sung twice: ":/ x2" says it again.
  out = out.map(line => (/:\/\s*\(?\s*(?:[x×]\s*2|2\s*[x×]|bis)\s*\)?(?![\p{L}\d])/iu.test(line.text) ? { ...line, text: line.text.replace(/:\/\s*\(?\s*(?:[x×]\s*2|2\s*[x×]|bis)\s*\)?(?![\p{L}\d])/giu, ':/') }
    : /:\/\s*\(?\s*\d\s*[x×]/i.test(line.text) ? { ...line, text: line.text.replace(/:\/\s*\(?\s*(\d)\s*[x×]\s*\)?/gi, ':/ x$1') } : line));
  return { lines: out, repeat: Math.min(Math.max(repeat, 1), 20), isUneven: opens !== closes || slips[0] !== slips[1] };
}

/** "% Un rând … alt rând %": marks as well, where each has its other half. */
function percents(lines) {
  const START = /^\s*%\s*(?=[\p{L}„“"'])/u, END = /\s*%(?=\s*(?:\(?\s*(?:[x×]\s*\d{1,2}|\d{1,2}\s*[x×]|bis)\s*\)?)?\s*[.,;!]?\s*$)/iu;
  const starts = lines.filter(line => START.test(line.text)).length;
  if (!starts || starts !== lines.filter(line => END.test(line.text) && line.text.trim() !== '%').length) return lines;
  return lines.map(line => {
    const text = line.text.replace(END, ' :/');
    return START.test(text) ? shifted(line, text.replace(START, '/: '), text.match(START)[0].length - 1, text.match(START)[0].length - 3) : { ...line, text };
  });
}

/**
 * "Un rând x2" without marks around anything. Far to the right of the last line
 * it counts the stanza, as it does under a stanza of one line; at the end of a
 * line it counts that line.
 */
function counted(lines) {
  const COUNTED = /^(.*?\S)(\s+|(?=\())\(?\s*(?:[x×]\s*([2-9])|([2-9])\s*[x×])\s*\)?\s*[.,;!]?\s*$/i;
  if (lines.some(line => /[/|]\s?:|:\s?[/|]/.test(line.text))) return lines;
  const at = lines.map((line, i) => (COUNTED.test(line.text) && /\p{L}{2}/u.test(line.text) ? i : -1)).filter(i => i >= 0);
  if (!at.length) return lines;
  const [, words, gap, before, after] = lines[at[0]].text.match(COUNTED), times = +(before ?? after);
  if (at.length === 1 && at[0] === lines.length - 1 && (lines.length === 1 || gap.length > 2)) {
    return lines.map((line, i) => {
      const text = i === at[0] ? `${words} :/ x${times}` : line.text;
      return i ? { ...line, text } : shifted(line, `/:${text}`, -1, -2);
    });
  }
  return lines.map((line, i) => {
    if (!at.includes(i)) return line;
    const [, words, , before, after] = line.text.match(COUNTED), times = +(before ?? after);
    return shifted(line, `/: ${words} :/${times > 2 ? ` x${times}` : ''}`, -1, -3);
  });
}

const ENDS_OPEN = /(?:\/{1,2}|\|{1,2}):\s*((?:[x×]\s*\d{1,2}|\d{1,2}\s*[x×]|bis)\s*)?$/i;

/**
 * "/ Un rând … alt rând /": the marks without their colons, one at the start of
 * a line and one at the end of the same or a later one. Only when each has its
 * other half: a slash alone can be anything.
 */
function colons(lines) {
  const START = /^(\s*)\/{1,2}(?=\s*[\p{L}\p{N}„“"'’´])/u, END = /(?<![:/\s])\s*\/{1,2}(?=\s*(?:\(?\s*(?:[x×]\s*\d{1,2}|\d{1,2}\s*[x×]|bis)\s*\)?)?\s*[.,;!]?\s*$)/iu;
  const opens = /(?:\/{1,2}|\|{1,2})\s?:(?!\s*(?:[x×]?\d?[x×]?\s*)?$)/, closes = /(?::\s{0,3}\/{1,2}|\/{1,2}:\s*(?:[x×]\s*\d{1,2}|\d{1,2}\s*[x×])?\s*$)/;
  const marks = [];
  lines.forEach(({ text, chords }, i) => {
    if (chords?.length) return;
    if (START.test(text)) marks.push({ i, isOpen: true, isBare: true });
    else if (opens.test(text)) marks.push({ i, isOpen: true });
    if (closes.test(text)) marks.push({ i, isOpen: false });
    else if (END.test(text)) marks.push({ i, isOpen: false, isBare: true });
  });
  if (marks.length % 2 || marks.some((mark, k) => mark.isOpen !== (k % 2 === 0)) || !marks.some(mark => mark.isBare)) return lines;
  const out = [...lines];
  for (const { i, isOpen, isBare } of marks) {
    if (!isBare) continue;
    out[i] = { ...out[i], text: isOpen ? out[i].text.replace(START, '$1/:') : out[i].text.replace(END, ' :/') };
  }
  return out;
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
    const head = line.heading ?? (line.text.trim() ? heading(line.text) : null);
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
  if (full < (hasPairs ? 4 : 6) || together > full * 0.15) return hasPairs ? spacedStanzas(lines, isEmpty) : lines;
  return lines.filter((line, i) => !isEmpty(line) || (i > 0 && isEmpty(lines[i - 1])));
}

/** The same for one stanza of a song that has others written close together. */
function spacedStanzas(lines, isEmpty) {
  const out = [];
  for (let i = 0; i < lines.length;) {
    let end = i;
    while (end < lines.length && !(isEmpty(lines[end]) && isEmpty(lines[end + 1] ?? { text: '' }))) end++;
    const block = lines.slice(i, end), full = block.filter(line => !isEmpty(line));
    const isSpaced = full.length >= 3 && block.length === full.length * 2 - 1 && block.every((line, k) => isEmpty(line) === (k % 2 === 1)) && !full.some(line => heading(line.text)?.kind === null);
    out.push(...(isSpaced ? full : block));
    while (end < lines.length && isEmpty(lines[end])) out.push(lines[end++]);
    i = end;
  }
  return out;
}

/**
 * Which of the stanzas a site leaves unmarked is the chorus. In a song with
 * numbered verses it is the one between them; without numbers, the one that
 * comes back, or that begins with the second half of a title "A - B".
 */
export function nameChoruses(units, title = '') {
  const has = unit => unit.lines.length > 0;
  const text = unit => words(repeats(unit.lines).lines.map(l => l.text).join(' '));
  // Chords and no words: played between two stanzas, and not a part of either.
  units = units.map((unit, i) => (!unit.kind && unit.number === null && has(unit) && unit.lines.every(l => !l.text.trim())
    ? { ...unit, kind: i ? 'interlude' : 'intro', isPlayed: true } : unit));
  const seen = new Map();
  for (const unit of units) if (has(unit)) seen.set(text(unit), (seen.get(text(unit)) ?? 0) + 1);
  const isMarked = units.some(u => u.kind === 'chorus');
  // "E: Isus! Isus!" among the lines of a chorus with verses still to come is
  // what the others answer, and not how the song ends.
  const lastVerse = units.findLastIndex(u => u.number !== null && (u.kind === null || u.kind === 'verse'));
  units = units.reduce((all, unit, i) => {
    const before = all.at(-1);
    if (unit.kind === 'ending' && i < lastVerse && has(unit) && before?.kind === 'chorus' && has(before)) all[all.length - 1] = { ...before, lines: [...before.lines, ...unit.lines] };
    else all.push(unit);
    return all;
  }, []);
  const isNumbered = units.some(u => u.number !== null && (u.kind === null || u.kind === 'verse'));
  const second = title.includes(' - ') ? words(title.split(' - ').slice(1).join(' ')) : '';
  const isNamed = unit => second.length > 5 && text(unit).startsWith(second);

  if (!isNumbered) {
    const marked = units.filter(u => u.kind === 'chorus' && has(u)).map(text);
    const guessed = isMarked || units.some(u => has(u) && !u.kind && (isNamed(u) || seen.get(text(u)) > 1)) ? new Set() : unlikeTheOthers(units, title);
    return units.map((unit, i) => {
      if (unit.kind || !has(unit)) return unit;
      if (guessed.has(unit)) return { ...unit, kind: 'chorus', isGuessed: guessed.reason };
      const named = i > 0 && isNamed(unit);
      // With one marked, perhaps only its last time: the others with its words.
      const isIt = isMarked ? marked.some(words => words.startsWith(text(unit))) : named || seen.get(text(unit)) > 1;
      return isIt ? { ...unit, kind: 'chorus' } : unit;
    });
  }

  // The stanzas after each verse that have no number.
  const runs = [];
  let verse = null;
  for (const unit of units) {
    if (unit.number !== null && unit.kind !== 'chorus') { verse = unit; runs.push([]); }
    else if (unit.isPlayed) continue;
    else if (unit.kind) verse = null;
    else if (verse && has(unit)) runs.at(-1).push(unit);
  }
  const filled = runs.filter(run => run.length);
  const isOnce = filled.length === 1 && filled[0].length <= 2;
  // What the title names after one verse is a chorus after the others too,
  // where each verse has one with words of its own.
  const named = filled.find(run => run.some(isNamed)), place = named?.findIndex(isNamed);
  const beside = new Set(named && filled.every(run => run.length === named.length) ? filled.map(run => run[place]) : []);
  const first = units.find(u => u.number !== null && (u.kind === null || u.kind === 'verse'));
  let last = null, parts = 0, isBefore = true;
  return units.map(unit => {
    if (unit.isPlayed) return unit;
    if (unit === first) isBefore = false;
    if (unit.number !== null || unit.kind) { last = unit; parts = 0; return unit; }
    if (!has(unit)) return unit;
    const comesBack = seen.get(text(unit)) > 1;
    if (!isMarked && last && (comesBack || isOnce || isNamed(unit) || beside.has(unit))) return { ...unit, kind: 'chorus' };
    // Before "1." it is no verse, or there were two first ones.
    if (isBefore && first?.number === 1) return { ...unit, kind: isMarked || filled.length ? 'intro' : 'chorus' };
    if (!last || last.number === null || last.kind === 'chorus') return unit;
    // Verses of several stanzas: 1, 1b, 1c.
    parts += 1;
    return { ...unit, kind: 'verse', number: last.number, part: String.fromCharCode(97 + parts) };
  });
}

/** How many syllables a line has, near enough to compare two lines. */
const syllables = text => (fold(text).match(/[aeiouy]+/g) ?? []).length;

/**
 * The second of several stanzas that nothing marks is the chorus when the song
 * is named after it, when it alone is repeated, or when the others are built
 * alike and it is not.
 */
function unlikeTheOthers(units, title) {
  const all = units.filter(u => u.lines.length && !u.isPlayed), none = new Set();
  if (all.length < 2 || all.some(u => u.kind || u.number !== null)) return none;
  const read = all.map(u => { const { lines, repeat } = repeats(u.lines); return { lines: lines.map(l => l.text).filter(t => t.trim()), repeat }; });
  const [first, second, ...rest] = read;
  const opening = stanza => words(stanza.lines[0] ?? ''), name = words(title);
  if (!second.lines.length || all.length > 12) return none;
  const isTitle = name.length > 9 && name.includes(' ') && opening(second).startsWith(name) && !opening(first).startsWith(name.split(' ').slice(0, 2).join(' ')) && !words(first.lines.join(' ')).includes(name);
  // Its first line opens another stanza as well, and none beside it.
  const again = all.slice(2).filter((_, i) => i > 0 && opening(rest[i]).length > 9 && opening(rest[i]) === opening(second));
  const others = [first, ...rest.filter((_, i) => !again.includes(all[i + 2]))];
  const returns = again.length > 0 && opening(first) !== opening(second) && others.length > again.length;
  let isUnlike = '';
  if (others.length >= 2 && !isTitle && !returns) {
    const sizes = new Set(others.map(o => o.lines.length)), alone = second.repeat > 1 && others.every(o => o.repeat === 1);
    if (sizes.size === 1) {
      const apart = (a, b) => a.lines.reduce((sum, line, i) => sum + Math.abs(syllables(line) - syllables(b.lines[i])), 0) / a.lines.length;
      const alike = Math.max(...others.slice(1).map(o => apart(others[0], o)));
      if (second.lines.length !== others[0].lines.length) {
        // Four lines written as five, or two verses without the space between
        // them, are no other stanza. Of three stanzas any can be the odd one.
        const sum = o => o.lines.reduce((all, line) => all + syllables(line), 0), usual = others.reduce((all, o) => all + sum(o), 0) / others.length;
        const share = sum(second) / usual, perLine = share * others[0].lines.length / second.lines.length;
        const isSplit = Math.abs(share - 1) < 0.18 || (Math.abs(share - Math.round(share)) < 0.12 * Math.round(share) && Math.abs(perLine - 1) < 0.1);
        isUnlike = alone ? 'repeat+size' : others.length > 2 && alike <= 1.5 && !isSplit ? 'size' : '';
      }
      else isUnlike = alone ? 'repeat' : others.length > 2 && alike <= 1.2 && Math.min(...others.map(o => apart(o, second))) >= Math.max(1.8, alike * 2) ? 'metre' : '';
    } else isUnlike = alone && sizes.size <= 2 ? 'repeat-uneven' : '';
  }
  return isTitle || returns || isUnlike ? Object.assign(new Set([all[1], ...(returns ? again : [])]), { reason: isTitle ? 'title' : returns ? 'returns' : isUnlike }) : none;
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
    // The same words over other chords are the chorus a tone higher.
    const chords = lines.flatMap(l => l.chords ?? []).map(c => c.sym), before = known.get(key) && sections.find(s => s.id === known.get(key));
    if (before && chords.length && !before.lines.some(l => l.chords?.length)) before.lines = lines.map(({ text, chords }) => (chords?.length ? { text, chords } : { text }));
    if (known.has(key) && !isOtherwisePlayed(before.lines.flatMap(l => l.chords ?? []).map(c => c.sym), chords)) {
      // Written again with a number of its own: "R: … :/ x3" at the end.
      const id = known.get(key), before = sections.find(s => s.id === id).repeat ?? 1, now = Math.max(repeat, unit.repeat ?? 1);
      for (let n = before === 1 ? now : 1; n > 0; n--) sung.push(id);
      continue;
    }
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
  let arrangement = sung, inferred = units.some(u => u.isGuessed);
  const asked = order && order.map(token => find(token, sections, meta)).filter(Boolean);
  if (asked?.length && asked.length === order.length) arrangement = asked;
  else if (!isSung) {
    const again = afterEveryVerse(sections, sung, meta);
    if (again) { arrangement = again; inferred = true; }
  }
  return { sections, arrangement, written, inferred, uneven };
}

/** More than half of the chords are others: played in another key, or another song's. */
function isOtherwisePlayed(before, now) {
  if (before.length < 2 || now.length < 2) return false;
  const root = sym => sym.match(/^[A-H][#b]?m?(?!aj)/)?.[0] ?? sym, roots = new Set(before.map(root));
  return now.filter(sym => !roots.has(root(sym))).length > now.length / 2;
}

/**
 * A hymn prints its chorus once, after the first verse or before it, and sings
 * it after every one; left as printed it was projected once. The same for the
 * first of two choruses, up to where the second stands. Null for a song that
 * writes its chorus out more than once: it says itself where it is sung.
 */
function afterEveryVerse(sections, sung, meta) {
  const kind = id => meta.get(id).kind, choruses = sung.filter(id => kind(id) === 'chorus');
  if (!choruses.length || sung.length !== sections.length) return null;
  // Verses with what belongs to each of them: 1, 1b, and the bridge behind it.
  const groups = [];
  let lead = [];
  for (const id of sung) {
    const open = groups.at(-1);
    if (kind(id) === 'verse' && (!open || open.rest.length || meta.get(open.verses.at(-1)).number !== meta.get(id).number)) groups.push({ verses: [id], rest: [] });
    else if (kind(id) === 'verse') open.verses.push(id);
    else if (open) open.rest.push(id);
    else lead.push(id);
  }
  const own = group => group.rest.filter(id => kind(id) === 'chorus');
  let current = lead.filter(id => kind(id) === 'chorus').slice(-1), pattern = [], changed = false;
  // Printed under the last verse only, it can be meant for the end.
  if (!groups.length || (!current.length && groups.findIndex(g => own(g).length) === groups.length - 1)) return null;
  const out = [...lead];
  for (const group of groups) {
    out.push(...group.verses);
    if (own(group).length) {
      current = own(group);
      pattern = group.rest.slice(0, group.rest.indexOf(current[0])).map(kind);
      out.push(...group.rest);
    } else if (current.length) {
      // Behind the bridge where the first one stands there too, else before it.
      let at = 0;
      while (at < group.rest.length && pattern[at] === kind(group.rest[at])) at++;
      out.push(...group.rest.slice(0, at), ...current, ...group.rest.slice(at));
      changed = true;
    } else out.push(...group.rest);
  }
  return changed ? out : null;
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

/** "Ordine: 1 R 2 R C R" or "O: 1 B R 2 B R" among the lyrics → the order, and the lyrics without it. */
export function orderLine(lines) {
  let order = null;
  const kept = lines.filter(line => {
    const m = line.text.match(/^\s*(?:ordinea?|order)(?:\s+\p{L}+)?\s*:\s*(.+)$/iu);
    // "O: Doamne" is an exclamation: here every one is a number or a capital.
    const short = m ? null : line.text.match(/^\s*O\s*:\s*((?:(?:\d{1,2}[a-z]?|\p{Lu}\d?)(?:[\s,;.–-]+|$)){3,})$/u);
    const tokens = (m ?? short)?.[1].split(/[\s,;.–-]+/).filter(Boolean) ?? [];
    if (!tokens.length || !tokens.every(token => /^\p{L}{0,8}\d{0,2}[a-z]?$/iu.test(token))) return true;
    order = tokens;
    return false;
  });
  return { lines: kept, order };
}

const CREDIT = /^\s*(?:tradus[aă]?\s+de|(?:autor(?:ul)?\s+)?(?:text|versuri|cuvinte|muzic[aă]|melodi[ae]|compozitor|autor|traducere[a]?|traduc[aă]tor|adaptare|copyright|sursa))(?:\s*(?:[,/&]|[șsş]i)\s*(?:text|versuri|cuvinte|muzic[aă]|melodi[ae]|adaptare|traducere))?\s*:\s*\S/iu;

/** Who wrote it and where to hear it, written under the last verse → out of the lyrics. */
export function credits(lines) {
  const about = [], kept = [];
  for (const line of lines) {
    // Also "https: /youtu. be/…", as an editor left it: no line with an address in it is sung.
    const isLink = /https?\s*:\s*\/|(?<!\p{L})www\.\s*\p{L}/iu.test(line.text);
    if (!isLink && !CREDIT.test(line.text)) { kept.push(line); continue; }
    // "The English version is here:" above a link.
    if (isLink && /:\s*$/.test(kept.at(-1)?.text ?? '') && !heading(kept.at(-1).text)) about.push(kept.pop().text.trim());
    about.push(line.text.trim().replace(/(https?)\s*:[\s/]*(.*)$/i, (_, scheme, rest) => `${scheme}://${rest.replace(/([./?=])\s+/g, '$1')}`).replace(/^(?:\p{L}|\|)\s*:\s*(?=http)/iu, ''));
  }
  return { lines: kept, about };
}

/**
 * "1 / 8", "2 / 8": which slide the words were copied from. One alone could be
 * a time signature, so there have to be two that count the same slides.
 */
export function withoutPageMarks(lines) {
  const mark = line => line.text.match(/^\s*(\d{1,2})\s*\/\s*(\d{1,2})\s*$/), marks = lines.map(mark).filter(Boolean);
  const isCount = marks.length > 1 && marks.every((m, i) => m[2] === marks[0][2] && +m[1] <= +m[2] && (!i || +m[1] > +marks[i - 1][1]));
  return isCount ? lines.map(line => (mark(line) ? { text: '' } : line)) : lines;
}

/**
 * The title written over the words, in a paragraph of its own: it was sung as a
 * first verse. Only where the words go on with it again; a line of its own that
 * comes nowhere else may be one that is sung.
 */
export function withoutTitle(units, title) {
  const [first, second] = units, line = first?.lines[0]?.text ?? '';
  if (!second || first.lines.length !== 1 || first.kind || first.number !== null || first.lines[0].chords?.length) return units;
  const bare = words(line.replace(/\s*\([^)]*\)\s*$/, '')), wanted = words(title);
  if (!bare || (words(line) !== wanted && bare !== wanted)) return units;
  return `${words(second.lines.map(l => l.text).join(' '))} `.startsWith(`${bare} `) ? units.slice(1) : units;
}

/** Text with one line per line → lines, for sites that have no chords. */
export const textLines = text => String(text ?? '').replace(/\r\r\n/g, '\n\n').replace(/\r\n?|[\v\u2028]/g, '\n').replace(/\u00a0/g, ' ')
  .split('\n').map(text => ({ text: text.replace(/\s+$/, '') }));
