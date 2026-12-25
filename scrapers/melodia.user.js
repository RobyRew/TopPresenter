// ==UserScript==
// @name         melodia.ro → TopPresenter
// @namespace    toppresenter.melodia
// @version      3.0.0
// @description  Saves the songs of melodia.ro that you open, with their chords, and shows which ones you do not have yet.
// @match        https://melodia.ro/*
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

const WINDOWS = '€\u0081‚ƒ„…†‡ˆ‰Š‹Œ\u008dŽ\u008f\u0090‘’“”•–—˜™š›œ\u009džŸ';
const byteOf = c => { const at = WINDOWS.indexOf(c); return at < 0 ? c.codePointAt(0) : 0x80 + at; };
/** What such text comes out as when it was right: anything else is left as it stands. */
const EXPECTED = /^[\u00a0-\u00ff\u0102\u0103\u0150\u0151\u0152\u0153\u015e\u015f\u0160\u0161\u0162\u0163\u0170\u0171\u0218-\u021b\u2013\u2014\u2018-\u201e\u2022\u2026€ƒ†‡ˆ‰‹›˜™žŽŸ]$/;

/** "Â©", "â€œ": characters that were saved as UTF-8 and read as Windows-1252, once or several times. */
function reread(text) {
  if (!/[\u00c2-\u00c5\u00c8\u00e2]/.test(text)) return text;
  // "Ă‚Â©": in between it was taken for Windows-1250, where Ă has the place of Ã.
  const again = text.replace(/Ă‚(?=Â)/g, 'Â').replace(/[\u00c2-\u00c5\u00c8]([\u0080-\u00bf]|[€‚ƒ„…†‡ˆ‰Š‹ŒŽ‘’“”•–—˜™š›œžŸ])|\u00e2(?:[\u0080-\u00bf]|[€‚ƒ„…†‡ˆ‰Š‹ŒŽ‘’“”•–—˜™š›œžŸ]){2}/g, part => {
    const [lead, ...rest] = [...part].map(byteOf);
    if (rest.some(byte => byte < 0x80 || byte > 0xbf)) return part;
    const code = rest.reduce((n, byte) => n << 6 | (byte & 0x3f), lead & (rest.length > 1 ? 0x0f : 0x1f)), made = String.fromCodePoint(code);
    return EXPECTED.test(made) ? made : part;
  });
  return again === text ? text : reread(again);
}

const CEDILLA = { Ş: 'Ș', ş: 'ș', Ţ: 'Ț', ţ: 'ț' };
/**
 * Letters as they are written today, in any language. A letter and its mark are
 * one character. ş and ţ are what Romanian had while computers had no ș and ț;
 * no language of these sites is written with them. What cannot be seen (a
 * hyphen for the end of a line, a space of no width) goes: "de­spre" is not
 * found by looking for "despre".
 */
const letters = text => reread(String(text ?? ''))
  .replace(/[\u0080-\u009f]/g, c => (/[\u0080-\u009f]/.test(WINDOWS[c.charCodeAt(0) - 0x80]) ? '' : WINDOWS[c.charCodeAt(0) - 0x80]))
  // What is left of "â€œ" where the first of its three was lost.
  .replace(/€([œ™“])/g, (_, c) => ({ œ: '“', '™': '’', '“': '–' })[c])
  .replace(/[A-Za-z][\u0300-\u036f]+/g, part => part.normalize('NFC'))
  // "Şapte\ufffd": in every Bible and song that has one after a word it was an ellipsis.
  .replace(/(?<!\p{L}(?=\ufffd\p{L}))\ufffd/gu, '…')
  .replace(/[\u00ad\u200b\u2060\ufeff]/g, '').replace(/\u2011/g, '-').replace(/\u2215/g, '/').replace(/[\u02bb-\u02bd\u1fef]/g, "'")
  // "glori?ed", "over?ows": two letters printed as one, which were lost.
  .replace(/(?<=\b(?:glori|satis|magni|sancti|cruci|puri|justi))\?(?=e[ds]|er)/gi, 'fi').replace(/(?<=\bover)\?(?=ow)/gi, 'fl').replace(/(?<=\ba)\?(?=ect)/gi, 'ff')
  .replace(/[ŞşŢţ]/g, c => CEDILLA[c]);

/** One line of text out of a piece of HTML. */
const plain = html => letters(entities(String(html ?? '').replace(/<[^>]+>/g, ' '))).replace(/[\s\u00a0]+/g, ' ').trim();

/** Letters of other alphabets and code pages that stand for Romanian ones. */
const MISTAKEN = {
  ã: 'ă', Ã: 'Ă', ǎ: 'ă', Ǎ: 'Ă', '\u04d1': 'ă', '\u04d0': 'Ă', ȃ: 'â', Ȃ: 'Â', ȋ: 'î', Ȋ: 'Î', ī: 'î', Ī: 'Î', ï: 'i', Ï: 'I',
  ā: 'ă', Ā: 'Ă', ắ: 'ă', Ắ: 'Ă', ĩ: 'î', Ĩ: 'Î', ạ: 'a',
  ṭ: 'ț', Ṭ: 'Ț', ṣ: 'ș', Ṣ: 'Ș', þ: 'ț', Þ: 'Ț', º: 'ș', ª: 'Ș', '´': "'", '′': "'", '`': "'",
};
const MISTAKES = new RegExp(`[${Object.keys(MISTAKEN).filter(c => !'ºª'.includes(c)).join('')}]`, 'g');
/** "meu" and "teu" are Romanian as well, and so is "mã" for who had no ă. */
const isPortuguese = text => /ão|õe|ães?(?!\p{L})/iu.test(text) || (/\p{L}ãs?(?!\p{L})/iu.test(text) && /(?<!\p{L})(?:é|você|que|uma|com)(?!\p{L})/iu.test(text));

