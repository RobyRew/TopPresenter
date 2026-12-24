// melodia.ro: lyrics and chords, for people who have an account there.
//
// The site asks for a sign-in to read a song and turns programs away; this is
// for its userscript, which runs in the browser of a person who is signed in.
//
// "Anatomia Evangheliei" is left out: a visitor is shown the same example text
// on every song. So are the capo tables, which the site works out from the key.

import { chord, key as readKey } from '../lib/chords.mjs';
import { elements, linkedData, withoutCode } from '../lib/html.mjs';
import { credits, heading, outline, stanzas } from '../lib/song-text.mjs';
import { entities, isRomanian, language, letters, plain, romanian } from '../lib/text.mjs';
import { songDocument } from '../lib/tpsong.mjs';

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
export function units(html, fix = letters) {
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
export function sungUnits(units) {
  const about = [];
  const kept = units.flatMap(byHeadings).map(unit => {
    const said = credits(unit.lines);
    about.push(...said.about);
    return { ...unit, lines: said.lines };
  }).filter(unit => unit.lines.some(l => l.text.trim() || l.chords));
  return { units: kept, about };
}

const answer = (faq, about) => plain(faq?.mainEntity?.find(q => q.name?.toLowerCase().includes(about))?.acceptedAnswer?.text ?? '');

export function page(slug, whole) {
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

export default {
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
