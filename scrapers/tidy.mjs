#!/usr/bin/env node
//
// Files of an earlier version whose site cannot be read again: it turns
// programs away, or it no longer has the song. They go through the same reading
// of stanzas, chords and letters as a page of today.
//
//   node scrapers/tidy.mjs <folder> [--dry]
//
// Each keeps its id, its date and the version that wrote it, so the next visit
// to its page still replaces it. What this version wrote is left alone, and so
// is a file that has been through here: `tidied` in it says by which version.

import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { bars, chord } from './lib/chords.mjs';
import { Folder } from './lib/disk.mjs';
import { fileName as fileNameOf } from './lib/library.mjs';
import { chartHeading, credits, outline, stanzas } from './lib/song-text.mjs';
import { entities, isRomanian, language, letters, plain, romanian, words } from './lib/text.mjs';
import { songDocument, VERSION } from './lib/tpsong.mjs';
import { song as cantaricrestine } from './sites/cantaricrestine.mjs';
import { sungUnits } from './sites/melodia.mjs';

/** The rule for the letters of a whole text. */
const spelling = whole => (isRomanian(whole) ? text => romanian(text, '') : letters);
const wordsOf = song => (song.versions ?? []).flatMap(v => v.sections ?? []).flatMap(s => s.lines ?? []).map(l => l.text ?? '').join('\n');

