// ==UserScript==
// @name         ebiblia.ro → TopPresenter
// @namespace    toppresenter.ebiblia
// @version      3.0.0
// @description  Bible translations of ebiblia.ro with their words of Christ, notes, headings, cross-references and Strong’s numbers.
// @match        https://ebiblia.ro/*
// @match        https://ebiblia.app/*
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

modules['lib/bible-text.mjs'] = (() => {
// One verse as ebiblia.ro has it → runs, text, and where its notes stand. The
// text is always what the runs say: made apart, the two drifted.

const { entities } = modules['lib/text.mjs'];

const SILENT = new Set(['script', 'sup']);
const SILENT_CLASS = /\b(?:xSym|fSym|x|f|cmp[123]|tp|noCopy)\b/;
/**
 * Signs an edition prints beside its words: "✱" and "←" for a word of the
 * original that has none of its own in the translation, "✡" at a verse. Read
 * aloud or projected they are nothing.
 */
const SIGNS = /[✱✡⬩←→●○◊★☆]+/gu;
const NO_SPACE_AFTER = /[(\[{«„“‘¿¡\s]$/u;
const NO_SPACE_BEFORE = /^[,.;·:!?)\]}”’\u05c3\u05be]/u;

/** "7225" → "H7225": a bare number is Hebrew in the Old Testament and Greek after it. */
const strongs = (value, book) => value.trim().split(/[\s,]+/).filter(Boolean).map(n => (/^\d/.test(n) ? (book <= 39 ? 'H' : 'G') + n : n.toUpperCase())).join(' ');

/** `{text, runs, gloss, hasStrong, hasWoc, isRich, notes, references, untranslated}`; notes and references are places in the text. */
function verse(html, { book = 1, keepsSpaces = false } = {}) {
  const runs = [], open = [], marks = [], glosses = [], untranslated = [];
  let silent = 0, woc = 0, added = 0, capture = null, word = null, letters = 0;

  const say = (text, extra = {}) => {
    const kind = extra.kind ?? (woc ? 'woc' : added ? 'add' : 'plain');
    const last = runs.at(-1);
    if (last && last.kind === kind && !last.strong && !extra.strong && !extra.isWord && !last.isWord) last.text += text;
    else runs.push({ text, kind, ...extra });
    letters += text.replace(/\s/g, '').length;
  };
  const number = value => {
    // It belongs to the word before it; a second one belongs to the same word.
    const last = runs.findLast(run => run.text.trim());
    if (!last) return;
    if (last.strong) { if (!last.strong.split(' ').includes(value)) last.strong += ` ${value}`; return; }
    const m = last.text.match(/^(.*?)(\S+\s*)$/s), at = runs.indexOf(last);
    if (m[1]) runs.splice(at, 1, { ...last, text: m[1] }, { ...last, text: m[2], strong: value });
    else last.strong = value;
  };

  // A word of an interlinear: what is printed, its number and form in the
  // original, and what it means. `before` and `after`: "(" and ",".
  const finish = () => {
    const { wd = '', sr, mf: morph, before: lead = '', after: tail = '' } = word, gloss = word.ro || word.en || '', bare = wd.replace(SIGNS, '').trim();
    word = null;
    const text = bare && lead + bare + tail, last = runs.at(-1);
    if (!text && !gloss) { if (wd && sr) untranslated.push({ letters, strong: strongs(sr, book), ...(morph && { morph }) }); if (lead + tail) say(lead + tail); return; }
    // "was the father" "of ←": more of what the word before it means.
    const spoken = runs.findLast(run => run.text.trim());
    if (!text && spoken?.isWord && spoken.gloss) spoken.gloss += ` ${gloss}`;
    else {
      const space = last?.text && text && !NO_SPACE_AFTER.test(last.text) && !NO_SPACE_BEFORE.test(text) ? ' ' : '';
      say(space + text, { isWord: true, ...(sr && { strong: strongs(sr, book) }), ...(morph && { morph }), ...(gloss && { gloss }) });
    }
    if (gloss) glosses.push(gloss);
  };

  for (const m of String(html ?? '').matchAll(/<(\/?)([a-z][a-z0-9]*)\b([^>]*)>|([^<]+|<)/gi)) {
    const [, slash, tag, attributes, words] = m;
    if (words !== undefined) {
      if (silent) continue;
      if (capture) { capture.text += entities(words); continue; }
      if (word) {
        // Between its parts: "(" before it, or its meaning without the tag for it.
        const loose = entities(words).replace(SIGNS, '').trim();
        if (/\p{L}/u.test(loose)) word.loose = [word.loose, loose].filter(Boolean).join(' ');
        else if (loose) word[word.wd ? 'after' : 'before'] = (word[word.wd ? 'after' : 'before'] ?? '') + loose;
        continue;
      }
      for (const piece of entities(words).split(/([*%^])/)) {
        if (/^[*%^]$/.test(piece)) marks.push({ isReference: piece === '*', letters });
        else if (piece.replace(SIGNS, '')) say(piece.replace(SIGNS, ''));
      }
      continue;
    }
    const name = tag.toLowerCase();
    if (name === 'br' || name === 'p') { if (!slash || name === 'br') say('\n'); continue; }
    if (!slash) {
      const isSilent = SILENT.has(name) || SILENT_CLASS.test(attributes.match(/class=['"]?([^'">]*)/i)?.[1] ?? '');
      const entry = { name, isSilent, isWoc: name === 'span' && /isus/i.test(attributes), isAdded: name === 'em' || name === 'i' };
      if (/\/\s*$/.test(attributes)) continue;
      open.push(entry);
      if (isSilent) silent += 1;
      else if (silent) continue;
      else if (entry.isWoc) woc += 1;
      else if (['wd', 'sr', 'mf', 'ro', 'en'].includes(name)) {
        // Two words in one <i>.
        if (name === 'wd' && word?.wd) { word.en ??= word.loose; finish(); word = {}; }
        capture = { name, text: '' };
      }
      else if (entry.isAdded) {
        // <i> around <wd>, <ro>… is one word of an interlinear, elsewhere italics.
        if (/^[^<\p{L}]*<(?:wd|sr|mf|ro|en)\b/iu.test(html.slice(m.index + m[0].length))) {
          // The end of the word before it is not there.
          if (word?.wd) finish();
          word = {};
          entry.isWord = true;
        } else added += 1;
      }
      continue;
    }
    const at = open.findLastIndex(entry => entry.name === name);
    if (at < 0) continue;
    const [entry] = open.splice(at, 1);
    if (entry.isSilent) { silent -= 1; continue; }
    if (silent) continue;
    if (entry.isWoc) woc -= 1;
    if (capture?.name === name) {
      const text = capture.text.replace(/\s+/g, ' ').trim();
      capture = null;
      // "poarta": the numbers of the article and of the noun.
      if (word && ['sr', 'mf'].includes(name) && word[name] && text && !word.loose) word[name] += ` ${text}`;
      else if (word) word[name] ??= text;
      else if (name === 'sr') { if (text) number(strongs(text, book)); }
      else if (text.replace(SIGNS, '').trim()) say(text.replace(SIGNS, ''));
    }
    if (entry.isWord) {
      if (word) { if (word.wd && word.loose) word.en ??= word.loose; finish(); }
    } else if (entry.isAdded) added -= 1;
  }

  const tidy = tidied(runs, keepsSpaces);
  const text = tidy.map(run => run.text).join('');
  const place = count => { let i = 0; for (let n = 0; i < text.length && n < count; i++) if (!/\s/.test(text[i])) n += 1; return i; };
  const hasStrong = tidy.some(run => run.strong), hasWoc = tidy.some(run => run.kind === 'woc');
  return {
    text, gloss: glosses.join(' ').replace(/\s+([,.;:!?])/g, '$1'), hasStrong, hasWoc,
    isRich: hasStrong || hasWoc || tidy.some(run => run.kind || run.gloss), runs: tidy,
    untranslated: untranslated.map(({ letters, ...rest }) => ({ at: place(letters), ...rest })),
    notes: marks.filter(m => !m.isReference).map(m => place(m.letters)), references: marks.filter(m => m.isReference).map(m => place(m.letters)),
  };
}

/** One space between words, none at the ends or before a comma, across the edges of runs. */
function tidied(runs, keepsSpaces) {
  const out = [];
  let before = '\n';                                        // the character already written
  runs.forEach((run, i) => {
    let text = '';
    const all = run.text.replace(/[^\S\n]+/g, ' '), after = runs.slice(i + 1).map(r => r.text).join('').replace(/[^\S\n]+/g, ' ');
    for (let k = 0; k < all.length; k++) {
      const c = all[k], isSpace = c === ' ' || c === '\n';
      const rest = isSpace ? (all.slice(k + 1) + after).replace(/^ +/, '') : '', next = rest.trimStart();
      if (c === '\n') { if (before !== '\n' && next) { text = text.replace(/ $/, ''); text += '\n'; before = '\n'; } continue; }
      if (c === ' ') {
        if (/\s/.test(before) || !next || rest[0] === '\n') continue;
        // » closes a quotation, and opens one in German: "sagte: »Von".
        if (!keepsSpaces && (/^[,.;:!?”]/.test(next) || /^»(?:[\s,.;:!?]|$)/.test(next)) && !/^\.\.\./.test(next)) continue;
      }
      text += c;
      before = c;
    }
    if (text) out.push({ ...run, text });
  });
  return out.reduce((all, { text, kind, strong, morph, gloss, isWord }) => {
    const last = all.at(-1);
    if (last && !text.trim()) { last.text += text; return all; }
    if (last && last.kind === (kind === 'plain' ? undefined : kind) && !strong && !last.strong && !isWord && !last.isWord) last.text += text;
    else all.push({ text, ...(kind !== 'plain' && { kind }), ...(strong && { strong }), ...(morph && { morph }), ...(gloss && { gloss }), ...(isWord && { isWord }) });
    return all;
  }, []).map(({ isWord, ...run }) => run);
}
return { verse };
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

modules['sites/ebiblia.mjs'] = (() => {
// ebiblia.ro: every translation it has, whole books at a time.
//
// The list of translations, their languages and book names are constants in the
// site's own script; what a translation contains is asked of the site, for a
// fixed table of 66 books and their chapters left out Tobit, Joel 4, Daniel 13
// and everything else that a Catholic or Orthodox Bible has more.

const { verse } = modules['lib/bible-text.mjs'];
const { entities, letters, plain, romanian } = modules['lib/text.mjs'];
const { VERSION } = modules['lib/tpsong.mjs'];

const APP = 'https://ebiblia.ro/app/';
const HOSTS = ['https://a1.ebiblia.net', 'https://a2.ebiblia.net', 'https://a3.ebiblia.net'];

/** Books past Revelation: the site's number → the app's. */
const NUMBER = { 67: 67, 68: 68, 69: 72, 70: 73, 71: 74, 72: 81, 73: 70, 74: 71, 75: 75, 76: 76, 77: 77, 78: 78, 79: 79, 80: 83, 83: 82 };
const ENGLISH = ('Genesis,Exodus,Leviticus,Numbers,Deuteronomy,Joshua,Judges,Ruth,1 Samuel,2 Samuel,1 Kings,2 Kings,1 Chronicles,2 Chronicles,Ezra,'
  + 'Nehemiah,Esther,Job,Psalms,Proverbs,Ecclesiastes,Song of Solomon,Isaiah,Jeremiah,Lamentations,Ezekiel,Daniel,Hosea,Joel,Amos,Obadiah,Jonah,'
  + 'Micah,Nahum,Habakkuk,Zephaniah,Haggai,Zechariah,Malachi,Matthew,Mark,Luke,John,Acts,Romans,1 Corinthians,2 Corinthians,Galatians,Ephesians,'
  + 'Philippians,Colossians,1 Thessalonians,2 Thessalonians,1 Timothy,2 Timothy,Titus,Philemon,Hebrews,James,1 Peter,2 Peter,1 John,2 John,3 John,'
  + 'Jude,Revelation,Tobit,Judith,Baruch,Letter of Jeremiah,Song of the Three Young Men,1 Esdras,Wisdom,Sirach,Susanna,Bel and the Dragon,'
  + '1 Maccabees,2 Maccabees,3 Maccabees,Prayer of Manasseh').split(',');
const ENGLISH_SHORT = ('Gen,Exod,Lev,Num,Deut,Josh,Judg,Ruth,1Sam,2Sam,1Kgs,2Kgs,1Chr,2Chr,Ezra,Neh,Esth,Job,Ps,Prov,Eccl,Song,Isa,Jer,Lam,Ezek,Dan,Hos,Joel,'
  + 'Amos,Obad,Jonah,Mic,Nah,Hab,Zeph,Hag,Zech,Mal,Matt,Mark,Luke,John,Acts,Rom,1Cor,2Cor,Gal,Eph,Phil,Col,1Thess,2Thess,1Tim,2Tim,Titus,Phlm,Heb,'
  + 'Jas,1Pet,2Pet,1John,2John,3John,Jude,Rev,Tob,Jdt,Bar,EpJer,PrAzar,1Esd,Wis,Sir,Sus,Bel,1Macc,2Macc,3Macc,PrMan').split(',');
const LANGUAGES = {
  ro: 'Română', en: 'English', de: 'Deutsch', fr: 'Français', es: 'Español', it: 'Italiano', hu: 'Magyar', ru: 'Русский', gr: 'Ελληνικά', ebr: 'עברית',
  lat: 'Latina', ukr: 'Українська', nl: 'Nederlands', pg: 'Português', arab: 'العربية', sb: 'Srpski', roma: 'Romani',
};
const FOLDERS = {
  ro: 'Romana', en: 'English', de: 'Deutsch', fr: 'Francais', es: 'Espanol', it: 'Italiano', hu: 'Magyar', ru: 'Russian', gr: 'Greek', ebr: 'Hebrew',
  lat: 'Latin', ukr: 'Ukrainian', nl: 'Nederlands', pg: 'Portugues', arab: 'Arabic', sb: 'Srpski', roma: 'Romani',
};
/** Verses that many modern editions leave out: a gap there is no merged verse. */
const OMITTED = new Set(('40:17:21 40:18:11 40:23:14 41:7:16 41:9:44 41:9:46 41:11:26 41:15:28 42:17:36 42:23:17 43:5:4 44:8:37 44:15:34 44:24:7 44:28:29 '
  + '45:16:24').split(' '));

/** Chapters every edition has of each of the 66 books, whatever its numbering (Joel 3 or 4, Malachi 3 or 4). */
const CHAPTERS = ('50 40 27 36 34 24 21 4 31 24 22 25 29 36 10 13 10 42 150 31 12 8 66 52 5 48 12 14 3 9 1 4 7 3 3 3 2 14 3 '
  + '28 16 24 21 28 16 16 13 6 6 4 4 5 3 6 4 3 1 13 5 5 3 5 1 1 1 22').split(' ').map(Number);

const two = n => String(n).padStart(2, '0'), three = n => String(n).padStart(3, '0');

// ── The catalogue in the site's script ──────────────────────────────────────

/** The literal that starts at `at` in a script ({…} or […] of plain values), read without running it. */
function literal(script, at) {
  let i = at;
  const space = () => { while (/\s/.test(script[i])) i++; };
  const value = () => {
    space();
    const c = script[i];
    if (c === '{') {
      const out = {}; i++; space();
      while (script[i] !== '}') {
        space();
        const key = /["']/.test(script[i]) ? value() : script.slice(i).match(/^[\w$]+/)[0];
        if (script[i] !== ':' && !/["']/.test(script[i - 1])) i += key.length;
        space(); if (script[i++] !== ':') throw new Error('unreadable list');
        out[key] = value(); space();
        if (script[i] === ',') i++;
        space();
      }
      i++;
      return out;
    }
    if (c === '[') {
      const out = []; i++; space();
      while (script[i] !== ']') { out.push(value()); space(); if (script[i] === ',') i++; space(); }
      i++;
      return out;
    }
    if (c === '"' || c === "'") {
      let end = i + 1;
      while (script[end] !== c) end += script[end] === '\\' ? 2 : 1;
      const raw = script.slice(i + 1, end); i = end + 1;
      return raw.replace(/\\(?:u([0-9a-f]{4})|x([0-9a-f]{2})|(.))/gi, (_, u, x, other) => (u || x ? String.fromCharCode(parseInt(u ?? x, 16)) : other === 'n' ? '\n' : other));
    }
    const word = script.slice(i).match(/^(?:!0|!1|-?[\d.]+(?:e\d+)?|true|false|null|void 0)/)?.[0];
    if (!word) throw new Error(`unreadable value at ${script.slice(i, i + 20)}`);
    i += word.length;
    return { '!0': true, '!1': false, true: true, false: false, null: null, 'void 0': null }[word] ?? +word;
  };
  return value();
}

/** Page and script → {code: {language, books, name, year, isUnpublished, …}}, and the book names of each. */
function catalogue(page, script) {
  const start = script.indexOf('app.BIBLES={');
  if (start < 0) throw new Error('the list of translations is not where it was in the site’s script');
  const bibles = literal(script, start + 'app.BIBLES='.length), names = {};
  for (const m of script.matchAll(/((?:app\.S?BOOKS(?:_\w+)?=)+)\[/g)) {
    const list = literal(script, m.index + m[1].length).map(name => romanian(name));
    for (const [, key] of m[1].matchAll(/app\.(\w+)=/g)) names[key] = list;
  }
  const menu = {};
  for (const m of page.matchAll(/<li([^>]*\bdata-res="([^"]+)"[^>]*)>\s*<span[^>]*>([\s\S]*?)<\/span>/g)) {
    menu[m[2].toLowerCase()] ??= {
      name: plain(m[3]).replace(/^\[[^\]]*\]\s*/, ''), year: +(m[1].match(/data-yr="[^"]*?\b(1\d{3}|20\d{2})\b/)?.[1] ?? 0) || null,
      isUnpublished: /class="[^"]*\bunpublished\b/.test(m[1]),
    };
  }
  const translations = Object.fromEntries(Object.entries(bibles).map(([code, b]) => [code, {
    code, language: b.lang ?? 'ro', isIncomplete: !!b.incomplete, copyright: plain(b.copyright ?? ''), ...menu[code],
  }]));
  return { translations, names };
}

/** The site's own rule for which names a translation's books have. */
const booksOf = (names, code, language, short = '') =>
  names[`${short}BOOKS_${code.toUpperCase()}`] ?? names[`${short}BOOKS_${language.toUpperCase()}`] ?? names[`${short}BOOKS`] ?? [];

// ── About a translation ─────────────────────────────────────────────────────

const LABELS = {
  description: /^descriere$/i, copyright: /^(?:copyright|drepturi de autor)$/i, languageName: /^limba$/i, source: /^surs[aă](?: text)?$|^adresa de internet$/i,
  other: /^(?:prescurtare|ultima actualizare|noul testament|vechiul testament|c[aă]r[tț]ile apocrife|eviden[tț]ierea cuvintelor|titlu|an(?:ul)?)$/i,
};
function about(html) {
  const out = { description: '', copyright: '', languageName: '', source: '', foreword: '' };
  if (!html) return out;
  const text = part => romanian(entities(part.replace(/<br\s*\/?>|<\/(?:p|div|li|h\d|tr|blockquote)>/gi, '\n').replace(/<[^>]+>/g, '')))
    .replace(/[^\S\n]+/g, ' ').replace(/ *\n */g, '\n').replace(/\n{3,}/g, '\n\n').trim();
  const facts = html.match(/<table[\s\S]*?<\/table>|<blockquote[\s\S]*?<\/blockquote>/i)?.[0] ?? '';
  if (!facts) {
    // Written among the rest: "Copyright: …" on a line of its own.
    const others = text(html).split('\n').filter(line => {
      const [, label, value] = line.match(/^([^:]{3,30}?)\s*:\s*(\S.*)$/) ?? [];
      const found = label && Object.keys(LABELS).find(key => key !== 'other' && LABELS[key].test(label));
      if (found) out[found] ||= value.trim();
      return !found;
    });
    out.languageName = out.languageName.slice(0, 40);
    out.foreword = others.join('\n').replace(/\n{3,}/g, '\n\n').trim();
    // "Biblia … (2007) - Copyright: X", "… is a registered copyright of X."
    out.copyright ||= (out.foreword.match(/\bcopyright\s*:\s*([^\n]{3,120})/i) ?? out.foreword.match(/\bcopyright\s+(?:©\s*)?(?:of|by)\s+([^\n.;(]{3,120})/i))?.[1].trim() ?? '';
    return out;
  }
  const rows = /^<table/i.test(facts)
    ? [...facts.matchAll(/<tr[^>]*>([\s\S]*?)<\/tr>/gi)].map(m => [...m[1].matchAll(/<t[dh][^>]*>([\s\S]*?)<\/t[dh]>/gi)].map(c => text(c[1])))
    : text(facts).split('\n').map(line => line.match(/^([^:]{3,30}):\s*(.*)$/)?.slice(1) ?? [null, line]);
  let field = null;
  for (const [label, ...rest] of rows) {
    const value = rest.join(' ').trim(), name = label?.replace(/\s*:\s*$/, '');
    const found = name && Object.keys(LABELS).find(key => LABELS[key].test(name));
    if (found) { field = found; if (found !== 'other') out[found] ||= value; }
    // A description goes on over several lines; the other fields end with theirs.
    else if (field === 'description') out.description += `\n${[label, value].filter(Boolean).join(': ')}`;
  }
  out.description = out.description.trim();
  out.languageName = out.languageName.slice(0, 40);
  // Without the table and the title over it.
  out.foreword = text(html.replace(facts, '\u0000').replace(/<h\d[^>]*>[^<]*<\/h\d>\s*(?=\0)/i, '').replace('\0', ''));
  return out;
}

// ── A book ──────────────────────────────────────────────────────────────────

const level = text => (/^\(.*\)$/.test(text) ? 0 : /^CAPITOLELE?\b/i.test(text) ? 2 : text === text.toUpperCase() && /\p{Lu}{4}/u.test(text) ? 1 : 3);

const ONE_CHAPTER = [31, 57, 63, 64, 65];

/**
 * "12:17:3;10:15-18" → "2Împ 17:3", "2Sam 15-18". A number alone is another
 * chapter of the book before it ("26:26;27;28"), or, after a book that has only
 * one, another such book ("63:1:3;64").
 */
function targets(value, short) {
  const name = book => short[book - 1] || `Book ${book}`;
  let last = 0;
  return value.split(';').map(part => part.replace(/[[\](){}]/g, '').replace(/^[\s:]+/, '').trim()).filter(Boolean).map(part => {
    const [book, ...rest] = part.split(':');
    if (rest.length && !/^\s*\d+\s*$/.test(book)) return part;
    if (rest.length) { last = +book; return `${name(last)} ${rest.join(':')}`; }
    if (!last || !/^\d/.test(part)) return part;
    return ONE_CHAPTER.includes(last) && ONE_CHAPTER.includes(+part) ? `${name(+part)} 1` : `${name(last)} ${part}`;
  });
}

/**
 * TLRC has î for both « and »: "zice: îCare este camera?î". A verb may end in
 * -rî ("urî", "omorî"), and no other word does today.
 */
const quoted = text => text.replace(/(?<!\p{L})î(?=\p{Lu}\p{Ll}|secretele)/gu, '«').replace(/(?<=[?!.,)]|ilor|[^\P{L}r])î(?!\p{L})/gu, '»');

/** The answers for one book (its verses, and its headings and notes) → the book as the app reads it. */
function book(site, verses, extras, { language, names, short, references = short, code = '' }) {
  const fix = language !== 'ro' ? letters : code === 'tlrc' ? text => quoted(romanian(text, '', true)) : text => romanian(text, '', true);
  // A note may quote Hebrew in Latin letters, where ṭ and ī are what they are: `spelled` is for headings.
  const clean = (html, spelled = letters) => spelled(entities(String(html).replace(/<br\s*\/?>/gi, ' ').replace(/<[^>]+>/g, ''))).replace(/\s+/g, ' ')
    // Marks of the notation the text comes from, "xt Lc. 21:38xt*".
    .replace(/(?<!\p{L})xt (.*?)\s*xt\*/gu, '$1').trim();
  const chapters = new Map(), flags = { hasStrong: false, hasWoc: false, verses: 0, gaps: [] };
  const beside = new Map();                                 // what belongs to each verse
  let title = '';
  for (const [key, value] of Object.entries({ ...extras, ...verses })) {
    const m = key.match(/^(\d{2}:\d{3}:\d{3})(?:1|:(xt|x|f|t)(\d+))$/);
    if (!m || typeof value !== 'string' || !value.trim()) continue;
    if (m[1].endsWith(':000:000')) { if (m[2] === 't') title ||= clean(value, fix); continue; }
    if (!beside.has(m[1])) beside.set(m[1], []);
    beside.get(m[1]).push({ kind: m[2] ?? 'heading note', index: +(m[3] ?? 0), value });
  }

  for (const key of Object.keys(verses).filter(k => /^\d{2}:\d{3}:\d{3}$/.test(k)).sort()) {
    const [, chapter, number] = key.split(':').map(Number);
    if (!number || typeof verses[key] !== 'string') continue;
    flags.verses += 1;
    const read = verse(fix(verses[key]), { book: site, keepsSpaces: language === 'fr' });
    if (!read.text) continue;
    if (!chapters.has(chapter)) chapters.set(chapter, { number: chapter, verses: [], headings: [] });
    const into = chapters.get(chapter), out = { number, text: read.text };
    if (read.isRich) out.runs = read.runs;
    if (read.hasWoc) { out.hasWordsOfChrist = true; flags.hasWoc = true; }
    if (read.hasStrong) flags.hasStrong = true;
    if (read.gloss) out.gloss = letters(read.gloss);

    const notes = [], ofHeadings = [], crossReferences = [];
    for (const { kind, index, value } of (beside.get(key) ?? []).sort((a, b) => a.index - b.index)) {
      if (kind === 'x' || kind === 'xt') { const list = targets(value, references); if (list.length) crossReferences.push({ label: kind === 'xt' ? '§' : String(index), targets: list }); continue; }
      let text = clean(value, kind === 't' ? fix : letters);
      if (kind === 't') {
        // A heading with its footnote still in it, in the notation of the source.
        const [heading, ...rest] = text.split(/\s*f \+ fr [\d:.]+ ft /);
        if (rest.length) ofHeadings.push(rest.join(' ').replace(/\s*f\*\s*$/, ''));
        // "Un titlu qa Alef": the letter that the verses below begin with.
        for (const part of heading.replace(/[*%^]/g, '').split(/(?:^|\s)qa\s+(?=\p{Lu})/u)) {
          text = part.replace(/\s+/g, ' ').trim();
          if (text) into.headings.push({ beforeVerse: number, level: level(text), text });
        }
      } else if (text) notes.push(text);
    }
    const own = notes.length;
    notes.push(...ofHeadings);
    if (notes.length) out.footnotes = notes.map((text, i) => ({ marker: i < 26 ? String.fromCharCode(97 + i) : String(i + 1), text }));
    if (crossReferences.length) out.crossReferences = crossReferences;
    const extensions = {};
    if (own && read.notes.length === own) extensions.notesAt = read.notes;
    if (read.untranslated.length) extensions.untranslated = read.untranslated;
    const numbered = crossReferences.filter(reference => reference.label !== '§').length;
    if (numbered && read.references.length === numbered) extensions.referencesAt = read.references;
    if (Object.keys(extensions).length) out._extensions = extensions;
    into.verses.push(out);
  }

  // Verses printed together: the site has the text under the first number.
  for (const { number, verses: list } of chapters.values()) {
    for (let i = 0; i + 1 < list.length; i++) {
      const missing = Array.from({ length: list[i + 1].number - list[i].number - 1 }, (_, k) => list[i].number + 1 + k);
      if (!missing.length || missing.every(v => OMITTED.has(`${site}:${number}:${v}`))) continue;
      if (missing.length > 12) { flags.gaps.push(`${ENGLISH_SHORT[site - 1] ?? site} ${number}:${missing[0]}-${missing.at(-1)}`); continue; }
      list[i]._extensions = { ...list[i]._extensions, verseEnd: missing.at(-1) };
    }
  }

  const index = site - 1, all = [...chapters.values()].sort((a, b) => a.number - b.number);
  if (!all.length) return null;
  const english = ENGLISH[index] ?? (site === 83 ? '2 Esdras' : `Book ${site}`);
  return {
    flags,
    book: {
      number: NUMBER[site] ?? site, name: names[index] || title || english, nameEnglish: english,
      abbreviation: short[index] || ENGLISH_SHORT[index] || `B${site}`, abbreviationEnglish: ENGLISH_SHORT[index] ?? (site === 83 ? '2Esd' : `B${site}`),
      testament: site <= 39 ? 'OT' : site <= 66 ? 'NT' : 'DC', expectedChapters: Math.max(CHAPTERS[index] ?? 0, all.filter(c => c.number > 0).length),
      chapters: all.map(({ headings, ...chapter }) => ({ ...chapter, ...(headings.length && { headings }) })),
      _extensions: { ...(site > 66 && { siteNumber: site }), ...(title && { title }) },
    },
  };
}

/** Greek or Hebrew text is that, whatever language its glosses are in. */
function script(text) {
  const count = re => (text.match(re) ?? []).length, all = count(/\p{L}/gu) || 1;
  return count(/\p{Script=Hebrew}/gu) / all > 0.5 ? 'ebr' : count(/\p{Script=Greek}/gu) / all > 0.5 ? 'gr' : '';
}

function translation(entry, { title = '', article = '' }, books, onSite = null) {
  const told = about(article), sample = books[0].book.chapters[0].verses.slice(0, 8).map(v => v.text).join(' ');
  const language = script(sample) || entry.language, code = entry.code === 'vdcc' ? 'EDC100' : entry.code.toUpperCase();
  const name = title || entry.name || `${LANGUAGES[language] ?? language} (${code})`, sum = pick => books.reduce((n, b) => n + pick(b), 0);
  const past = new Set(books.map(b => b.book).filter(b => b.testament === 'DC').map(b => b.number));
  // Which are missing of what every edition has; one with the New Testament
  // alone is not told that it has no Old one.
  const have = new Map(books.map(b => [ENGLISH.indexOf(b.book.nameEnglish), new Set(b.book.chapters.map(c => c.number))]));
  const parts = [[0, 39], [39, 66]].filter(([from, to]) => [...have.keys()].some(i => i >= from && i < to));
  const wanted = parts.flatMap(([from, to]) => Array.from({ length: to - from }, (_, i) => from + i));
  const missingBooks = wanted.filter(i => !have.has(i)).map(i => ENGLISH[i]);
  const missingChapters = wanted.filter(i => have.has(i)).flatMap(i => Array.from({ length: CHAPTERS[i] }, (_, k) => k + 1).filter(n => !have.get(i).has(n)).map(n => `${ENGLISH_SHORT[i]} ${n}`));
  const year = text => +(text?.match(/\((1\d{3}|20\d{2})\b/)?.[1] ?? 0) || null;
  return {
    schemaVersion: '1.0.0', format: 'TopPresenter Bible',
    translation: {
      code, name, nameLocal: name, language, languageName: LANGUAGES[language] ?? told.languageName ?? language,
      copyright: entry.copyright || told.copyright, description: told.description, about: told.foreword, source: told.source,
      year: year(title) ?? entry.year ?? year(told.copyright), direction: ['ebr', 'arab'].includes(language) ? 'rtl' : 'ltr', versification: null,
      // 3 Maccabees, 1 Esdras and the Prayer of Manasseh are in Orthodox Bibles only.
      canon: !past.size ? null : [79, 81, 83].some(n => past.has(n)) ? 'orthodox' : 'catholic',
      incomplete: entry.isIncomplete, hasWordsOfChrist: books.some(b => b.flags.hasWoc), hasStrongs: books.some(b => b.flags.hasStrong),
    },
    exportInfo: {
      source: 'eBiblia.ro', exportDate: new Date().toISOString(), exporterVersion: VERSION, totalBooks: books.length,
      totalChapters: sum(b => b.book.chapters.length), totalVerses: sum(b => b.book.chapters.reduce((n, c) => n + c.verses.length, 0)),
      ...(onSite !== null && { versesOnSite: onSite }), ...(missingBooks.length && { missingBooks }), ...(missingChapters.length && { missingChapters }),
      ...(books.some(b => b.flags.gaps.length) && { gaps: books.flatMap(b => b.flags.gaps) }),
    },
    books: books.map(b => b.book), _extensions: { ebiblia: { id: entry.code } },
  };
}

// ── The site ────────────────────────────────────────────────────────────────

/** One of its three servers; the next one when it does not answer. */
async function ask(client, path, options) {
  let failure;
  for (const host of HOSTS) {
    try { return await client.text(`${host}/${path}`, options); } catch (error) { if (error.constructor.name === 'Refused') throw error; failure = error; }
  }
  throw failure;
}
const askJSON = async (client, path, none = {}) => JSON.parse(await ask(client, path) || 'null') ?? none;

let known = null;
async function load(client) {
  if (known) return known;
  const page = await client.text(APP, { isList: true }), version = page.match(/js\/app\.js\?(\d+)/)?.[1] ?? page.match(/config\.js\?(\d+)/)?.[1] ?? '';
  known = catalogue(page, await client.text(`${APP}js/app.js?${version}`));
  known.titles = Object.fromEntries(Object.entries(await askJSON(client, 'range/ebart:b:t:*/')).map(([key, value]) => [key.split(':').pop(), romanian(plain(value))]));
  return known;
}

const site = {
  name: 'ebiblia.ro', folder: 'Bibles', delay: 1000,
  narrows: ['language'],
  options: { language: 'only translations in these languages: ro,en,…', unpublished: 'also the ones the site does not list for its readers' },
  id: document => document._extensions?.ebiblia?.id ?? (document.exportInfo?.source === 'eBiblia.ro' ? ({ edc100: 'vdcc' })[document.translation?.code?.toLowerCase()] ?? document.translation?.code?.toLowerCase() : null),

  async *list(client, options) {
    const { translations } = await load(client), wanted = options.language && String(options.language).split(',');
    // Some translations are in the site's script and not offered in its menu:
    // those are only read when they are named.
    const all = Object.values(translations).filter(t => (options.unpublished || !t.isUnpublished) && (!wanted || wanted.includes(t.language)));
    yield { total: all.length, of: 'translations' };
    for (const { code } of all) yield { key: code, of: 'translations' };
  },
  one: key => ({ key: key.toLowerCase(), of: 'translations' }),
  matches: ['https://ebiblia.ro/*', 'https://ebiblia.app/*'], isWhole: true,
  async choices(client) {
    const { translations } = await load(client);
    return {
      option: 'ids',
      items: Object.values(translations).filter(t => !t.isUnpublished).sort((a, b) => a.language.localeCompare(b.language) || (a.name ?? a.code).localeCompare(b.name ?? b.code))
        .map(t => ({ key: t.code, name: t.name || t.code.toUpperCase(), note: LANGUAGES[t.language] ?? t.language })),
    };
  },

  async read(client, { key: code }) {
    const { translations, names, titles } = await load(client), entry = translations[code];
    if (!entry) throw new Error('no such translation');
    const { language } = entry;
    // By their second verses too: a book whose first one is missing was not asked for.
    const keys = [...await askJSON(client, `nkeys/eb${code}:*:001:001/`, []), ...await askJSON(client, `nkeys/eb${code}:*:001:002/`, [])];
    const numbers = [...new Set(keys.map(key => +key.slice(0, 2)))].sort((a, b) => a - b);
    const options = { language, names: booksOf(names, code, language), short: booksOf(names, code, language, 'S'), references: names.SBOOKS, code };
    const books = [], unanswered = [];
    for (const site of numbers) {
      // A request that fails ends the translation: half a Bible is not written.
      const verses = await askJSON(client, `range/eb${code}:${two(site)}:*/`), extras = await askJSON(client, `range/eb${code}-res:${two(site)}:*/`, null);
      if (extras === null) unanswered.push(ENGLISH_SHORT[site - 1] ?? site);
      const read = book(site, verses, extras ?? {}, options);
      if (!read) throw new Error(`book ${site} is listed and came without verses`);
      books.push({ ...read, hasExtras: Object.keys(extras ?? {}).length > 0 });
    }
    if (!books.length) return null;
    const article = await ask(client, `get/ebart:b:${code}`), onSite = +(await ask(client, `count/eb${code}:*`)) || null;
    const document = translation(entry, { title: titles[code], article: article ?? '' }, books, onSite);
    const read = books.reduce((n, b) => n + b.flags.verses, 0);
    // The others have headings or notes: these were not answered, or have none.
    const without = books.some(b => b.hasExtras) ? books.filter(b => !b.hasExtras).map(b => b.book.nameEnglish) : [];
    if (without.length) document.exportInfo.withoutNotes = without;
    const incomplete = [
      onSite && read < onSite ? `${read} of ${onSite} verses` : '',
      unanswered.length ? `headings and notes not answered for ${unanswered.length === numbers.length ? 'any book' : unanswered.join(', ')}` : '',
    ].filter(Boolean).join('; ');
    const { name, code: shown } = document.translation;
    return { document, incomplete, folder: FOLDERS[document.translation.language] ?? document.translation.language, name: name.toUpperCase() === shown ? shown : `${shown} — ${name}` };
  },
};
return { default: site, literal, catalogue, about, targets, quoted, book, script, translation };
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

modules['userscript/panel.mjs'].start(modules['sites/ebiblia.mjs'].default);
})();