/**
 * A Romanian text in its own letters. `within`: the whole it is from, for a
 * title alone does not tell its language; '' when it is known to be Romanian. Not for the notes of a Bible, where
 * ṭ and ī are Hebrew letters. `isBible`: "à" stays, which old editions write for a stressed a ("erà", "aveà").
 */
function romanian(text, within = text, isBible = false) {
  const today = letters(text);
  if (within && !isRomanian(within)) return today;
  return today.replace(/[\u200e\u200f]|¬(?=-)|(?<=-)¬/g, '').replace(/(?<=\p{L})¬(?=\p{L})/gu, '-')
    // "§i" is Și where one code page had § in the place of Ş.
    .replace(/(?<!\p{L})§(?=i(?!\p{L}))/gu, 'Ș')
    // "ve?nic", "via?a": the letter was lost before the page was written. Never in an address.
    .replace(/(?<![\w./=&-])(\p{L}+)\?(?=([tnaeiuăâ]|î\p{L})\p{L}*(?![\w/=&]))/gu, (_, before, after) => before + ('tn'.includes(after) || /gre$/i.test(before) ? 'ș' : 'ț'))
    // "ºi", "paºi", and not the 3ª of a rank or the "nº 5" of a number.
    .replace(/(?<![\d\p{P}])[ºª](?=\p{L})|(?<=\p{L})º(?![\s.]*\d)/gu, c => MISTAKEN[c])
    // "milä", "urmeazà", "så", and "sfånt"; "blând‚ și"; "altădať" is an apostrophe that sat too close.
    .replace(isBible ? /(?<=\p{L})[äå](?!\p{L})/gu : /(?<=\p{L})[äàå](?!\p{L})/gu, 'ă').replace(/(?<=\p{L})å(?=\p{L})/gu, 'â').replace(/(?<=\p{L})‚(?=\s|$)/gu, ',')
    .replace(/ť(?!\p{L})/gu, "t'").replace(/ť/g, 'ț').replace(MISTAKES, c => MISTAKEN[c]);
}

/**
 * Romanian, or too short to tell; and no other language that is known here. A
 * longer text whose language is not clear has to have a letter only Romanian
 * has: "bontà" is Italian and "så" Swedish.
 */
const isRomanian = text => {
  if (isPortuguese(String(text))) return false;
  const code = language(String(text).replace(/[ãõÃÕ]/g, 'a'));
  return code === 'ro' || (code === '' && (words(text).split(' ').length < 8 || /[șțşţăŞŢȘȚĂ]/.test(text)));
};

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
  ro: 'si sa in cu pe la ce nu ca din mai tu te eu ne lui este domnul sfant isus esti meu mea numai pentru cand toate slava am ai iar dar sunt spre prin fara dupa inima viata cine unde cum tau tai cel azi voi vom isuse doamne tine mine lumea cerul iubire har crucea',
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
return { entities, letters, plain, romanian, isRomanian, fold, words, spelledAsIn, language };
})();

