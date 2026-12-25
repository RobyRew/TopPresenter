// ==UserScript==
// @name         cantaricrestine.ro → TopPresenter
// @namespace    toppresenter.cantaricrestine
// @version      3.0.0
// @description  Songs of cantaricrestine.ro, through its public API: one book or all of them.
// @match        https://www.cantaricrestine.ro/*
// @match        https://cantaricrestine.ro/*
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

modules['lib/client.mjs'] = (() => {
// One request at a time, with a pause between them, and an end to it when a
// site says no.

const NAME = 'TopPresenter-Scraper/3.0';
const pause = ms => new Promise(done => setTimeout(done, ms));

/** The site refuses, or asks for a person: nothing here tries to get past it. */
class Refused extends Error {}

/** For a page of a list: one that cannot be had is reported, and the others are read. */
const unlessRefused = error => { if (error instanceof Refused) throw error; return null; };

class Client {
  /** `cache`: pages that came before (lib/cache.mjs). `delay` null: only those, the site is not asked. */
  constructor({ delay = 1000, retries = 3, log = () => {}, transport = null, cache = null } = {}) {
    Object.assign(this, { delay: delay === null ? null : Math.max(delay, 300), retries, log, transport: transport ?? viaFetch, cache, last: 0, requests: 0 });
  }

  /** The body of a page, or null when there is no such page. `isList`: it says what is new, so an old one is no use. */
  async text(url, { isList = false } = {}) {
    const bytes = await this.bytes(url, { isList });
    if (bytes === null) return null;
    const body = new TextDecoder().decode(bytes);
    if (body.length < 40_000 && /<title>[^<]*(?:just a moment|attention required|verific[aă]|are you (?:a )?human)/i.test(body.slice(0, 4000))) {
      throw new Refused(`${new URL(url).host} shows a page for people only: stopped.`);
    }
    return body;
  }

  async bytes(url, { isList = false } = {}) {
    if (this.cache && (!isList || this.delay === null)) {
      const kept = await this.cache.get(url);
      if (kept) return kept;
    }
    if (this.delay === null) throw new Error(`${url}: not in the cache`);
    const body = await this.#ask(url);
    if (body && this.cache) await this.cache.put(url, body);
    return body;
  }

  async #ask(url) {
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

  async json(url, options) {
    const body = await this.text(url, options);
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
return { Refused, unlessRefused, Client };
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

modules['sites/cantaricrestine.mjs'] = (() => {
// cantaricrestine.ro: every song through the site's own API
// (https://www.cantaricrestine.ro/documentatie-api.php).

const { credits, nameChoruses, orderLine, outline, stanzas, textLines, withoutPageMarks, withoutTitle } = modules['lib/song-text.mjs'];
const { unlessRefused } = modules['lib/client.mjs'];
const { language, plain, romanian, spelledAsIn, words } = modules['lib/text.mjs'];
const { songDocument } = modules['lib/tpsong.mjs'];

const HOME = 'https://www.cantaricrestine.ro/', API = `${HOME}api.php`;

/** Two books the site calls "Laudati pe Domnul". The others keep the name they have there. */
const BOOKS = { lpdag: 'Laudati pe Domnul (Groza)' };
/** Categories that are lists of songs and not books with numbers. */
const LISTS = new Set(['c', 'd', 't', 'p', 'an', 'ci', 'co', 'nu']);

/** "001 Doamne mare Te slavim_ca" → its number, its title, and what was added to it. */
function name(denumire, numar, category) {
  let title = plain(denumire).replace(/^-\s+/, ''), number = String(numar ?? '').trim(), suffix = '';
  const lead = title.match(/^(\d{1,4}[a-z]?)[\s.]+(?=\D)(.+)$/i);
  if (!number && lead && !LISTS.has(category)) [, number, title] = lead;
  const tail = title.match(/^(.+?)_+(v?\d+|[a-z]{1,6}\d?)$/i);
  if (tail) [, title, suffix] = tail;
  return { title: title.replace(/_+/g, ' ').replace(/^\s*-\s*/, '').trim(), number: number.replace(/^0+(?=\d)/, ''), suffix };
}

function song(raw) {
  const lyrics = romanian(raw.descriere ?? '');
  const { title: site, number, suffix } = name(raw.denumire, raw.numar, raw.categoria_simbol);
  const { lines: written, about } = credits(withoutPageMarks(textLines(lyrics))), { lines, order } = orderLine(written);
  const shape = outline(nameChoruses(withoutTitle(stanzas(lines), site), site), { order });
  const isEmpty = !shape.sections.length;
  if (isEmpty && !raw.url_fisier) return null;
  // The halves of "A - B" stand in the lyrics apart from each other.
  const title = spelledAsIn(site, lyrics).split(/(\s+[-–]\s+)/).map(half => spelledAsIn(half, lyrics)).join('') || `Cântarea ${raw.id}`;
  // "Aleluia - Slavă Lui": a song known by its first line and by its chorus.
  const halves = title.split(/\s+[-–]\s+/).filter(part => words(part).length > 5);
  const titles = [...(halves.length > 1 ? halves : []), site].filter((t, i, all) => t !== title && all.indexOf(t) === i);
  const spoken = language(lyrics) || (isEmpty ? '' : 'ro');
  const book = BOOKS[raw.categoria_simbol] ?? romanian(plain(raw.categoria));
  return songDocument({
    source: 'cantaricrestine.ro',
    outline: shape,
    song: {
      title, titles, language: spoken, songNumber: number,
      songbook: book && !LISTS.has(raw.categoria_simbol) ? { name: book, number } : null,
      themes: book && LISTS.has(raw.categoria_simbol) ? [book] : [], notes: about.join('\n'),
    },
    version: { language: spoken, source: raw.url },
    extra: {
      key: 'cantaricrestine',
      fields: {
        id: String(raw.id), siteTitle: raw.denumire === title ? '' : raw.denumire, suffix, category: raw.categoria_simbol, categoryName: raw.categoria,
        added: raw.data_adaugare, cover: raw.img_coperta_categorie, pptUrl: raw.url_fisier, hasLyrics: !isEmpty, sungOrder: order?.join(' '),
      },
    },
  });
}

const page = (options, number) => {
  const query = new URLSearchParams({ token: String(Math.floor(1e9 + Math.random() * 9e9)), limita: '2000', pagina: String(number) });
  if (options.book) query.set('categorie', options.book);
  return `${API}?${query}`;
};

const site = {
  name: 'cantaricrestine.ro', folder: 'Songs', within: ['cantaricrestine.ro'], delay: 1500,
  narrows: ['book'],
  options: { book: 'only these books, by code: ca,cn,…', ppt: 'also the PowerPoint files; needs --book or --ids' },
  id: document => document.song?._extensions?.cantaricrestine?.id ?? null,

  async *list(client, options) {
    let last = 1;
    for (let number = 1; number <= last; number++) {
      const answer = await client.json(page(options, number), { isList: true }).catch(unlessRefused);
      if (!answer?.paginatie) { yield { failed: `page ${number}` }; continue; }
      last = answer.paginatie.total_pagini ?? 1;
      if (number === 1) yield { total: +answer.paginatie.total_rezultate, of: 'songs' };
      for (const raw of Object.values(answer.rezultate ?? {})) yield { key: String(raw.id), of: 'songs', raw };
    }
  },
  one: key => ({ key, of: 'songs' }),
  matches: ['https://www.cantaricrestine.ro/*', 'https://cantaricrestine.ro/*'], isWhole: true,
  /** The books, from the menu every page of the site has. */
  async choices(client) {
    const menu = (await client.text(HOME) ?? '').match(/<option value="">\s*Categorii\s*<\/option>([\s\S]*?)<\/select>/)?.[1] ?? '';
    return { option: 'book', items: [...menu.matchAll(/<option value="([^"]+)"[^>]*>([\s\S]*?)<\/option>/g)].map(m => ({ key: m[1], name: BOOKS[m[1]] ?? plain(m[2]), note: m[1] })) };
  },
  async read(client, item, options) {
    const raw = item.raw ?? Object.values((await client.json(`${API}?token=${Math.floor(1e9 + Math.random() * 9e9)}&id=${encodeURIComponent(item.key)}`))?.rezultate ?? {})[0];
    const document = raw && song(raw);
    if (!document) return null;
    const { title, songNumber } = document.song, folder = document.song.songbook?.name ?? document.song.themes?.[0] ?? 'Diverse';
    const base = [songNumber?.padStart(3, '0'), title].filter(Boolean).join(' ');
    // The site gives its PowerPoint archives to people who have added to it,
    // so the files are only fetched for a book or songs that were named.
    const wantsFile = options.ppt && (options.book || options.ids) && raw.url_fisier;
    return {
      document, folder: `cantaricrestine.ro/${folder}`, name: base,
      files: wantsFile ? [{ url: encodeURI(decodeURI(raw.url_fisier)), folder: `cantaricrestine.ro-PowerPoint/${folder}`, extension: raw.url_fisier.match(/\.\w{2,4}$/)?.[0] ?? '.ppt' }] : [],
    };
  },
};
return { default: site, name, song };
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

modules['lib/run.mjs'] = (() => {
// One site into one library, for the command and for the userscripts.

const { Refused } = modules['lib/client.mjs'];
const { fileName } = modules['lib/library.mjs'];
const { VERSION } = modules['lib/tpsong.mjs'];

/**
 * `options`: ids, limit, new, renew, and the site's own. `control.next()` is awaited
 * before every item, and ends the run when it gives false.
 * → the report that is also written as _completeness.json.
 */
async function run(site, { client, library, options = {}, say = () => {}, control = null }) {
  const totals = {}, seen = {}, failed = [], empty = [], incomplete = [], limit = +(options.limit ?? Infinity);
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
      const here = library.known.get(String(item.key));
      if (here && (options.new || (options.renew && here.version === VERSION))) { skipped += 1; continue; }
      try {
        const result = await site.read(client, item, options);
        if (result) await save(result, item.key); else empty.push(item.key);
        if (result?.incomplete) incomplete.push(`${item.key}: ${result.incomplete}`);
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
    // Whatever it was, what was read until then is in the report.
    stopped = error.message;
  }

  async function save({ document, folder, name, files = [] }, key) {
    await library.save(key, document, folder, name);
    // By the name the song has got: two songs of one title are two files.
    const own = library.known.get(String(key)).path.split('/').pop().replace(/\.\w+$/, '');
    for (const file of files) {
      const bytes = await client.bytes(file.url);
      if (bytes) await library.disk.write([...file.folder.split('/').map(fileName), own + file.extension].join('/'), bytes);
      else failed.push(file.url);
    }
  }

  const listed = Object.fromEntries(Object.entries(seen).map(([of, keys]) => [of, keys.size]));
  const isWhole = !options.ids && limit === Infinity && !stopped;
  const missing = isWhole ? Object.entries(totals).filter(([of, total]) => (listed[of] ?? 0) < total).map(([of, total]) => `${of}: ${listed[of] ?? 0} of ${total}`) : [];
  // Nothing is deleted: a song that is gone from the site may be one that is sung.
  const isAll = isWhole && !failed.length && !(site.narrows ?? []).some(name => options[name]);
  const listedKeys = new Set(Object.values(seen).flatMap(keys => [...keys]));
  const notListed = isAll ? [...library.known].filter(([id]) => !listedKeys.has(id)).map(([id, { path }]) => ({ id, path })) : [];
  const report = {
    date: new Date().toISOString(), site: site.name, onSite: totals, listed, requests: client.requests,
    new: library.written, changed: library.updated, unchanged: library.same, skipped, withoutContent: empty, failed, incomplete, missing, notListed, stopped,
  };
  await library.disk.write([site.within?.[0], '_completeness.json'].filter(Boolean).join('/'), JSON.stringify(report, null, 2));
  return report;
}

const isFull = error => error.code === 'ENOSPC' || error.name === 'QuotaExceededError';

/** The report in one line, and what a person has to know under it. */
function summary(report) {
  return [
    `${report.new} new, ${report.changed} changed, ${report.unchanged} unchanged, ${report.skipped} skipped, ${report.withoutContent.length} without content, ${report.failed.length} failed`,
    ...report.missing.map(line => `not all listed: ${line}`), ...report.incomplete.map(line => `not whole: ${line}`), ...report.failed.slice(0, 10),
    ...(report.notListed.length ? [`${report.notListed.length} files here are not listed by the site any more (in _completeness.json); they are kept`] : []), ...(report.stopped ? [report.stopped] : []),
  ];
}
return { run, summary };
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

modules['userscript/panel.mjs'] = (() => {
// The panel of a userscript: the open song, or everything the site has. It is
// the command in a page, with the same modules under it.

const { Client } = modules['lib/client.mjs'];
const { fileName, Library } = modules['lib/library.mjs'];
const { run, summary } = modules['lib/run.mjs'];
const { Archive, download, PickedFolder } = modules['userscript/disk.mjs'];
const { inLanguage, make, STYLE } = modules['userscript/look.mjs'];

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
function start(site) {
  const text = inLanguage({ en: EN, ro: RO });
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
    const disk = canPick ? new PickedFolder(await window.showDirectoryPicker({ mode: 'readwrite', id: 'toppresenter' }), site.within) : new Archive(site.name);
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
  const panel = make('section', { hidden: true, ariaLabel: 'TopPresenter' }, make('header', {}, make('b', { textContent: `${site.name} → TopPresenter` }), close), one, ...many, bar, say);
  const open = make('button', { className: 'open main', textContent: text.open });
  open.onclick = () => { panel.hidden = false; open.hidden = true; one.hidden = !here(); close.focus(); guarded(begin, showChoices); };
  close.onclick = () => { panel.hidden = true; open.hidden = false; open.focus(); };
  // Sites that change the page without loading it again.
  setInterval(() => { if (!panel.hidden) one.hidden = !here(); }, 1000);
  root.append(make('style', { textContent: STYLE }), open, panel);
  document.body.append(host);
}
return { start };
})();

modules['userscript/panel.mjs'].start(modules['sites/cantaricrestine.mjs'].default);
})();
