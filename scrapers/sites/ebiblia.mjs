// ebiblia.ro: every translation it has, whole books at a time.
//
// The list of translations, their languages and book names are constants in the
// site's own script; what a translation contains is asked of the site, for a
// fixed table of 66 books and their chapters left out Tobit, Joel 4, Daniel 13
// and everything else that a Catholic or Orthodox Bible has more.

import { verse } from '../lib/bible-text.mjs';
import { entities, letters, plain, romanian } from '../lib/text.mjs';
import { VERSION } from '../lib/tpsong.mjs';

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
export function literal(script, at) {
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
export function catalogue(page, script) {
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
export function about(html) {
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
export function targets(value, short) {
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
export const quoted = text => text.replace(/(?<!\p{L})î(?=\p{Lu}\p{Ll}|secretele)/gu, '«').replace(/(?<=[?!.,)]|ilor|[^\P{L}r])î(?!\p{L})/gu, '»');

/** The answers for one book (its verses, and its headings and notes) → the book as the app reads it. */
export function book(site, verses, extras, { language, names, short, references = short, code = '' }) {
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
export function script(text) {
  const count = re => (text.match(re) ?? []).length, all = count(/\p{L}/gu) || 1;
  return count(/\p{Script=Hebrew}/gu) / all > 0.5 ? 'ebr' : count(/\p{Script=Greek}/gu) / all > 0.5 ? 'gr' : '';
}

export function translation(entry, { title = '', article = '' }, books, onSite = null) {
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

export default {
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
