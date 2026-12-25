// cantaricrestine.ro: every song through the site's own API
// (https://www.cantaricrestine.ro/documentatie-api.php).

import { credits, nameChoruses, orderLine, outline, stanzas, textLines, withoutPageMarks, withoutTitle } from '../lib/song-text.mjs';
import { unlessRefused } from '../lib/client.mjs';
import { language, plain, romanian, spelledAsIn, words } from '../lib/text.mjs';
import { songDocument } from '../lib/tpsong.mjs';

const HOME = 'https://www.cantaricrestine.ro/', API = `${HOME}api.php`;

/** Two books the site calls "Laudati pe Domnul". The others keep the name they have there. */
const BOOKS = { lpdag: 'Laudati pe Domnul (Groza)' };
/** Categories that are lists of songs and not books with numbers. */
const LISTS = new Set(['c', 'd', 't', 'p', 'an', 'ci', 'co', 'nu']);

/** "001 Doamne mare Te slavim_ca" → its number, its title, and what was added to it. */
export function name(denumire, numar, category) {
  let title = plain(denumire).replace(/^-\s+/, ''), number = String(numar ?? '').trim(), suffix = '';
  const lead = title.match(/^(\d{1,4}[a-z]?)[\s.]+(?=\D)(.+)$/i);
  if (!number && lead && !LISTS.has(category)) [, number, title] = lead;
  const tail = title.match(/^(.+?)_+(v?\d+|[a-z]{1,6}\d?)$/i);
  if (tail) [, title, suffix] = tail;
  return { title: title.replace(/_+/g, ' ').replace(/^\s*-\s*/, '').trim(), number: number.replace(/^0+(?=\d)/, ''), suffix };
}

export function song(raw) {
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

export default {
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
