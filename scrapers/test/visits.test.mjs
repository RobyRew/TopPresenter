// What a person opens is saved, and nothing else is asked for. Invented songs only.

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { withoutCode } from '../lib/html.mjs';
import { PickedFolder } from '../userscript/disk.mjs';
import { Visits } from '../userscript/visits.mjs';

/** What the browser remembers, and a folder. */
class Remembered {
  constructor() { this.kept = new Map(); this.songs = new Map(); }
  async get(key) { return this.kept.get(key); }
  async set(key, value) { this.kept.set(key, value); }
  async known() { return new Map(this.songs); }
  async learn(entries, { isAll } = {}) { if (isAll) this.songs.clear(); for (const [id, entry] of entries) this.songs.set(id, entry); }
}
class Shelf {
  constructor(held = {}) { this.held = new Map(Object.entries(held)); }
  async *files() { for (const [path, text] of this.held) yield { path, text: async () => text }; }
  async write(path, data) { this.held.set(path, data); }
  async text(path) { return this.held.get(path) ?? null; }
  async move(from, to) { this.held.set(to, this.held.get(from)); this.held.delete(from); }
}
const document = (id, title, ...lines) => ({ format: 'TopPresenter Song', exportInfo: { exporterVersion: '3' }, song: { title, _extensions: { x: { id } }, versions: [{ sections: [{ lines: lines.map(text => ({ text })) }] }] } });
const site = {
  name: 'example.org', id: d => d.song?._extensions?.x?.id,
  at: url => { const id = url.pathname.match(/^\/cantari\/([^/]+)$/)?.[1]; return id ? { key: id } : null; },
  made: ({ key }, html) => { const [title, ...lines] = html.split('|'); return title ? { document: document(key, title, ...lines), folder: '', name: title } : null; },
};
const links = (...ids) => ids.map(id => ({ href: `https://example.org/cantari/${id}?from=list` }));
const save = (visits, key, html, options) => visits.save({ key }, visits.read({ key }, html), options);
const visits = (memory, shelf) => new Visits(site, { memory, disk: () => shelf, locks: null }).open();

test('a list shows what is new, and a song that was opened is not', async () => {
  const memory = new Remembered(), shelf = new Shelf({ 'Unu.tpsong': JSON.stringify(document('1', 'Unu')) });
  const first = await visits(memory, shelf);
  assert.equal(await first.learn(shelf, { name: 'folder' }), 1);
  const found = await first.look([...links('1', '2', '3', '2'), { href: 'https://example.org/despre' }]);
  assert.deepEqual(found.map(([, isNew]) => isNew), [false, true, true, true]);
  assert.deepEqual(first.next, ['https://example.org/cantari/2', 'https://example.org/cantari/3']);

  // Another page: the browser starts from what it remembers.
  const second = await visits(memory, shelf);
  assert.deepEqual(await save(second, '2', 'Doi'), { state: 'written', title: 'Doi' });
  assert.deepEqual(second.next, ['https://example.org/cantari/3']);
  assert.deepEqual([...shelf.held.keys()].sort(), ['Doi.tpsong', 'Unu.tpsong']);
  assert.equal((await save(second, '2', 'Doi')).state, 'same');
});

test('two tabs do not write over one another', async () => {
  const memory = new Remembered(), shelf = new Shelf();
  const one = await visits(memory, shelf), other = await visits(memory, shelf);
  await save(one, '1', 'Aleluia');
  await save(other, '2', 'Aleluia');
  assert.deepEqual([...shelf.held.keys()].sort(), ['Aleluia (2).tpsong', 'Aleluia.tpsong']);
});

test('a song is taken when its page stands still, and not under the address of the next one', async () => {
  const it = await visits(new Remembered(), new Shelf()), look = (key, html) => it.settled({ key }, html)?.document.song.title ?? null;
  assert.deepEqual([look('1', ''), look('1', 'Unu|a'), look('1', 'Unu|a|b'), look('1', 'Unu|a|b')], [null, null, null, 'Unu']);
  assert.deepEqual([look('2', 'Unu|a|b'), look('2', 'Unu|a|b'), look('2', 'Doi|c'), look('2', 'Doi|c')], [null, null, null, 'Doi']);
});

test('the beginning of a song does not take the place of the whole', async () => {
  const shelf = new Shelf(), it = await visits(new Remembered(), shelf);
  await save(it, '1', 'Unu|a|b|c|d|e');
  assert.equal((await save(it, '1', 'Unu|a|b')).state, 'less');
  assert.match(shelf.held.get('Unu.tpsong'), /"e"/);
  assert.equal((await save(it, '1', 'Unu|a|b|c|d')).state, 'updated');
  assert.equal((await save(it, '1', 'Unu|a', { isSure: true })).state, 'updated');
});

