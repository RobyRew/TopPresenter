// worshiptogether.com: chord charts in English, Spanish and Portuguese.
//
// The site turns programs away; this is for its userscript, which runs in the
// browser of a person who reads the page. Singing the songs in public needs the
// church's own CCLI licence.

import { chord } from '../lib/chords.mjs';
import { byClass, elements } from '../lib/html.mjs';
import { outline, stanzas } from '../lib/song-text.mjs';
import { entities, language, plain } from '../lib/text.mjs';
import { songDocument } from '../lib/tpsong.mjs';

const HOST = 'https://www.worshiptogether.com';
const PATHS = { en: '/songs/', es: '/es/canciones/', pt: '/pt/cancoes/' };

const LABELS = {
  writers: /^(?:writer|author|escritor|compositor|autor)\S*$/i, themes: /^(?:theme|tema)\S*$/i, tempo: /^tempo$/i, ministry: /^minist\S*$/i, bpm: /^bpm$/i,
  key: /^(?:original key|clave original|chave original|tom original)$/i, keys: /^(?:recommended key|clave\S* recomendad|chave\S* recomendad|tom recomendad)\S*$/i,
  ccli: /^ccli\s*#?$/i, scripture: /^(?:scripture|referencia|referência)\b.*$/i,
};
export function facts(html) {
  const out = {};
  for (const { inner } of byClass(html, 'detail')) {
    const [label, ...value] = plain(inner).replace(/\s+,/g, ',').split(':');
    const name = Object.keys(LABELS).find(key => LABELS[key].test(label.trim()));
    if (name) out[name] ??= value.join(':').trim();
  }
  return out;
}

const text = html => entities(entities(html.replace(/<[^>]+>/g, ''))).replace(/<\/?[a-z][^>]*>|<$/gi, '').replace(/[\u00a0\s]+/g, ' ');

/** The lines of a chart, headings between empty ones as in any other text. */
export function chartLines(html) {
  const out = [];
  for (const line of byClass(html, 'chord-pro-line')) {
    const parts = byClass(line.inner, 'chord-pro-segment').map(({ inner }) => ({
      note: text(byClass(inner, 'chord-pro-note')[0]?.inner ?? '').trim(), lyric: text(byClass(inner, 'chord-pro-lyric')[0]?.inner ?? ''),
    }));
    const all = parts.map(p => p.lyric).join('').trim();
    if (!parts.some(p => p.note)) {
      // "REPEAT CHORUS", "REPITEN PUENTE": the same words again.
      const again = all.match(/^rep(?:eat|iten?|etir|ita)\s+(.+)$/i);
      const label = (again?.[1] ?? all).replace(/^mod\.?\s*/i, '');
      if (again || /^(?:intro|vers|verso|chorus|coro|refr|pr[eé]|bridge|puente|ponte|tag|interl|instr|ending|final|outro|vamp|turn|channel|break|coda|acorde final)/i.test(label)) {
        out.push({ text: '' }, { text: /^acorde final$/i.test(label) ? 'Final' : label.replace(/pr[eé]\s*-\s*/i, 'Pre-') }, ...(again ? [{ text: '' }] : []));
        continue;
      }
    }
    let words = '';
    const chords = [];
    for (const { note, lyric } of parts) {
      let at = words.length;
      for (const token of note.split(/[\s|/]+(?![A-G])|\s+|\|/).filter(Boolean)) {
        const sym = chord(token.replace(/^[/|]+|[/|]+$/g, ''));
        // "C // G // D/F#": an intro in bars; the strokes are beats.
        if (sym) { chords.push({ sym, pos: at }); at += sym.length + 1; }
      }
      words += lyric;
    }
    words = words.replace(/\s+$/, '');
    const bars = words.trim() && words.split(/[\s|/]+/).filter(Boolean).every(token => chord(token));
    if (bars && !chords.length) {
      let at = 0;
      for (const token of words.split(/[\s|]+/).filter(t => chord(t))) { chords.push({ sym: chord(token), pos: at }); at += token.length + 1; }
      words = '';
    }
    out.push({ text: words, ...(chords.length && { chords }) });
  }
  return out;
}

