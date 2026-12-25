// Chord charts written as text: a line of chords above its line of lyrics.

import { heading, textLines } from './song-text.mjs';

const SOLFEGE = { do: 'C', re: 'D', mi: 'E', fa: 'F', sol: 'G', la: 'A', si: 'B' };
const QUALITY = /^(?:maj|min|sus|add|dim|aug|omit|no|m|M|[0-9]|[#b♯♭+\-°øΔ△()])*$/;
/** "DSUS", "EAug", "Gma7", "Cdom7": the same, written as the app does. */
const quality = rest => rest.replace(/maj|min|sus|add|dim|aug/gi, word => word.toLowerCase()).replace(/^ma(?=\d|$)/, 'maj').replace(/^dom(?=\d)/, '');
/** What stands between chords and is none: "-", "///", "\\", "||:", "%". */
const BETWEEN = /^(?:[-–—.,:*%/\\>•[\]]+|\(|\)|\((?:repeat|repetă|tacere|pauz[aă])\)|pauz[aă])$/i;

/**
 * "G", "F#m7", "C/E", "e" (E minor), "Sol", "lam" → a chord as the app writes
 * it, or null. `lowerIsMinor`: "la" beside "Sol" and "Do" is A minor; in a chart
 * with no capitals at all it only says A.
 */
export function chord(token, { lowerIsMinor = false } = {}) {
  const text = token.replace(/♯/g, '#').replace(/♭/g, 'b').replace(/[⁰¹²³⁴-⁹]/g, digit => digit.normalize('NFKC')).replace(/^\((.*)\)$/, '$1');
  if (/^N\.?C\.?$/.test(text)) return 'N.C.';
  const [head, ...basses] = text.split('/');
  const read = part => {
    let m = part.match(/^(do|re|mi|fa|sol|la|si)(#|b|is|es)?(.*)$/i);
    if (m && QUALITY.test(m[3])) {
      const isMinor = m[1][0] === m[1][0].toLowerCase() && !/^m(?!aj)/.test(m[3]) && m[1] !== m[1].toUpperCase();
      return { root: SOLFEGE[m[1].toLowerCase()] + (m[2] ? (/^(#|is)$/i.test(m[2]) ? '#' : 'b') : ''), rest: m[3], isSolfege: true, isMinor };
    }
    m = part.match(/^([A-H])([#b]?)(.*)$/);
    if (m && QUALITY.test(quality(m[3]))) return { root: m[1] + m[2], rest: quality(m[3]) };
    // "Gis", "Fism": the German names of the sharps.
    m = part.match(/^([CDFGA])is(.*)$/);
    if (m && QUALITY.test(quality(m[2]))) return { root: `${m[1]}#`, rest: quality(m[2]) };
    m = part.match(/^([a-h])([#b]?)m?([0-9]*)$/);
    return m ? { root: m[1].toUpperCase() + m[2], rest: m[3], isMinor: true } : null;
  };
  const main = read(head);
  if (!main) return null;
  const bass = basses.map(part => (/^[0-9]+$/.test(part) ? part : read(part)));
  if (bass.some(part => part === null)) return null;
  const minor = main.isMinor && (!main.isSolfege || lowerIsMinor) ? 'm' : '';
  // "CM" is C, and "CM7" another chord.
  return main.root + minor + (main.rest === 'M' ? '' : main.rest) + bass.map(part => '/' + (typeof part === 'string' ? part : part.root + part.rest)).join('');
}

/** "| Em / / / | D/F# |", "C // G // Dsus": bars that are played → their chords one after the other, or null. */
export function bars(text) {
  const tokens = text.split(/[\s|,]+|\/{2,}/).map(token => token.replace(/^\/+|\/+$/g, '')).filter(token => token && !BETWEEN.test(token)), found = [];
  if (!tokens.length || !tokens.every(token => /^(?:[A-H]|[a-h]#|N\.C)/.test(token) && chord(token))) return null;
  // "Amin", "A", "E": words, unless bars are drawn around them.
  if (!/[|/,]/.test(text) && tokens.every(token => /^(?:A|E|Am|Amin)$/.test(token))) return null;
  let at = 0;
  for (const token of tokens) { found.push({ sym: chord(token), pos: at }); at += token.length + 1; }
  return found;
}

/**
 * The chords of a line that holds nothing else, each at its column; null for a
 * line of lyrics. `next`: the line below. One chord alone ("a", "E", "La") is
 * also a word, and is a chord only above lyrics and out at a column.
 */
export function chordLine(line, next = '', options = {}) {
  let label = line.match(/^\s*[[(]?((?:intro|final|outro|interludiu|interlude|inter|instrumental|solo|coda|ending)\w*)\s*[\])]?\s*:?\s+(?=\S)/i), isPart = false;
  if (!label) {
    // "Refren: G D Em", "2. G D Em": the chords of a part, beside its name.
    const head = heading(line);
    if ((head?.kind || head?.number) && head.rest && head.at > 1) { label = [line.slice(0, head.at), line.slice(0, head.at).trim()]; isPart = true; }
  }
  // "Re min   Sol": one chord in two words, of the same width.
  const body = (label ? ' '.repeat(label[0].length) + line.slice(label[0].length) : line)
    .replace(/(?<![\p{L}\d#])((?:do|re|mi|fa|sol|la|si|[A-H])[#b]?) (min|maj)(?:or)?(?!\p{L})/giu, (all, root, kind) => (root + (/^min/i.test(kind) ? 'm' : '')).padEnd(all.length));
  const chords = [];
  let repeat = 1;
  for (const m of body.matchAll(/[^\s|]+/g)) {
    if (BETWEEN.test(m[0])) continue;
    const times = m[0].match(/^\/?\(?(?:[x×](\d{1,2})|(\d{1,2})[x×]|bis)\)?$/i);
    if (times) { repeat = +(times[1] ?? times[2] ?? 2); continue; }
    // "Fa    7": the seventh of the chord before it, played later.
    if (/^(?:7|4|6|9)$/.test(m[0]) && chords.length) { chords.push({ sym: chords.at(-1).sym.match(/^[A-H][#b]?m?/)[0] + m[0], pos: m.index, raw: m[0] }); continue; }
    // "C /B Am": the bass goes on alone under the chord before it.
    if (/^\/[A-H][#b]?$/.test(m[0]) && chords.length && !options.slashIsBetween) { chords.push({ sym: chords.at(-1).sym.split('/')[0] + m[0], pos: m.index, raw: m[0] }); continue; }
    // "D-A-E": three chords, one token. "D(D7)": two.
    let at = m.index;
    for (const part of m[0].split(/(?<=[A-Ha-h0-9mM#b)])[-–](?=[A-Ha-h])|,|(?<=[\w#])(?=\([A-H])/)) {
      const from = body.indexOf(part, at), sym = part && chord(bare(part), options);
      if (!part) continue;
      if (!sym) return null;
      chords.push({ sym, pos: from, raw: part });
      at = from + part.length;
    }
  }
  // "Amin" is what a Romanian song ends with, and A minor nowhere.
  if (!chords.length || chords.every(c => /^\W*amin\W*$/i.test(c.raw))) return null;
  // "La la la": sung.
  if (chords.length > 1 && chords.every(c => /^la$/i.test(c.raw))) return null;
  const looksLikeWords = chords.every(c => /^(?:[a-h]m?|[AE]|Am|La|Mi|Re|Si|la|mi|re|si|do|sol|fa)$/.test(c.raw));
  if (chords.length < 2 && looksLikeWords && !(next.trim() && !chordTokensOnly(next) && (line.length - line.trimStart().length > 0 || line.trim().length < 4))) return null;
  // "La mi" as a line of lyrics: solfège words in lower-case prose.
  if (isPart && chords.length < 2) return null;
  return { chords: chords.map(({ sym, pos }) => ({ sym, pos })), label: label ? label[1] : '', isPart, repeat };
}

/** Without what stands around it. The brackets of "Bm7(b5)" are its own. */
function bare(part) {
  const text = part.replace(/^[(:>+/]+|[,:.*]+$|(?<=\w)\/+$/g, '');
  return text.includes('(') ? text : text.replace(/[),:.*]+$/, '');
}

const chordTokensOnly = line => line.trim().split(/\s+/).every(token => chord(token));

/** Columns, with tabs opened up: the site prints both lines with the same stops. */
export const untabbed = line => {
  let out = '';
  for (const c of line) out += c === '\t' ? ' '.repeat(8 - (out.length % 8)) : c;
  return out;
};

/** A chart → lines {text, chords}: the chords over the words they stand above. */
export function chart(text) {
  const raw = textLines(text).map(l => untabbed(l.text)), out = [];
  // "E /Am": the slash of this chart is no bass, which has no minor.
  const slashIsBetween = raw.some((line, i) => /(?:^|\s)\/[A-H][#b]?m/.test(line) && chordLine(line, raw[i + 1] ?? '', { slashIsBetween: true }));
  const options = { slashIsBetween, lowerIsMinor: raw.some((line, i) => chordLine(line, raw[i + 1] ?? '') && /(?:^|\s)(?:Do|Re|Mi|Fa|Sol|La|Si)(?![a-zăâîșț])/.test(line)) };
  for (let i = 0; i < raw.length; i++) {
    const found = raw[i].trim() ? chordLine(raw[i], raw[i + 1] ?? '', options) : null;
    if (!found) { out.push({ text: raw[i] }); continue; }
    if (found.isPart) out.push({ text: '' }, { text: found.label });
    else if (found.label) out.push({ text: '' }, { text: `${found.label.replace(/^inter$/i, 'Interludiu')}${found.repeat > 1 ? ` x${found.repeat}` : ''}:` });
    const next = raw[i + 1] ?? '', isAlone = found.label && !found.isPart;
    // "R: Un rând" has its words behind the heading, and the chords stand above them.
    const head = heading(next), isOverWords = next.trim() && !chordLine(next, raw[i + 2] ?? '') && !isAlone && !(head?.kind && !head.rest);
    if (isOverWords) { out.push({ text: next, chords: found.chords }); i++; }
    else {
      // "2x Em G D A", played and not sung: written out.
      const times = isAlone ? 1 : Math.min(found.repeat, 8);
      out.push({ text: '', chords: Array.from({ length: times }, () => found.chords).flat().map((c, k) => ({ ...c, pos: k })) });
    }
    if (isAlone) out.push({ text: '' });
  }
  return out;
}

const NOTE = /(do|re|mi|fa|sol|la|si|[A-H])\s?(#|b|diez|bemol|is|es)?\s?(major|minor|M(?![a-z])|m(?![a-z]))?/i;

/** "Eb", "Mi minor", "Fa M", "Si major" → "Eb", "Em", "F", "B". */
export function key(text) {
  const m = String(text ?? '').trim().match(new RegExp(`^${NOTE.source}`, 'i'));
  if (!m) return '';
  const root = SOLFEGE[m[1].toLowerCase()] ?? m[1].toUpperCase();
  const sign = m[2] ? (/^(#|diez|is)$/i.test(m[2]) ? '#' : 'b') : '';
  return root + sign + (m[3] && (m[3] === 'm' || /^min/i.test(m[3])) ? 'm' : '');
}

/** The key a chart is most likely in: the one that most of its chords belong to. */
export function likelyKey(chords) {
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
