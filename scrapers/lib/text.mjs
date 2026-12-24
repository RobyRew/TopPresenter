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

export function entities(text) {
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
export const letters = text => reread(String(text ?? ''))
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
export const plain = html => letters(entities(String(html ?? '').replace(/<[^>]+>/g, ' '))).replace(/[\s\u00a0]+/g, ' ').trim();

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
export function romanian(text, within = text, isBible = false) {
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
export const isRomanian = text => {
  if (isPortuguese(String(text))) return false;
  const code = language(String(text).replace(/[ãõÃÕ]/g, 'a'));
  return code === 'ro' || (code === '' && (words(text).split(' ').length < 8 || /[șțşţăŞŢȘȚĂ]/.test(text)));
};

export const fold = text => String(text ?? '').normalize('NFD').replace(/\p{M}+/gu, '').toLowerCase();

/** The words alone, to tell whether two stanzas are the same one. */
export const words = text => fold(text).replace(/[^\p{L}\p{N}]+/gu, ' ').trim();

/**
 * A title as the lyrics spell it. Sites keep titles without diacritics
 * ("Aduceti-i"), while the same words stand in the first verse with them.
 */
export function spelledAsIn(title, lyrics) {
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
export function language(text) {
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
