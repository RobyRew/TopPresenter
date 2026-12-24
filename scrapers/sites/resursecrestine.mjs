// resursecrestine.ro: lyrics (/cantece) and chord charts (/acorduri).
//
// A page prints the song in blocks, and the author's own text in a script
// beside them. The text is read: the blocks leave out the sung order (O:), the
// information (I:) and any verse that stands directly under one of those lines.

import { chart, chordLine, key as readKey, likelyKey } from '../lib/chords.mjs';
import { unlessRefused } from '../lib/client.mjs';
import { credits, heading, nameChoruses, outline, stanzas, textLines } from '../lib/song-text.mjs';
import { entities, language, plain, romanian, words } from '../lib/text.mjs';
import { songDocument } from '../lib/tpsong.mjs';

const HOST = 'https://www.resursecrestine.ro';

const attribute = (html, name) => entities(html.match(new RegExp(`<meta property="${name}" content="([^"]*)"`))?.[1] ?? '').trim();
/** A JSON string literal in a script of the page. */
const literal = (html, before) => {
  const m = html.match(new RegExp(`${before}\\s*("(?:[^"\\\\]|\\\\.)*")`, 's'));
  try { return m ? JSON.parse(m[1]) : null; } catch { return null; }
};
const isNoName = text => /^\W*$|^(?:album|albun|autor)?\s*(?:necuno\p{L}*|anecunoscut|cunoscut|unoscut)\.?$|^anonim$|^n\s*\/?\s*a\.?$|^unknown(?:\s+(?:album|author|artist))?$|^(?:album|author|artist)\s+unknown$|^f[aă]r[aă]\s+(?:alb\w*|volum)$/iu.test(text.trim());

/** The text as it was typed: "<br />" at the end of a line is no word of it. */
const typed = source => romanian(entities(source).replace(/<\/?(?:br|p|b|i|u|em|strong|span|div|font)\b[^>]*>/gi, ''));

/** "I:" and "O:" lines, wherever the author put them, out of the lyrics. */
export function separate(text) {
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
  // "Traducere: …" under the last verse, without an "I:".
  const sung = credits(lyrics.map(text => ({ text })));
  about.push(...sung.about);
  return { lyrics: sung.lines.map(line => line.text).join('\n'), about: about.filter(Boolean), order: order.join(' ').split(/[\s,;–-]+/).filter(Boolean) };
}

