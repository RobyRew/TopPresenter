// For a site that wants people and no programs: a song is saved when a person
// opens it. It is read from the page as it stands in the browser, and the site
// is asked for nothing: no list, no second request, no page that turns itself.
//
// What is in the folder is remembered by the browser, so a page with a list can
// show which songs of it are new without reading 27 000 files again.

import { chordCount, Library, lineCount } from '../lib/library.mjs';

const wait = request => new Promise((done, fail) => { request.onsuccess = () => done(request.result); request.onerror = () => fail(request.error); });

/** `known`: a song each, by its id on the site. `kept`: the folder, and what comes next. */
export class Memory {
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

export class Visits {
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