test('words without the chords do not take the place of both', async () => {
  const shelf = new Shelf(), it = await visits(new Remembered(), shelf), chords = [{ sym: 'G', pos: 0 }];
  const chart = document('1', 'Unu', 'a', 'b', 'c'), bare = structuredClone(chart);
  for (const line of chart.song.versions[0].sections[0].lines) line.chords = chords;
  await it.save({ key: '1' }, { document: chart, folder: '', name: 'Unu' });
  assert.equal((await it.save({ key: '1' }, { document: bare, folder: '', name: 'Unu' })).state, 'less');
});

test('a file the browser does not know of is not written over', async () => {
  const shelf = new Shelf({ 'Aleluia.tpsong': JSON.stringify(document('9', 'Aleluia', 'altă cântare')), 'Slavă.tpsong': JSON.stringify(document('2', 'Slavă', 'a', 'b', 'c', 'd')) });
  const it = await visits(new Remembered(), shelf);
  await save(it, '1', 'Aleluia|a');
  assert.deepEqual([...shelf.held.keys()].sort(), ['Aleluia (1).tpsong', 'Aleluia.tpsong', 'Slavă.tpsong']);
  assert.match(shelf.held.get('Aleluia.tpsong'), /altă cântare/);
  assert.equal((await save(it, '2', 'Slavă|a')).state, 'less', 'the same song, and more of it');
  // Taken out of the folder by hand: saved again.
  shelf.held.delete('Aleluia (1).tpsong');
  assert.equal((await save(it, '1', 'Aleluia|a')).state, 'written');
  assert.ok(shelf.held.has('Aleluia (1).tpsong'));
});

test('a page saved by hand is not saved again under the next address', async () => {
  let time = 0;
  const it = await new Visits(site, { memory: new Remembered(), disk: () => new Shelf(), locks: null, now: () => time }).open();
  assert.ok(it.read({ key: '1' }, 'Unu|a'));
  assert.deepEqual([it.settled({ key: '2' }, 'Unu|a'), it.settled({ key: '2' }, 'Unu|a'), it.read({ key: '2' }, 'Unu|a')], [null, null, null]);
  time = 5000;
  assert.ok(it.read({ key: '2' }, 'Unu|a'), 'two songs with the same words');
});

/** A folder of a disk that does not tell "a" from "A". */
class Handle {
  constructor(held = new Map()) { this.held = held; }
  #missing() { return Object.assign(new Error('missing'), { name: 'NotFoundError' }); }
  async getDirectoryHandle(name, { create } = {}) { const key = name.toLowerCase(); if (!this.held.has(key)) { if (!create) throw this.#missing(); this.held.set(key, { name, entry: new Handle() }); } return this.held.get(key).entry; }
  async getFileHandle(name, { create } = {}) {
    const key = name.toLowerCase();
    if (!this.held.has(key)) { if (!create) throw this.#missing(); this.held.set(key, { name, data: '' }); }
    const file = this.held.get(key);
    return { getFile: async () => new Blob([file.data]), createWritable: async () => ({ write: async data => { file.data = typeof data === 'string' ? data : new TextDecoder().decode(data); }, close: async () => {} }) };
  }
  async removeEntry(name) { if (!this.held.delete(name.toLowerCase())) throw this.#missing(); }
}
test('a file whose name changes in its capitals only is still there', async () => {
  const handle = new Handle(), disk = new PickedFolder(handle);
  await disk.write('Carte/glorie.tpsong', 'cuvinte');
  await disk.move('Carte/glorie.tpsong', 'Carte/Glorie.tpsong');
  const { held } = await handle.getDirectoryHandle('Carte');
  assert.deepEqual([...held.values()], [{ name: 'Glorie.tpsong', data: 'cuvinte' }]);
  await disk.move('Carte/Glorie.tpsong', 'Alta/Glorie.tpsong');
  assert.deepEqual([await disk.text('Carte/Glorie.tpsong'), await disk.text('Alta/Glorie.tpsong')], [null, 'cuvinte']);
});

test('markup inside a script is not the page', () => {
  assert.equal(withoutCode('<p>a</p><script>x = "<p>b</p>"</script><!-- <p>c</p> --><script type="application/ld+json">{}</script>'), '<p>a</p><script type="application/ld+json">{}</script>');
});