modules['lib/song-text.mjs'] = (() => {
// The lyrics of a song as a site has them → sections and the order they are
// sung in. The same rules as SongOutline.swift in the app: a heading is a whole
// word and what may follow it, a stanza that comes back is one section, no two
// sections have one id, and a chorus written once is sung after every verse.
// What a site leaves unmarked is only guessed here (nameChoruses): the app takes
// a file as it is.

const { fold, words } = modules['lib/text.mjs'];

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
function heading(line) {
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
function chartHeading(line, { isSure = false } = {}) {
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
function repeats(lines) {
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
function nameChoruses(units, title = '') {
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
function orderLine(lines) {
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
function credits(lines) {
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
function withoutPageMarks(lines) {
  const mark = line => line.text.match(/^\s*(\d{1,2})\s*\/\s*(\d{1,2})\s*$/), marks = lines.map(mark).filter(Boolean);
  const isCount = marks.length > 1 && marks.every((m, i) => m[2] === marks[0][2] && +m[1] <= +m[2] && (!i || +m[1] > +marks[i - 1][1]));
  return isCount ? lines.map(line => (mark(line) ? { text: '' } : line)) : lines;
}

/**
 * The title written over the words, in a paragraph of its own: it was sung as a
 * first verse. Only where the words go on with it again; a line of its own that
 * comes nowhere else may be one that is sung.
 */
function withoutTitle(units, title) {
  const [first, second] = units, line = first?.lines[0]?.text ?? '';
  if (!second || first.lines.length !== 1 || first.kind || first.number !== null || first.lines[0].chords?.length) return units;
  const bare = words(line.replace(/\s*\([^)]*\)\s*$/, '')), wanted = words(title);
  if (!bare || (words(line) !== wanted && bare !== wanted)) return units;
  return `${words(second.lines.map(l => l.text).join(' '))} `.startsWith(`${bare} `) ? units.slice(1) : units;
}

/** Text with one line per line → lines, for sites that have no chords. */
const textLines = text => String(text ?? '').replace(/\r\r\n/g, '\n\n').replace(/\r\n?|[\v\u2028]/g, '\n').replace(/\u00a0/g, ' ')
  .split('\n').map(text => ({ text: text.replace(/\s+$/, '') }));
return { heading, chartHeading, repeats, trimmed, stanzas, nameChoruses, outline, orderLine, credits, withoutPageMarks, withoutTitle, textLines };
})();

modules['lib/chords.mjs'] = (() => {
// Chord charts written as text: a line of chords above its line of lyrics.

const { heading, textLines } = modules['lib/song-text.mjs'];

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
function chord(token, { lowerIsMinor = false } = {}) {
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
function bars(text) {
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
function chordLine(line, next = '', options = {}) {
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
const untabbed = line => {
  let out = '';
  for (const c of line) out += c === '\t' ? ' '.repeat(8 - (out.length % 8)) : c;
  return out;
};

/** A chart → lines {text, chords}: the chords over the words they stand above. */
function chart(text) {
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
return { chord, bars, chordLine, untabbed, chart, key, likelyKey };
})();

modules['lib/html.mjs'] = (() => {
// Elements of a page by their class or attributes, in Node and in a browser
// alike. Attributes are read one by one: a pattern of the whole tag stopped
// finding every section of a site the day it added one more attribute.

const VOID = new Set(['br', 'img', 'input', 'meta', 'link', 'hr', 'source', 'wbr']);

const attributes = text => Object.fromEntries([...String(text).matchAll(/([a-z_:][\w:.-]*)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+)))?/gi)]
  .map(m => [m[1].toLowerCase(), m[2] ?? m[3] ?? m[4] ?? '']));

/** Every element that `test({tag, attributes, classes})` accepts → {tag, attributes, classes, inner, end}. */
function elements(html, test, from = 0) {
  const out = [], tags = /<([a-z][a-z0-9]*)\b((?:"[^"]*"|'[^']*'|[^'">])*)>/gi;
  tags.lastIndex = from;
  for (let m; (m = tags.exec(html));) {
    const tag = m[1].toLowerCase(), found = attributes(m[2]);
    const element = { tag, attributes: found, classes: new Set((found.class ?? '').split(/\s+/).filter(Boolean)), start: m.index };
    if (!test(element)) continue;
    const start = m.index + m[0].length;
    if (VOID.has(tag)) { out.push({ ...element, inner: '', end: start }); continue; }
    const same = new RegExp(`<(/?)${tag}\\b[^>]*>`, 'gi');
    same.lastIndex = start;
    let depth = 1, end = html.length;
    for (let s; depth && (s = same.exec(html));) { depth += s[1] ? -1 : 1; if (!depth) end = s.index; }
    out.push({ ...element, inner: html.slice(start, end), end });
  }
  return out;
}

const byClass = (html, name, from) => elements(html, e => e.classes.has(name), from);

/** Without scripts, styles and comments: a script may hold the markup of a page that is still being put together. */
const withoutCode = html => html.replace(/<!--[\s\S]*?-->|<(script|style)\b(?![^>]*(?:json|song-data))[^>]*>[\s\S]*?<\/\1\s*>/gi, '');

/** The data a page carries for search engines, by its @type. */
function linkedData(html) {
  const out = {};
  for (const m of html.matchAll(/<script[^>]*type="application\/ld\+json"[^>]*>([\s\S]*?)<\/script>/gi)) {
    try { for (const item of [JSON.parse(m[1])].flat()) out[item['@type']] ??= item; } catch { /* not ours to repair */ }
  }
  return out;
}
return { attributes, elements, byClass, withoutCode, linkedData };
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
  // Two spaces where one was meant. Above chords they are room for these.
  const single = line => (line.chords?.length || !/ {2}/.test(line.text) ? line : { ...line, text: line.text.trim().replace(/ {2,}/g, ' ') });
  document.versions = [{ name: '', ...compact(version), ...(isPlain ? {} : { arrangement }), sections: sections.map(s => ({ ...s, lines: s.lines.map(single) })) }];
  return {
    schemaVersion: '1.0.0', format: 'TopPresenter Song',
    exportInfo: { source, exportDate: new Date().toISOString(), exporterVersion: VERSION },
    song: document,
  };
}
return { VERSION, compact, songDocument };
})();

modules['sites/melodia.mjs'] = (() => {
// melodia.ro: lyrics and chords, for people who have an account there.
//
// The site asks for a sign-in to read a song and turns programs away; this is
// for its userscript, which runs in the browser of a person who is signed in.
//
// "Anatomia Evangheliei" is left out: a visitor is shown the same example text
// on every song. So are the capo tables, which the site works out from the key.

const { chord, key: readKey } = modules['lib/chords.mjs'];
const { elements, linkedData, withoutCode } = modules['lib/html.mjs'];
const { credits, heading, outline, stanzas } = modules['lib/song-text.mjs'];
const { entities, isRomanian, language, letters, plain, romanian } = modules['lib/text.mjs'];
const { songDocument } = modules['lib/tpsong.mjs'];

const HOST = 'https://melodia.ro';

/** One section's markup → lines, a chord at the letter it is written before. */
function lines(inner, fix) {
  return inner.split(/<br\s*\/?>/i).map(raw => {
    let text = '', at = 0;
    const chords = [];
    for (const { start, inner: name, end } of elements(raw, e => e.classes.has('chord'))) {
      text += entities(raw.slice(at, start).replace(/<[^>]+>/g, ''));
      const sym = plain(name);
      if (sym) chords.push({ sym: chord(sym) ?? sym, pos: text.length });
      at = raw.indexOf('>', end) + 1;
    }
    text = fix(text + entities(raw.slice(at).replace(/<[^>]+>/g, ''))).replace(/[\n\t\u00a0]/g, ' ').trimEnd();
    return { text, ...(chords.length && { chords }) };
  });
}

/** Every time a section is sung is written out, and all of it twice: once for the view without chords. */
function units(html, fix = letters) {
  const byKey = new Map();
  for (const element of elements(html, e => e.attributes['data-section-key'] !== undefined)) {
    const key = element.attributes['data-section-key'], read = lines(element.inner, fix).filter(l => l.text.trim() || l.chords);
    const before = byKey.get(key);
    if (!read.length || (before && (before.some(l => l.chords) || !read.some(l => l.chords)))) continue;
    byKey.set(key, read);
  }
  // Its keys count every time a section comes ("chorus-3"), so the number is not the section's.
  return [...byKey].flatMap(([key, read]) => stanzas([{ text: `${key.replace(/-\d+$/, '')}:` }]).map(unit => ({ ...unit, label: '', lines: read })));
}

/** "[Chorus]", "Strofa 2", "[C4]" typed as a line of a section → the section it names. */
function byHeadings(unit) {
  const out = [{ ...unit, lines: [] }];
  for (const line of unit.lines) {
    const text = line.text.trim(), head = line.chords?.length || /^\(?\p{L}\.?\)?$/u.test(text) ? null : heading(text);
    if (head?.kind && !head.rest) out.push({ kind: head.kind, number: head.number, part: head.part, repeat: head.repeat, label: '', lines: [] });
    else out.at(-1).lines.push(line);
  }
  if (out.length > 1 && !out[0].lines.length) { out.shift(); out[0].repeat = Math.max(out[0].repeat, unit.repeat ?? 1); }
  return out;
}

/** Links and names of authors typed under the last verse → out of what is sung. */
function sungUnits(units) {
  const about = [];
  const kept = units.flatMap(byHeadings).map(unit => {
    const said = credits(unit.lines);
    about.push(...said.about);
    return { ...unit, lines: said.lines };
  }).filter(unit => unit.lines.some(l => l.text.trim() || l.chords));
  return { units: kept, about };
}

const answer = (faq, about) => plain(faq?.mainEntity?.find(q => q.name?.toLowerCase().includes(about))?.acceptedAnswer?.text ?? '');

function page(slug, whole) {
  const html = withoutCode(whole);
  // The song as a whole tells its language, not one line of it.
  const fix = isRomanian(units(html).flatMap(unit => unit.lines).map(l => l.text).join('\n')) ? text => romanian(text, '') : letters;
  const sung = sungUnits(units(html, fix)), shape = outline(sung.units, { isSung: true });
  if (!shape.sections.some(s => s.lines.some(l => l.text))) return null;
  const data = linkedData(html), song = data.MusicComposition ?? {}, faq = data.FAQPage, own = elements(html, e => e.attributes['data-song-id'] !== undefined)[0]?.attributes ?? {};
  const dataset = name => elements(html, e => e.attributes[name] !== undefined)[0]?.attributes[name] ?? '';
  const who = answer(faq, 'cine a scris'), title = fix(entities(song.name || own['data-song-title'] || slug.replace(/-/g, ' '))).trim();
  const music = who.match(/Muzica:\s*([^.]+)/i)?.[1]?.trim() ?? plain(song.composer?.name ?? ''), words = who.match(/Versuri:\s*([^.]+)/i)?.[1]?.trim() ?? '';
  const text = shape.sections.flatMap(s => s.lines).map(l => l.text).join('\n'), spoken = language(text) || (typeof song.inLanguage === 'string' ? song.inLanguage.slice(0, 2) : '');
  const inside = title.match(/\(([^()]*\p{L}\s+\p{L}[^()]*)\)\s*$/u)?.[1] ?? '';
  let mobile = {};
  try { mobile = JSON.parse(html.match(/<script[^>]*id="mobile-song-data"[^>]*>([\s\S]*?)<\/script>/i)?.[1] ?? '{}'); } catch { /* without it */ }
  const themes = [...new Set([...html.matchAll(/\/cantari\?t=([^"'&]+)/gi)].map(m => romanian(entities(decodeURIComponent(m[1].replace(/\+/g, ' ')))).trim()).filter(Boolean))];
  const beats = dataset('data-beats'), url = `${HOST}/cantari/${slug}`;
  return songDocument({
    source: 'melodia.ro', outline: shape,
    song: {
      title, titles: inside ? [inside] : [], language: spoken, authorMusic: fix(music), authorWords: fix(words), themes,
      author: fix([...new Set([music, words].filter(Boolean))].join(', ')), copyright: plain(html.match(/<span>\s*(All rights reserved[\s\S]*?)<\/span>/i)?.[1] ?? ''),
      notes: sung.about.join('\n'),
    },
    version: {
      language: spoken, key: readKey(typeof mobile.key === 'string' && mobile.key ? mobile.key : song.musicalKey ?? ''), tempo: dataset('data-bpm'),
      timeSignature: beats ? `${beats}/4` : '', source: url,
    },
    extra: {
      key: 'melodia',
      fields: { id: own['data-song-id'], slug, url, published: song.datePublished, year: +(answer(faq, 'compus').match(/\b(1\d{3}|20\d{2})\b/)?.[1] ?? 0) || null, songMap: mobile.songMap?.filter?.(Boolean) },
    },
  });
}

const site = {
  name: 'melodia.ro', folder: 'Songs/melodia.ro', delay: 1500, options: {},
  id: document => document.song?._extensions?.melodia?.slug ?? null,
  async *list(client) {
    const xml = await client.text(`${HOST}/sitemap.xml`, { isList: true });
    const slugs = new Set([...(xml ?? '').matchAll(/<loc>\s*https?:\/\/melodia\.ro\/cantari\/([^<>?/]+?)\s*<\/loc>/gi)].map(m => entities(m[1])));
    yield { total: slugs.size, of: 'songs' };
    for (const slug of slugs) yield { key: slug, of: 'songs' };
  },
  one: key => ({ key, of: 'songs' }),
  // Only the song a person has open: the site does not want to be read whole.
  matches: ['https://melodia.ro/*'], isWhole: false,
  at(url) {
    const slug = url.pathname.match(/^\/cantari\/([^/]+)\/?$/)?.[1];
    return slug ? this.one(decodeURIComponent(slug)) : null;
  },
  async read(client, item) {
    const html = await client.text(`${HOST}/cantari/${item.key}`);
    return html && this.made(item, html);
  },
  /** From the page as it is, asked for or open in a browser. */
  made({ key: slug }, html) {
    const document = page(slug, html);
    return document ? { document, folder: '', name: document.song.title } : null;
  },
};
return { default: site, units, sungUnits, page };
})();

modules['userscript/disk.mjs'] = (() => {
// Where a userscript writes: a folder the person picks (Chrome and Edge), or
// one ZIP that is downloaded at the end (everywhere).

class PickedFolder {
  /** `within`: the only folders of it that are read. */
  constructor(handle, within = null) { Object.assign(this, { handle, within }); }

  async *files() {
    if (!this.within) { yield* this.#files(this.handle, ''); return; }
    for (const part of this.within) yield* this.#files(await this.#folder([part], true), `${part}/`);
  }

  async *#files(folder, prefix) {
    for await (const [name, entry] of folder.entries()) {
      if (entry.kind === 'directory') yield* this.#files(entry, `${prefix}${name}/`);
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

  /** What a file says, or null where there is none. */
  async text(path) {
    const parts = path.split('/'), name = parts.pop();
    try { return await (await (await (await this.#folder(parts, false)).getFileHandle(name)).getFile()).text(); } catch (error) {
      if (['NotFoundError', 'TypeMismatchError'].includes(error.name)) return null;
      throw error;
    }
  }

  async move(from, to) {
    const parts = from.split('/'), name = parts.pop(), folder = await this.#folder(parts, false), key = path => path.normalize('NFC').toLowerCase();
    // "domnul" to "Domnul" is the same file on most disks: written under its new
    // name and then taken away under the old one, it would be gone.
    const isSame = key(from) === key(to), between = `${to}.part`, data = await (await folder.getFileHandle(name)).getFile();
    await this.write(isSame ? between : to, await data.arrayBuffer());
    await folder.removeEntry(name);
    if (!isSame) return;
    const written = to.split('/'), last = written.pop(), target = await this.#folder(written, true);
    await this.write(to, await (await (await target.getFileHandle(`${last}.part`)).getFile()).arrayBuffer());
    await target.removeEntry(`${last}.part`);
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

modules['userscript/look.mjs'] = (() => {
// What the panels of the userscripts look like, and how they are put on a page.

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

/** An element with its properties and what is in it. */
const make = (tag, props = {}, ...children) => { const e = Object.assign(document.createElement(tag), props); e.append(...children); return e; };

/** In the language of the browser: Romanian or English. */
const inLanguage = texts => (/^ro/i.test(navigator.language) ? texts.ro : texts.en);
return { STYLE, make, inLanguage };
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

/** How many different lines of words a song has. A page may show only the beginning of one. */
function lineCount(document) {
  const lines = (document.song?.versions ?? []).flatMap(v => v.sections ?? []).flatMap(s => s.lines ?? []);
  return new Set(lines.map(line => plainKey(line.text ?? '')).filter(Boolean)).size;
}
const chordCount = document => (document.song?.versions ?? []).flatMap(v => v.sections ?? []).flatMap(s => s.lines ?? []).reduce((n, line) => n + (line.chords?.length ?? 0), 0);
/** Verses were added that the site's own PowerPoint file has and its page does not. */
const isCompleted = document => Object.values(document.song?._extensions ?? {}).some(site => site?.addedFromPowerPoint?.length > 0);
const plainKey = text => text.normalize('NFD').replace(/[^\p{L}]+/gu, '').toLowerCase();

class Library {
  /** `id`: reads the site's id out of a document. */
  constructor(disk, id) { Object.assign(this, { disk, id, known: new Map(), taken: new Set(), written: 0, updated: 0, same: 0 }); }

  async open() {
    for await (const { path, text } of this.disk.files()) {
      if (!/\.(?:tpsong|tpbible)$/i.test(path)) continue;
      this.taken.add(this.#key(path));
      try {
        const document = JSON.parse(await text()), id = this.id(document);
        if (id) this.known.set(String(id), await this.#entry(path, document));
      } catch { /* not one of ours */ }
    }
    return this;
  }

  /** As `open` left it another time. */
  with(known) {
    this.known = new Map(known);
    this.isRemembered = true;
    for (const { path } of this.known.values()) this.taken.add(this.#key(path));
    return this;
  }

  /** "written", "updated" or "same". Files are never deleted here. */
  async save(id, document, folder, name) {
    const [base, extension] = await this.meet(id, document, folder, name);
    const before = this.known.get(String(id)), entry = await this.#entry('', document), { hash, version } = entry;
    const wanted = this.#free(base, extension, id, before?.path), isSame = before?.hash === hash && before.path === wanted;
    if (isSame && before.version === version) { this.same += 1; return 'same'; }
    // It has the verses of its PowerPoint file, which the page leaves out.
    if (before?.isCompleted && entry.lines <= before.lines) { this.same += 1; return 'same'; }
    if (before && before.path !== wanted) { await this.disk.move(before.path, wanted); this.taken.delete(this.#key(before.path)); }
    await this.disk.write(wanted, JSON.stringify(document, null, 2));
    this.taken.add(this.#key(wanted));
    this.known.set(String(id), { ...entry, path: wanted });
    // Written all the same: --renew goes by the version in the file.
    if (isSame) { this.same += 1; return 'same'; }
    if (before) { this.updated += 1; return 'updated'; }
    this.written += 1;
    return 'written';
  }

  async #entry(path, document) {
    return { path, hash: await content(document), version: document.exportInfo?.exporterVersion ?? '', lines: lineCount(document), chords: chordCount(document), isCompleted: isCompleted(document) };
  }

  /**
   * A browser remembers what it saved, and the folder may hold more: put there
   * by the command, or by another browser. The files in the way are looked at
   * before one is written: the song itself, or another one whose name it has.
   */
  async meet(id, document, folder, name) {
    const base = [...folder.split('/').filter(Boolean), name].map(fileName).join('/'), extension = document.format === 'TopPresenter Bible' ? '.tpbible' : '.tpsong';
    // Taken out of the folder since: it is written again.
    const own = this.known.get(String(id));
    if (this.isRemembered && own && this.disk.text && await this.disk.text(own.path) === null) { this.known.delete(String(id)); this.taken.delete(this.#key(own.path)); }
    for (const path of this.disk.text ? [base + extension, `${base} (${id})${extension}`] : []) {
      if (this.taken.has(this.#key(path))) continue;
      const text = await this.disk.text(path);
      if (text === null) continue;
      this.taken.add(this.#key(path));
      try {
        const document = JSON.parse(text);
        if (String(this.id(document)) === String(id) && !this.known.has(String(id))) this.known.set(String(id), await this.#entry(path, document));
      } catch { /* not one of ours, and not to be written over */ }
    }
    return [base, extension];
  }

  // The usual macOS volume does not tell "Domnul" from "domnul".
  #key(path) { return path.normalize('NFC').toLowerCase(); }

  #free(base, extension, id, own) {
    // Its own name may be on the disk with its accents written apart: the same file all the same.
    const isFree = path => (own !== undefined && this.#key(path) === this.#key(own)) || !this.taken.has(this.#key(path));
    return isFree(base + extension) ? base + extension : `${base} (${id})${extension}`;
  }
}

const fileName = name => String(name).replace(/[/\\:?%*|"<>\u0000-\u001f]+/g, '-').replace(/\s+/g, ' ').replace(/^\.+/, '').trim().slice(0, 120) || 'x';
return { lineCount, chordCount, Library, fileName };
})();

modules['userscript/visits.mjs'] = (() => {
// For a site that wants people and no programs: a song is saved when a person
// opens it. It is read from the page as it stands in the browser, and the site
// is asked for nothing: no list, no second request, no page that turns itself.
//
// What is in the folder is remembered by the browser, so a page with a list can
// show which songs of it are new without reading 27 000 files again.

const { chordCount, Library, lineCount } = modules['lib/library.mjs'];

const wait = request => new Promise((done, fail) => { request.onsuccess = () => done(request.result); request.onerror = () => fail(request.error); });

/** `known`: a song each, by its id on the site. `kept`: the folder, and what comes next. */
class Memory {
  async #store(name, mode) {
    this.base ??= (() => {
      const request = indexedDB.open('toppresenter', 1);
      request.onupgradeneeded = () => { request.result.createObjectStore('known'); request.result.createObjectStore('kept'); };
      return wait(request);
    })();
    return (await this.base).transaction(name, mode).objectStore(name);
  }
  async get(key) { return wait((await this.#store('kept', 'readonly')).get(key)); }
  async set(key, value) { await wait((await this.#store('kept', 'readwrite')).put(value, key)); }
  async known() {
    const store = await this.#store('known', 'readonly'), [keys, values] = await Promise.all([wait(store.getAllKeys()), wait(store.getAll())]);
    return new Map(keys.map((key, i) => [key, values[i]]));
  }
  async learn(entries, { isAll = false } = {}) {
    const store = await this.#store('known', 'readwrite');
    if (isAll) store.clear();
    for (const [id, entry] of entries) store.put(entry, id);
    await new Promise((done, fail) => { store.transaction.oncomplete = done; store.transaction.onerror = () => fail(store.transaction.error); });
  }
}

class Visits {
  /** `disk(folder)`: writes into it; with null, gives the file to the browser to save. */
  constructor(site, { memory = new Memory(), disk, locks = globalThis.navigator?.locks, now = Date.now } = {}) {
    Object.assign(this, { site, memory, disk, locks, now, folder: null, known: new Map(), next: [] });
  }

  async open() {
    this.folder = await this.memory.get('folder') ?? null;
    this.next = await this.memory.get('next') ?? [];
    this.known = await this.memory.known();
    return this;
  }

  /** The folder may be written to without asking again. A browser that forgot it wants a click first. */
  async isReady() { return !this.folder?.queryPermission || await this.folder.queryPermission({ mode: 'readwrite' }) === 'granted'; }
  async allow() { return this.folder.requestPermission({ mode: 'readwrite' }).then(answer => answer === 'granted'); }

  /** Learns which songs are in a folder. `files` has the shape of `disk.files()`. */
  async learn(disk, folder = null) {
    const library = await new Library(disk, this.site.id).open();
    await this.memory.learn(library.known, { isAll: true });
    if (folder) await this.memory.set('folder', folder);
    this.folder = folder ?? this.folder;
    this.known = library.known;
    await this.#queue([]);
    return library.known.size;
  }

  /**
   * The song of a page once it stands still, or null: read twice with the same
   * words, and not those of the page before. A site that changes its page in
   * place has the new address before it has the new song.
   */
  settled(item, html) {
    const { result, words, last } = this.#look(item, html);
    return words !== null && words === last && words !== this.seen.before ? result : null;
  }

  /** The song of a page a person asked for: as it stands, unless it is still the one before. */
  read(item, html) {
    const { result, words } = this.#look(item, html);
    return words !== null && words === this.seen.before && this.now() - this.seen.since < 3000 ? null : result;
  }

  #look(item, html) {
    const key = String(item.key), result = this.site.made(item, html);
    if (this.seen?.key !== key) this.seen = { key, words: null, before: this.seen?.words ?? null, since: this.now() };
    const last = this.seen.words, words = result && JSON.stringify([result.document.song.title, result.document.song.versions.map(v => v.sections)]);
    this.seen.words = words;
    return { result, words, last };
  }

  /**
   * Writes what was read → "written", "updated" or "same"; "less" when the file
   * holds clearly more of the song: a page shows a visitor who is not signed in
   * only the beginning, or the words without the chords, and that must not take
   * the place of the whole.
   */
  async save(item, result, { isSure = false } = {}) {
    const write = async () => {
      // Another tab may have saved one since.
      const library = new Library(this.disk(this.folder), this.site.id).with(await this.memory.known());
      await library.meet(item.key, result.document, result.folder, result.name);
      const before = library.known.get(String(item.key));
      if (!isSure && (lineCount(result.document) < (before?.lines ?? 0) * 0.6 || chordCount(result.document) < (before?.chords ?? 0) * 0.6)) return 'less';
      const state = await library.save(item.key, result.document, result.folder, result.name);
      await this.memory.learn([[String(item.key), library.known.get(String(item.key))]]);
      this.known = library.known;
      await this.#queue(this.next.filter(url => String(this.site.at(new URL(url))?.key) !== String(item.key)));
      return state;
    };
    const state = this.locks ? await this.locks.request('toppresenter', write) : await write();
    return { state, title: result.document.song.title };
  }

  /** What the links of a page lead to: [link, isNew] of each song, and the new ones wait their turn. */
  async look(links) {
    const found = [], fresh = [];
    for (const link of links) {
      const url = new URL(link.href), item = this.site.at(url);
      if (!item) continue;
      const isNew = !this.known.has(String(item.key));
      found.push([link, isNew]);
      if (isNew) fresh.push(url.origin + url.pathname);
    }
    const next = [...new Set([...this.next, ...fresh])];
    if (next.length !== this.next.length) await this.#queue(next);
    return found;
  }

  async #queue(next) { this.next = next; await this.memory.set('next', next); }
}
return { Memory, Visits };
})();

modules['userscript/visits-panel.mjs'] = (() => {
// The panel for a site that is read by people only (visits.mjs): it saves the
// songs a person opens, marks in a list those that are not in the folder yet,
// and has a button for the next of them. Every page is opened by a click.

const { download, PickedFolder } = modules['userscript/disk.mjs'];
const { inLanguage, make, STYLE } = modules['userscript/look.mjs'];
const { Visits } = modules['userscript/visits.mjs'];

const TEXTS = {
  en: {
    open: 'TopPresenter', this: 'Save this song', auto: 'Save every song I open', folder: 'Choose the folder…', change: 'Another folder…', have: 'Show which songs I have…', next: 'Next new song', close: 'Close',
    allow: 'Go on saving', saved: 'Saved', changed: 'Saved again, it has changed', same: 'Already in the folder', none: 'There is no song on this page.', reading: 'Reading the folder…', isNew: 'new',
    less: 'The file in the folder has more of this song than the page shows. It was kept. Are you signed in?', sure: 'The page shows less of this song than the file in the folder has. Save it over the file all the same?',
    knows: n => `${n} songs in the folder`, waiting: n => `${n} new ones waiting`, here: n => `${n} new on this page`,
    how: 'Open the songs you want: each one is saved as you open it. The script opens no page by itself, for the site turns programs away.',
    where: 'Choose the folder with the songs of this site, or an empty one.', gone: 'The browser wants to be asked again before it writes to the folder.',
  },
  ro: {
    open: 'TopPresenter', this: 'Salvează cântarea', auto: 'Salvează fiecare cântare pe care o deschid', folder: 'Alege dosarul…', change: 'Alt dosar…', have: 'Arată ce cântări am deja…', next: 'Următoarea cântare nouă', close: 'Închide',
    allow: 'Continuă salvarea', saved: 'Salvată', changed: 'Salvată din nou, s-a schimbat', same: 'Este deja în dosar', none: 'Pe pagina aceasta nu e nicio cântare.', reading: 'Citesc dosarul…', isNew: 'nouă',
    less: 'Fișierul din dosar are mai mult din cântare decât arată pagina. A rămas neschimbat. Ești autentificat?', sure: 'Pagina arată mai puțin din cântare decât are fișierul din dosar. O salvez totuși peste el?',
    knows: n => `${n} cântări în dosar`, waiting: n => `${n} noi la rând`, here: n => `${n} noi pe pagină`,
    how: 'Deschide cântările dorite: fiecare se salvează când o deschizi. Scriptul nu deschide singur nicio pagină, fiindcă site-ul respinge programele.',
    where: 'Alege dosarul cu cântările acestui site sau unul gol.', gone: 'Browserul vrea acordul tău înainte să scrie din nou în dosar.',
  },
};
const MARK = 'data-toppresenter';
const MARKS = text => `a[${MARK}=new]::after { content: "${text.isNew}"; margin-inline-start: .5em; padding: 0 .45em; border-radius: 1em; background: #0062cc; color: #fff; font: 600 11px/1.6 system-ui, sans-serif; }
a[${MARK}=here]::after { content: "✓"; margin-inline-start: .4em; color: #2a8a3e; font: 600 12px/1 system-ui, sans-serif; }`;

/** A file each, for a browser that does not let a page write into a folder. */
const downloads = {
  async *files() {},
  async write(path, data) { download([data], path.split('/').pop(), 'application/json'); },
  async move() {},
};

async function start(site) {
  const text = inLanguage(TEXTS), canPick = typeof window.showDirectoryPicker === 'function';
  const visits = await new Visits(site, { disk: folder => (folder ? new PickedFolder(folder) : downloads) }).open();
  // On from the start where there is a folder: a download for every page is not what anyone expects.
  const setting = 'toppresenter.auto', isAuto = () => (localStorage.getItem(setting) ?? (canPick ? 'yes' : 'no')) === 'yes';

  const host = make('div'), root = host.attachShadow({ mode: 'closed' });
  const say = make('p', { role: 'status' }), about = make('p'), count = make('p');
  const one = make('button', { className: 'main', textContent: text.this }), next = make('button', { textContent: text.next });
  const allow = make('button', { className: 'main', textContent: text.allow, hidden: true }), folder = make('button');
  const auto = make('input', { type: 'checkbox', checked: isAuto() }), close = make('button', { textContent: text.close });
  const files = make('input', { type: 'file', multiple: true, webkitdirectory: true, hidden: true });
  const opener = make('button', { className: 'open main', textContent: text.open });
  const panel = make('section', { hidden: true, ariaLabel: 'TopPresenter' }, make('header', {}, make('b', { textContent: `${site.name} → TopPresenter` }), close),
    about, one, make('label', {}, auto, text.auto), allow, next, folder, files, count, say);

  const here = () => site.at(new URL(location.href));
  const songLinks = () => [...document.querySelectorAll('a[href]')].filter(link => link.href.startsWith(location.origin));
  let marked = 0, saved = '';

  function show() {
    one.hidden = !here();
    folder.textContent = !canPick ? text.have : visits.folder ? text.change : text.folder;
    about.textContent = canPick && !visits.folder ? text.where : text.how;
    next.hidden = !visits.next.length;
    count.textContent = [visits.known.size ? text.knows(visits.known.size) : '', marked ? text.here(marked) : '', visits.next.length ? text.waiting(visits.next.length) : ''].filter(Boolean).join(' · ');
    opener.textContent = [saved ? `✓ ${saved}` : text.open, marked ? text.here(marked) : ''].filter(Boolean).join(' · ');
  }
  async function guarded(button, work) {
    button.disabled = true;
    try { await work(); } catch (error) { if (error.name !== 'AbortError') { say.textContent = error.message; open(); } } finally { button.disabled = false; show(); }
  }
  function open() { panel.hidden = false; opener.hidden = true; }

  async function save(item, isAsked) {
    if (!isAsked && canPick && !visits.folder) return false;
    if (!(await visits.isReady())) {
      if (!isAsked) { allow.hidden = false; say.textContent = text.gone; open(); return true; }
      if (!(await visits.allow())) return true;
      allow.hidden = true;
    }
    const html = document.documentElement.outerHTML, read = isAsked ? visits.read(item, html) : visits.settled(item, html);
    if (!read) { if (isAsked) say.textContent = text.none; return false; }
    let result = await visits.save(item, read);
    if (result.state === 'less' && isAsked && window.confirm(text.sure)) result = await visits.save(item, read, { isSure: true });
    if (result.state === 'less') { say.textContent = text.less; open(); return true; }
    say.textContent = `${{ written: text.saved, updated: text.changed, same: text.same }[result.state]}: ${result.title}`;
    saved = result.title;
    await mark();
    return true;
  }

  one.onclick = () => guarded(one, async () => {
    if (canPick && !visits.folder) await choose();
    const item = here();
    if (item) await save(item, true);
  });
  allow.onclick = () => guarded(allow, async () => { const item = here(); if (item) await save(item, true); else allow.hidden = await visits.allow(); });
  next.onclick = () => { const [url] = visits.next; if (url) location.href = url; };
  auto.onchange = () => { localStorage.setItem(setting, auto.checked ? 'yes' : 'no'); page = null; };
  const learn = async (disk, chosen) => { say.textContent = text.reading; const known = await visits.learn(disk, chosen); say.textContent = text.knows(known); await mark(); };
  async function choose() { const chosen = await window.showDirectoryPicker({ mode: 'readwrite', id: 'toppresenter' }); await learn(new PickedFolder(chosen), chosen); }
  folder.onclick = () => (canPick ? guarded(folder, choose) : files.click());
  files.onchange = () => guarded(folder, () => learn({ async *files() { for (const file of files.files) yield { path: file.webkitRelativePath.split('/').slice(1).join('/'), text: () => file.text() }; } }));

  async function mark() {
    const found = await visits.look(songLinks());
    const fresh = new Set();
    for (const [link, isNew] of found) {
      link.setAttribute(MARK, isNew ? 'new' : 'here');
      if (isNew) fresh.add(link.href);
    }
    marked = fresh.size;
    show();
  }

  // A page is looked at when it is another one, and again while it fills up: the
  // words of a song may come after the page.
  let page = null, tries = 0, links = 0, isBusy = false;
  const look = async () => {
    if (isBusy) return;
    isBusy = true;
    try {
      if (page !== location.href) { page = location.href; tries = 30; links = -1; marked = 0; saved = ''; show(); }
      const item = here();
      if (tries > 0 && item && auto.checked) { tries -= 1; if (await save(item, false)) tries = 0; }
      const now = songLinks().length;
      if (now !== links) { links = now; if (visits.folder || visits.known.size) await mark(); }
    } catch (error) { tries = 0; say.textContent = error.message; } finally { isBusy = false; }
  };

  opener.onclick = () => { open(); close.focus(); };
  close.onclick = () => { panel.hidden = true; opener.hidden = false; show(); opener.focus(); };
  root.append(make('style', { textContent: STYLE }), opener, panel);
  document.head.append(make('style', { textContent: MARKS(text) }));
  document.body.append(host);
  await look();
  setInterval(look, 1000);
}
return { start };
})();

modules['userscript/visits-panel.mjs'].start(modules['sites/melodia.mjs'].default);
})();