const CODE = /document\.(?:addEventListener|querySelector|getElementById)|window\.\w+\s*[=(]|\bfunction\s*\w*\(|^\s*(?:const|let|var)\s+\w+\s*=/m;

/**
 * Where a chord was not closed, June's reading ran on through the page: behind
 * the last words came the buttons of the song map ("S1", "S2", "R") and the
 * site's script.
 */
export function withoutPage(lines) {
  const out = [];
  for (const line of lines) {
    const text = String(line.text ?? '').replace(/\n\s*\n\s*(?:[A-Z]{1,2}\d{0,2}\s+)*[A-Z]{1,2}\d{0,2}\s*(?:\n\s*\/\/[^]*)?$/, '');
    if (CODE.test(text)) break;
    out.push(text === line.text ? line : { ...line, text });
  }
  return out;
}

const sameLine = text => String(text ?? '').normalize('NFC').toLowerCase().replace(/[^\p{L}\p{N}]/gu, '');

/**
 * The other thing an unclosed chord did: the section ran on into the ones that
 * follow it. Where a line breaks in its middle and goes on with the first line
 * of a section, that section begins, and it is in the song in its own place.
 * When that one was cut short at a chord of its own, the lines it lacks are
 * taken from here.
 */
export function withoutTheNext(sections) {
  const split = sections.map(s => s.lines.flatMap(l => unbroken(l).map((line, n) => ({ line, isBroken: n > 0 }))).filter(({ line }) => line.text.trim() || line.chords));
  const same = (text, first) => { const own = sameLine(text); return first !== '' && (own === first || (first.length > 9 && own.startsWith(first))); };
  const begins = split.map(lines => lines.map(l => sameLine(l.line.text)).find(Boolean) ?? ''), beginsAt = text => begins.findIndex(first => same(text, first));
  const known = new Set(), more = new Map();
  const out = split.map(lines => {
    const at = lines.findIndex(({ line, isBroken }, n) => n > 0 && isBroken && beginsAt(line.text) >= 0);
    if (at < 0) return lines;
    const rest = lines.slice(at).filter(l => sameLine(l.line.text));
    for (let from = 0; from < rest.length; from++) {
      const next = beginsAt(rest[from].line.text), own = next < 0 ? [] : split[next].filter(l => sameLine(l.line.text));
      if (next < 0 || !own.every((l, n) => rest[from + n] && same(rest[from + n].line.text, sameLine(l.line.text)))) continue;
      const end = rest.findIndex((l, n) => n >= from + own.length && (l.isBroken || beginsAt(l.line.text) >= 0));
      const lacking = rest.slice(from + own.length, end < 0 ? undefined : end);
      if (lacking.length > (more.get(next)?.length ?? 0)) more.set(next, lacking);
    }
    return lines.slice(0, at);
  });
  for (const lines of out) for (const l of lines) known.add(sameLine(l.line.text));
  return sections.map((section, n) => ({ ...section, lines: [...out[n], ...(more.get(n) ?? []).filter(l => !known.has(sameLine(l.line.text)))].map(l => l.line) }));
}

const STUCK = /(?<=\p{Ll}{2}[.,!?…:;'”"]*)(?:[A-G][#b]?(?:maj|min|sus|add|dim|aug|m|M)?\d{0,2}(?:sus\d?|add\d+)?(?:\/[A-G][#b]?)?|\/[A-G][#b]?|(?:sus|add|maj)\d{1,2}|m?[79]|#m?)\s*$/u;

/**
 * What a chord with half a bracket left in the words: "te-am iubit[B7",
 * "… de aș fius2]]", and two lines in one where the chord of the first one
 * was not closed.
 */
export function unbroken({ text = '', chords = [], ...rest }) {
  let at = 0;
  return text.split('\n').map(part => {
    const from = at, own = chords.filter(c => c.pos >= from && (c.pos <= from + part.length || !text.includes('\n', from))).map(c => ({ ...c, pos: c.pos - from }));
    at += part.length + 1;
    const open = part.match(/\[([A-G][#b]?[^\s[\]]*)?\]{0,2}\s*$/), isHalf = open && !/\[[^\]]*\]\s*$/.test(part);
    if (isHalf || (open && part.trimEnd().endsWith(']]'))) {
      part = part.slice(0, open.index);
      if (open[1]) own.push({ sym: open[1], pos: part.length });
    } else if (/\]\]\s*$/.test(part)) part = part.replace(/(?<=[\p{L}.,!?…])(?:[A-G][#b]?m?|m?[A-G]|(?:aj|us|sus|s|dd|add|m)?\d)?\]\]\s*$/u, '');
    else if (!part.includes('[')) part = part.replace(/(?<=[\p{L}.,!?…])\]\s*$/u, '');
    // "după TineG", "și cerul senin,C#m", "scos din întuneric la lumina7": the chord, or the end of one, without its brackets.
    const stuck = part.match(STUCK);
    if (stuck && !/\b(?:do|re|mi|fa|sol|la|si)[#b]m?$/i.test(part.trimEnd())) {
      part = part.slice(0, stuck.index);
      if (/^[A-G]/.test(stuck[0])) own.push({ sym: stuck[0].trim(), pos: part.length });
    }
    return { ...rest, text: part, ...(own.length && { chords: own }) };
  });
}

/** A line with its letters set right, each chord still at the letter it was at. */
export function line({ text = '', chords = [], ...rest }, fix = letters) {
  const bare = part => fix(entities(part).replace(/<\/?[a-z][^>]*>/gi, ''));
  const out = { ...rest, text: bare(text).replace(/[\t\u00a0]/g, ' ').trimEnd() }, found = [];
  for (const { sym, pos } of chords) {
    // 'E<div class="chord">A': two chords, the end of the first was not found. "[D": typed with half a bracket.
    let at = bare(text.slice(0, pos)).length + Math.max(0, pos - text.length);
    for (const part of String(sym).split(/<[^>]*>/).map(p => p.replace(/[[\]]/g, '').trim()).filter(Boolean)) { const read = chord(part) ?? part; found.push({ sym: read, pos: at }); at += read.length + 1; }
  }
  // "| Em / / / | C |": bars that are played, taken for words.
  const played = found.length ? null : bars(out.text);
  if (played) { found.push(...played); out.text = ''; }
  return found.length ? { ...out, chords: found } : out;
}

/** The sections in the order they are sung, as a page would have them. */
function sung(version, fix) {
  const byId = new Map(withoutTheNext(version.sections.map(s => ({ ...s, lines: withoutPage(s.lines) }))).map(s => [s.id, { ...s, lines: s.lines.map(l => line(l, fix)).filter(l => l.text.trim() || l.chords) }]));
  const order = version.arrangement?.length ? version.arrangement : version.sections.map(s => s.id);
  // A section that is never sung is not lost.
  return [...order, ...[...byId.keys()].filter(id => !order.includes(id))].map(id => byId.get(id)).filter(s => s?.lines.length);
}

const SITES = {
  'melodia.ro'(song, fix) {
    const [version] = song.versions, own = song._extensions.melodia, title = fix(plain(song.title)), inside = title.match(/\(([^()]*\p{L}\s+\p{L}[^()]*)\)\s*$/u)?.[1] ?? '';
    const { units, about } = sungUnits(sung(version, fix).map(s => ({ kind: s.type === 'outro' ? 'ending' : s.type, number: null, part: '', repeat: s.repeat ?? 1, label: '', lines: s.lines })));
    // 'Link">' stood where the name was looked for.
    const name = text => (/[<>]/.test(text ?? '') ? '' : fix(plain(text)));
    return songDocument({
      source: 'melodia.ro', outline: outline(units, { isSung: true }),
      song: {
        title, titles: inside ? [inside] : [], language: song.language, author: name(song.author), authorMusic: name(song.authorMusic), authorWords: name(song.authorWords),
        themes: (song.themes ?? []).map(t => fix(plain(t))), copyright: name(song.copyright), notes: about.join('\n') || song.notes,
      },
      version: { language: song.language, key: version.key, tempo: version.tempo ?? own.bpm, timeSignature: version.timeSignature, source: version.source },
      // The rest was the same example text on every page, and a table of all the capos there are.
      extra: { key: 'melodia', fields: { id: own.id, slug: own.slug, url: own.url, published: own.published, year: own.year ?? own.composedYear, songMap: own.songMap, meetingsCount: own.meetingsCount } },
    });
  },
  'worshiptogether.com'(song, fix) {
    const [version] = song.versions, own = song._extensions.worshipTogether, spoken = own.url.includes('/es/') ? 'es' : own.url.includes('/pt/') ? 'pt' : 'en';
    const { lines, about } = credits(sung(version, fix).flatMap(s => {
      const label = plain(s.label), heading = { ...(label ? chartHeading(label, { isSure: true }) : { kind: s.type, number: null, part: '', label: '', word: '' }) };
      heading.repeat = Math.max(heading.repeat ?? 1, s.repeat ?? 1);
      // "Chorus 2X" once in the order it is sung is twice.
      const lines = s.lines.map(l => { const inside = l.chords ? null : chartHeading(l.text); return inside ? { ...l, heading: inside } : l; });
      // "Verse" was also the name for a heading that was not known, which became its first line.
      // "|2x|" alone under the name "Verse" counts what stands before it.
      if (/^verse$/i.test(label) && s.lines.length === 1 && /^\|\s*\d{1,2}\s*x\s*\|$/i.test(s.lines[0].text.trim())) return s.lines;
      return [{ text: '' }, ...(/^verse$/i.test(label) && lines[0]?.heading ? [] : [{ text: label, heading: heading.kind ? heading : null }]), ...lines];
    }));
    const title = fix(plain(song.title)), inside = title.match(/\(([^()]*\p{L}\s+\p{L}[^()]*)\)/u)?.[1] ?? '';
    // Each value ran on into the label of the next one: "Ben Cantelon Theme(s):".
    const author = fix(plain(song.author)).replace(/\s*(?:Theme|Tempo|BPM|Scripture|Ministr|CCLI|Original Key|Recommended Key)[^:]*:.*$/s, '').trim();
    const all = song.themes ?? [], at = all.indexOf(own.tempoLabel), themes = at < 0 ? all : all.slice(0, at);
    const copyright = plain(song.copyright).replace(/^copyright\/?">\s*/i, '').replace(/^copyright$/i, '').replace(/<[^>]*$/, '').trim();
    return songDocument({
      source: 'worshiptogether.com', outline: outline(stanzas(lines), { names: spoken }),
      song: {
        title, titles: inside ? [inside] : [], language: song.language, author: author || own.artists, ccliNumber: song.ccliNumber, themes: themes.map(t => fix(plain(t))).filter(t => !/^[A-G][#b]?$/.test(t)),
        copyright, notes: [own.scripture ? `${spoken === 'en' ? 'Scripture' : 'Escritura'}: ${plain(own.scripture)}` : '', ...about].filter(Boolean).join('\n'),
      },
      version: { language: song.language, key: version.key, tempo: version.tempo, source: own.url },
      extra: {
        key: 'worshipTogether',
        fields: { url: own.url, slug: own.slug, artists: plain(own.artists), originalKey: own.originalKey, recommendedKeys: own.recommendedKeys, tempoLabel: own.tempoLabel, scripture: plain(own.scripture) },
      },
    });
  },
  /** `twin`: a song the site has today with the very same words, in another book. */
  'cantaricrestine.ro'(song, fix, twin) {
    const [version] = song.versions, own = song._extensions.cantaricrestine;
    const from = twin?.versions[0] ?? version, count = {};
    const text = (from.sections ?? []).map(({ type, lines, repeat = 1 }) => {
      count[type] = (count[type] ?? 0) + 1;
      return `${type === 'verse' ? `${count[type]}. ` : type === 'chorus' ? 'R: ' : ''}${repeat > 1 ? '/: ' : ''}${lines.map(l => fix(l.text)).join('\n')}${repeat > 1 ? ` :/${repeat > 2 ? ` x${repeat}` : ''}` : ''}`;
    }).join('\n\n');
    const made = cantaricrestine({
      id: own.id, denumire: own.siteTitle ?? song.title, numar: song.songNumber ?? '', categoria_simbol: own.categorySymbol ?? own.category, categoria: own.categoryName ?? song.songbook?.name ?? song.themes?.[0] ?? '',
      descriere: text, url: own.url ?? version.source, url_fisier: own.pptUrl, data_adaugare: own.added ?? own.dataAdaugare, img_coperta_categorie: own.cover,
    });
    if (made && twin) made.song.versions = [{ ...twin.versions[0], source: made.song.versions[0].source }];
    return made;
  },
};

/** Every text of a document in its letters, and nothing else changed. */
export function spelled(document) {
  const { song } = document;
  if (song) {
    const fix = spelling(wordsOf(song)), all = value => (typeof value === 'string' ? fix(value) : Array.isArray(value) ? value.map(all) : value);
    const { versions, _extensions, ...fields } = song;
    return {
      ...document,
      song: {
        ...Object.fromEntries(Object.entries(fields).map(([key, value]) => [key, key === 'songbook' && value ? { ...value, name: fix(value.name ?? '') } : all(value)])),
        versions: versions.map(v => ({ ...v, name: all(v.name), sections: v.sections.map(s => ({ ...s, label: all(s.label), lines: s.lines.map(l => line(l, fix)) })) })),
        ...(_extensions && { _extensions }),
      },
    };
  }
  // The notes of a Bible quote Hebrew in Latin letters: only its text and its headings are Romanian.
  const isRo = document.translation?.language === 'ro', fix = isRo ? text => romanian(text, '', true) : letters;
  const walk = (value, key, isNote) => {
    if (typeof value === 'string') return (isNote ? letters : fix)(value);
    if (Array.isArray(value)) return value.map(each => walk(each, key, isNote));
    if (!value || typeof value !== 'object') return value;
    return Object.fromEntries(Object.entries(value).map(([name, each]) => [name, ['source', 'url', 'website'].includes(name) ? each : walk(each, name, isNote || name === 'footnotes' || name === 'gloss')]));
  };
  return { ...document, translation: walk(document.translation), books: walk(document.books) };
}

/** A document of an earlier version → as it would be read today; null when nothing of it can be. */
export function tidy(document, twin) {
  const source = document.exportInfo?.source ?? '', { song } = document;
  let made = null;
  if (song && SITES[source]) {
    const whole = wordsOf(song), spoken = language(whole);
    made = SITES[source]({ ...song, language: spoken || song.language }, spelling(whole), twin);
    // Words that were there are there still.
    if (made && !made.song.versions[0].sections.length && words(whole)) made = null;
  }
  // Known only from the page: in the file the chorus is already where it is sung.
  const [before = {}] = Object.values(song?._extensions ?? {}), [now = {}] = Object.values(made?.song._extensions ?? {});
  for (const key of ['writtenOrder', 'unevenRepeats']) if (before[key] && !now[key]) now[key] = before[key];
  const after = made ?? spelled(document);
  // Read a second time, by other rules: what the first time found on the way is not in the words any more.
  if (made && document.exportInfo.tidied) after.song = keeping(after.song, song);
  return { ...after, exportInfo: { ...document.exportInfo, tidied: VERSION } };
}

/** `now`, and what only `before` has: notes, the book, the order it is sung in. */
function keeping(now, before) {
  const [key] = Object.keys(now._extensions ?? before._extensions ?? {}), { versions: [version], ...fields } = now, [old] = before.versions;
  const ids = version.sections.map(s => s.id), isSung = !version.arrangement && old.arrangement?.every(id => ids.includes(id));
  return {
    ...before, ...fields,
    versions: [{ ...version, ...(old.source && { source: old.source }), ...(isSung && { arrangement: old.arrangement }) }, ...before.versions.slice(1)],
    ...(key && { _extensions: { [key]: { ...before._extensions?.[key], ...now._extensions?.[key] } } }),
  };
}

/** Which songs are the same words: letters and order of the lines aside. */
const sameWords = song => { const lines = [...new Set(wordsOf(song).split('\n').map(words).filter(Boolean))].sort(); return lines.join('').length > 40 ? lines.join('|') : null; };

const NAMES = {
  'melodia.ro': ({ song }) => ['', song.title],
  'cantaricrestine.ro': ({ song }, at) => [at, [song.songNumber, song.title].filter(Boolean).join(' ')],
  'worshiptogether.com': ({ song }, at) => [at, `${song.title} - ${song._extensions.worshipTogether.artists ?? ''}`.replace(/ - $/, '')],
};
const IDS = song => { const e = song?._extensions ?? {}; return e.melodia?.slug ?? e.worshipTogether?.url ?? e.cantaricrestine?.id ?? null; };

async function main() {
  const [folder, ...flags] = process.argv.slice(2);
  if (!folder || flags.some(flag => flag !== '--dry')) { console.log('node scrapers/tidy.mjs <folder> [--dry]'); return 2; }
  const isDry = flags.includes('--dry'), root = path.resolve(folder), disk = new Folder(root), older = [], twins = new Map(), taken = new Set();
  for await (const { path: file, text } of disk.files()) {
    if (!/\.(?:tpsong|tpbible)$/.test(file)) continue;
    taken.add(file.normalize('NFC').toLowerCase());
    const document = JSON.parse(await text());
    if (document.exportInfo?.exporterVersion !== VERSION && document.exportInfo?.tidied !== VERSION) older.push(file);
    else if (document.song?._extensions?.cantaricrestine) { const key = sameWords(document.song); if (key) twins.set(key, document.song); }
  }
  const count = { files: older.length, changed: 0, renamed: 0, twins: 0 };
  const { readFile } = await import('node:fs/promises');
  for (const file of older) {
    const before = await readFile(path.join(root, file), 'utf8'), document = JSON.parse(before), twin = document.song && twins.get(sameWords(document.song));
    const after = tidy(document, twin), at = path.posix.dirname(file) === '.' ? '' : path.posix.dirname(file);
    if (twin) count.twins += 1;
    let name = file;
    const named = NAMES[document.exportInfo?.source]?.(after, at);
    if (named) {
      const base = [named[0], fileNameOf(named[1])].filter(Boolean).join('/'), extension = path.extname(file), key = to => to.normalize('NFC').toLowerCase();
      // "grace" becoming "Grace" is in nobody's way but its own.
      const isFree = to => key(to) === key(file) || !taken.has(key(to));
      const own = String(IDS(after.song)).split('/').filter(Boolean).pop();
      name = isFree(base + extension) ? base + extension : isFree(`${base} (${own})${extension}`) ? `${base} (${own})${extension}` : file;
    }
    const text = JSON.stringify(after, null, 2);
    if (JSON.stringify(after) !== JSON.stringify(document)) count.changed += 1;
    if (name !== file) { count.renamed += 1; taken.delete(file.normalize('NFC').toLowerCase()); taken.add(name.normalize('NFC').toLowerCase()); }
    if (isDry) continue;
    if (name !== file) await disk.move(file, name);
    await disk.write(name, text);
  }
  console.log(`${count.files} files of an earlier version: ${count.changed} changed, ${count.renamed} with another name${count.twins ? `, ${count.twins} with the stanzas of a song that is still on the site` : ''}${isDry ? ' (nothing written)' : ''}`);
  return 0;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) main().then(code => { process.exitCode = code; }, error => { console.error(error); process.exitCode = 1; });