const KEY_PART = /(?:^|,)\s*((?:do|re|mi|fa|sol|la|si|[A-H])\s?(?:#|b|diez|bemol)?\s+(?:major|minor))\s*[.,]?\s*(?:$|,)/i;
const ROMAN = { I: 1, II: 2, III: 3, IV: 4, V: 5, VI: 6, VII: 7 };
const ORDINAL = { primul: 1, doilea: 2, treilea: 3, patrulea: 4, cincilea: 5 };

/** "Capo 3", "CAPO II", "Capodastru pe fretul 3" → the fret, or 0. */
function capoOf(line) {
  const m = line.match(/\bcapo\w*\W{0,3}(?:(?:pe|la|in|în|al|fret\w*|tasta|bara|pozi[tț]ia|transpose)\s+\+?){0,3}(?:(\d{1,2})(?:st|nd|rd|th)?|([IV]{1,3})|(primul|doilea|treilea|patrulea|cincilea))(?![\p{L}\d])/iu);
  return m ? +(m[1] ?? (m[2] ? ROMAN[m[2].toUpperCase()] : ORDINAL[m[3].toLowerCase()]) ?? 0) : 0;
}

/** What an "I:" block says of the song, by its labels; the whole of it stays in the notes. */
export function information(lines) {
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
    // "29.12.2024, Si major", "Gama Mi bemol"
    else if (/\b(?:gama|tonalitatea?)\s+(?=(?:do|re|mi|fa|sol|la|si|[A-H])(?!\p{L}))/iu.test(line)) take('key', readKey(line.replace(/^.*?\b(?:gama|tonalitatea?)\s+/i, '')));
    else if (!m && KEY_PART.test(line)) take('key', readKey(line.match(KEY_PART)[1]));
    else if (!m && /^(?:do|re|mi|fa|sol|la|si|[A-H])\s?(?:#|b|diez|bemol)?\s*(?:M|m|major|minor)?\s*$/i.test(line)) take('key', readKey(line));
    const number = line.match(/c[âa]ntarea\s+(?:nr\.?\s*)?(\d+)/i) ?? line.match(/\bnr\.?\s*(\d+)/i);
    if (number) take('number', number[1]);
    if (capoOf(line)) take('capo', String(capoOf(line)));
  }
  return out;
}

/** og:url repeats what was asked for ("/1504/x"); the link to share has the real one. */
function address(html) {
  const own = attribute(html, 'og:url'), at = own.match(/\/(cantece|acorduri)\/(\d+)\//);
  const shared = at && html.match(new RegExp(`sharer\\.php\\?u=(${HOST.replaceAll('.', '\\.')}/${at[1]}/${at[2]}/[^"&\\s]+)`));
  return shared?.[1] ?? own;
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
    related.push({ kind: at[1] === 'audio' ? 'audio' : at[2], id: at[3], url: m[1] });
  }
  return {
    title: romanian(attribute(html, 'og:title')), url: address(html),
    author: link('Autor')?.name ?? '', album: link('Album')?.name ?? '', theme: link('Tematica')?.name ?? '',
    addedBy: added ? plain(added[1]) : '', added: added ? `${added[4]}-${added[3]}-${added[2]}` : '', references, related,
    youtube: entities(html.match(/class="youtubeLinkSection"[\s\S]{0,400}?href="([^"]+)"/)?.[1] ?? ''),
  };
}

/** "Kenneth Morris - Traducere RO" → the author, and that this is a translation. */
function author(name) {
  const m = name.match(/^(.*?)[\s,(-]*(?<!\p{L})trad(?:u[cs]\p{L}*)?(?!\p{L})\.?\s*(?:ro(?!\p{L})|rom[aâ]n[aă](?!\p{L}))?\s*[:.-]?\s*(.*?)\s*\)?$/iu);
  if (!m) return { name, translator: '', original: '', isTranslation: false };
  // "(Traducere - RO)" says into what, and "Traducere RO - Blessings" of which song.
  const who = m[2].replace(/^(?:ro|rom[aâ]n[aă])$/i, '').trim(), isTitle = /^[A-Za-z']{3,}$/.test(who) && /\bro\b|rom[aâ]n[aă]/i.test(name);
  return { name: m[1].trim(), translator: isTitle ? '' : who, original: isTitle ? who : '', isTranslation: true };
}

/**
 * What people add to a title for lack of a field: "- Mi maj", "CAPO4 G",
 * "- Acorduri". Kept there, one song had as many titles as it had uploads.
 */
export function title(text, chords = []) {
  const out = { title: text, key: '', capo: 0 };
  // "- D", "(Sol)": a letter can also say which version it is, so only when it
  // is a chord of the song.
  const tail = text.match(/^(.{3,}?)\s*(?:[-–]\s*((?:do|re|mi|fa|sol|la|si|[A-H])[#b]?m?)|\(\s*((?:do|re|mi|fa|sol|la|si|[A-H])[#b]?m?)\s*\))\s*$/i);
  const own = tail && readKey(tail[2] ?? tail[3]);
  if (own && chords.some(sym => sym.match(/^[A-H][#b]?(?:m(?!aj))?/)?.[0] === own)) { out.title = tail[1]; out.key = own; }
  const scale = out.title.match(/^(.{3,}?)[\s,(-]+gama\s+((?:do|re|mi|fa|sol|la|si|[A-H])\s?(?:#|b|diez|bemol)?\s*(?:major|minor|maj|min|m)?)\s*\)?\s*$/i);
  if (scale) { out.title = scale[1]; out.key ||= readKey(scale[2]); }
  let m = out.title.match(/^(.{3,}?)[\s,(-]*\bcapo\s*:?\s*(\d{1,2})\b(.*)$/i);
  if (m) { out.capo = +m[2]; out.title = m[1]; out.key = readKey(m[3].replace(/^[\s),-]+/, '').match(/^[A-H][#b]?m?(?=\s|$|\))/)?.[0] ?? ''); }
  m = out.title.match(/^(.{3,}?)\s+[-–(]\s*((?:do|re|mi|fa|sol|la|si)\s?(?:#|b|diez|bemol)?\s+(?:maj|min)\w*)\.?\)?\s*$/i);
  if (m) { out.title = m[1]; out.key ||= readKey(m[2]); }
  out.title = out.title.replace(/\s*[-–(]\s*(?:cu\s+)?acorduri\)?\s*$/i, '').trim();
  if (out.title === out.title.toLowerCase()) out.title = out.title.replace(/\p{L}/u, c => c.toUpperCase());
  return out;
}

function document(section, item, html, { lines, about, order, version = {} }) {
  const page = header(html), named = title(page.title, lines.flatMap(l => l.chords ?? []).map(c => c.sym));
  const told = information(about);
  const who = author(isNoName(page.author) ? '' : page.author);
  let units = stanzas(lines);
  // "C:" is the "Cor": the chorus, or, in a song that has a "Refren" too, what ends it.
  const isCor = unit => unit.word === 'c' || unit.word === 'cor' || unit.word === 'corul';
  if (units.some(isCor) && units.some(u => u.kind === 'chorus' && !isCor(u))) {
    units = units.map(u => (isCor(u) ? { ...u, kind: 'tag', label: u.label.length > 1 ? u.label : 'Cor' } : u));
  } else {
    units = units.map(u => (isCor(u) && !u.label ? { ...u, label: `Cor${u.number > 1 ? ` ${u.number}` : ''}` } : u));
  }
  const shape = outline(nameChoruses(units, named.title), { order: order.length ? order : null });
  if (!shape.sections.some(s => s.lines.some(l => l.text))) return null;

  const text = shape.sections.flatMap(s => s.lines).map(l => l.text).join('\n');
  const original = named.title.match(/^.+?\s*\(((?!orig|melodi|pe melodi|vers|variant|acord|live|psalm|capo|instr)[^()]*\p{L}\s+\p{L}[^()]*)\)\s*$/iu);
  // One word in brackets may as well be "(Colind)"; a translation has an original.
  const oneWord = who.isTranslation && named.title.match(/^.+?\s*\(([A-Za-z']{5,})\)\s*$/);
  const chords = shape.sections.flatMap(s => s.lines).flatMap(l => l.chords ?? []);
  const known = version.key || told.key || named.key;
  const notes = [about.join('\n'), page.references.length ? `Referințe biblice: ${page.references.join('; ')}` : ''].filter(Boolean).join('\n\n');
  const spoken = language(text);
  return songDocument({
    source: `resursecrestine.ro/${section}`,
    outline: shape,
    song: {
      title: named.title || item.slug,
      titles: [told.original, original?.[1], oneWord?.[1], who.original].filter((t, i, all) => t && all.indexOf(t) === i),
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
export function lyricsPage(item, html) {
  const source = literal(html, 'window\\.cantecContent\\s*=') ?? (html.match(/<div class="resized-text"[^>]*>([\s\S]*?)<\/div>/)?.[1] ?? '').split(/<br\s*\/?>|\n/i).map(plain).join('\n');
  if (!source.trim()) return null;
  const { lyrics, about, order } = separate(typed(source));
  return document('cantece', item, html, { lines: textLines(lyrics), about, order });
}

/** A page of /acorduri. */
export function chordsPage(item, html) {
  const source = literal(html, 'songContent:');
  if (!source?.trim()) return null;
  const { lyrics, about, order } = separate(typed(source));
  const version = {};
  let kept = [];
  for (const line of lyrics.split('\n')) {
    const capo = capoOf(line), key = line.match(/^\s*(?:key|gama|tonalitate\w*|ton)\s*[:=]?\s+(.+)$/i);
    const isCapo = capo && (line.trim().length < 40 || /^\W*capo[^,;]{0,90}$/i.test(line));
    if (isCapo) version.capo = capo;
    if (key && readKey(key[1])) version.key = readKey(key[1]);
    const isAbout = isCapo || (key && readKey(key[1]));
    if (!isAbout) { kept.push(line); continue; }
    // "The chords as posted by …:" above the capo is about the chart too.
    const before = kept.filter(l => l.trim());
    if (before.length && before.length < 4 && !before.some((l, i) => chordLine(l, before[i + 1] ?? '') || heading(l))) { about.push(...before); kept = []; }
  }
  return document('acorduri', item, html, { lines: chart(kept.join('\n')), about, order, version });
}

export default {
  name: 'resursecrestine.ro', folder: 'Songs', within: ['resursecrestine-songs', 'resursecrestine-acorduri'], delay: 1000,
  narrows: ['section'],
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
      const again = [];
      for (let page = 1; page <= last || again.length; page++) {
        // The pages that did not come, once more at the end.
        const isSecond = page > last;
        if (isSecond) page = again.shift();
        const html = await client.text(`${HOST}/${name}/index-ultimele${page > 1 ? `/pagina/${page}` : ''}`, { isList: true }).catch(unlessRefused);
        if (html === null) { if (isSecond || page === 1) yield { failed: `${name}, page ${page}` }; else again.push(page); if (isSecond) page = last; continue; }
        if (page === 1) {
          total = +(html.match(/displayResults">\s*<strong>\s*([\d.]+)/)?.[1] ?? '0').replace(/\./g, '');
          yield { total, of: name };
        }
        for (const m of html.matchAll(/\/pagina\/(\d+)/g)) last = Math.max(last, +m[1]);
        for (const m of html.matchAll(new RegExp(`href="(${HOST}/${name}/(\\d+)/([^"]*))"\\s+class="listingTitleLink"`, 'g'))) {
          yield { key: `${name}-${m[2]}`, of: name, section: name, id: m[2], slug: m[3], url: m[1] };
        }
        if (isSecond) page = last;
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
    return document ? { document, folder: item.section === 'acorduri' ? 'resursecrestine-acorduri' : 'resursecrestine-songs', name: `${document.song.title} ${item.id}` } : null;
  },
};