export function page(path, html, lang) {
  const lines = chartLines(html);
  if (!lines.length) return null;
  const shape = outline(stanzas(lines), { names: lang === 'en' ? 'en' : lang });
  if (!shape.sections.some(s => s.lines.some(l => l.text))) return null;
  const about = facts(html), h1 = elements(html, e => e.tag === 'h1')[0];
  const title = plain(h1?.inner ?? '') || plain(html.match(/<title>([^<]*)/i)?.[1] ?? '').replace(/\s*\|.*$/, '').replace(/\s+-\s+[^-]*$/, '');
  const artists = h1 ? plain(html.slice(h1.end).match(/^<\/h1>\s*<p[^>]*>([\s\S]*?)<\/p>/i)?.[1] ?? '') : '';
  const inside = title.match(/\(([^()]*\p{L}\s+\p{L}[^()]*)\)/u)?.[1] ?? '', key = chord(about.key ?? '') ?? '';
  const slug = path.split('/').filter(Boolean).pop(), url = HOST + path;
  const spoken = language(shape.sections.flatMap(s => s.lines).map(l => l.text).join('\n')) || lang;
  return songDocument({
    source: 'worshiptogether.com', outline: shape,
    song: {
      title, titles: inside ? [inside] : [], language: spoken, author: about.writers || artists, ccliNumber: about.ccli?.match(/\d{4,}/)?.[0] ?? '',
      themes: about.themes?.split(/\s*,\s*/).filter(Boolean), notes: about.scripture ? `${lang === 'en' ? 'Scripture' : 'Escritura'}: ${about.scripture}` : '',
    },
    version: { language: spoken, key, tempo: about.bpm?.match(/^\d+(?:[.,]\d+)?/)?.[0].replace(',', '.') ?? '', source: url },
    extra: {
      key: 'worshipTogether',
      fields: { url, slug, artists, originalKey: key, recommendedKeys: about.keys?.split(/\s*,\s*/).filter(Boolean), tempoLabel: about.tempo, ministry: about.ministry, scripture: about.scripture },
    },
  });
}

const languageOf = path => (path.startsWith('/es/') ? 'es' : path.startsWith('/pt/') ? 'pt' : 'en');

export default {
  name: 'worshiptogether.com', folder: 'Songs/worshiptogether', delay: 1500,
  options: { languages: 'en,es,pt (all three)' },
  id: document => { const url = document.song?._extensions?.worshipTogether?.url; return url ? new URL(url).pathname.replace(/\/?$/, '/') : null; },
  async *list(client, options) {
    for (const lang of String(options.languages ?? 'en,es,pt').split(',').map(l => l.trim())) {
      const xml = await client.text(`${HOST}/sitemap-${lang}.xml`);
      const paths = new Set([...(xml ?? '').matchAll(/<loc>\s*https?:\/\/www\.worshiptogether\.com(\/[^<\s]+)\s*<\/loc>/g)].map(m => m[1])
        .filter(path => path.startsWith(PATHS[lang]) && path.split('/').filter(Boolean).length === PATHS[lang].split('/').filter(Boolean).length + 1));
      yield { total: paths.size, of: lang };
      for (const path of paths) yield { key: path.replace(/\/?$/, '/'), of: lang };
    }
  },
  one: key => ({ key: key.startsWith('/') ? key.replace(/\/?$/, '/') : `/songs/${key}/`, of: 'songs' }),
  // Only the song a person has open: the site does not want to be read whole.
  matches: ['https://www.worshiptogether.com/*'], isWhole: false,
  at(url) {
    const lang = languageOf(url.pathname), path = url.pathname.replace(/\/?$/, '/');
    return path.startsWith(PATHS[lang]) && path.length > PATHS[lang].length ? this.one(path) : null;
  },
  async read(client, { key }) {
    const html = await client.text(HOST + key), lang = languageOf(key), document = html && page(key, html, lang);
    return document ? { document, folder: lang, name: `${document.song.title} - ${document.song._extensions.worshipTogether.artists ?? ''}`.replace(/ - $/, '') } : null;
  },
};
