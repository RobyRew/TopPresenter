// How the scrapers ask, and how they keep what they were given.

import assert from 'node:assert/strict';
import { mkdtemp, readdir, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { Cache } from '../lib/cache.mjs';
import { Client, Refused } from '../lib/client.mjs';
import { Folder } from '../lib/disk.mjs';
import { fileName, Library } from '../lib/library.mjs';
import { run } from '../lib/run.mjs';

const bytes = text => new TextEncoder().encode(text);
const site = answers => { const asked = []; return { asked, transport: async url => { asked.push(Date.now()); return { body: bytes(''), ...answers[Math.min(asked.length, answers.length) - 1] }; } }; };

test('requests are apart from each other', async () => {
  const { asked, transport } = site([{ status: 200 }]);
  const client = new Client({ delay: 1, transport });            // never under 300 ms, whatever is asked
  await client.text('https://example.org/1'); await client.text('https://example.org/2');
  assert.ok(asked[1] - asked[0] >= 290, `${asked[1] - asked[0]} ms`);
});

test('a page that is not there is null, a server error is tried again', async () => {
  assert.equal(await new Client({ transport: site([{ status: 404 }]).transport }).text('https://example.org/'), null);
  const flaky = site([{ status: 503 }, { status: 200, body: bytes('da') }]);
  assert.equal(await new Client({ transport: flaky.transport }).text('https://example.org/'), 'da');
  assert.equal(flaky.asked.length, 2);
});

test('a refusal ends the run at once', async () => {
  for (const status of [401, 403, 429]) {
    const refusing = site([{ status }]);
    await assert.rejects(new Client({ transport: refusing.transport }).text('https://example.org/'), Refused);
    assert.equal(refusing.asked.length, 1, `${status} was asked again`);
  }
  const challenge = site([{ status: 200, body: bytes('<title>Just a moment...</title>') }]);
  await assert.rejects(new Client({ transport: challenge.transport }).text('https://example.org/'), Refused);
});

const song = (id, title, line = 'rând', date = '2026-01-01') => ({ format: 'TopPresenter Song', exportInfo: { exportDate: date }, song: { title, _extensions: { x: { id } }, versions: [{ sections: [{ lines: [{ text: line }] }] }] } });
async function inFolder(work) {
  const folder = await mkdtemp(path.join(tmpdir(), 'tp-scrapers-'));
  const open = () => new Library(new Folder(folder), d => d.song?._extensions?.x?.id).open();
  try { await work(open, folder, async () => (await readdir(folder)).sort()); } finally { await rm(folder, { recursive: true }); }
}

test('a second run writes only what changed', () => inFolder(async (open, folder, files) => {
  let library = await open();
  assert.equal(await library.save('1', song('1', 'Unu'), '', 'Unu'), 'written');
  library = await open();
  assert.equal(await library.save('1', song('1', 'Unu', 'rând', '2026-02-02'), '', 'Unu'), 'same', 'the date alone is no change');
  assert.equal(await library.save('1', song('1', 'Unu', 'alt rând'), '', 'Unu'), 'updated');
  assert.deepEqual(await files(), ['Unu.tpsong']);
}));

test('two songs with one title are two files, a renamed one stays one', () => inFolder(async (open, folder, files) => {
  let library = await open();
  await library.save('1', song('1', 'Domnul'), '', 'Domnul');
  await library.save('2', song('2', 'domnul'), '', 'domnul');
  assert.deepEqual(await files(), ['Domnul.tpsong', 'domnul (2).tpsong']);
  library = await open();
  await library.save('1', song('1', 'Alt titlu'), '', 'Alt titlu');
  assert.deepEqual(await files(), ['Alt titlu.tpsong', 'domnul (2).tpsong']);
  assert.equal(JSON.parse(await readFile(path.join(folder, 'Alt titlu.tpsong'), 'utf8')).song.title, 'Alt titlu');
}));

test("a person's own file is not written over", () => inFolder(async (open, folder, files) => {
  await writeFile(path.join(folder, 'Unu.tpsong'), '{"song":{"title":"al meu"}}');
  await (await open()).save('7', song('7', 'Unu'), '', 'Unu');
  assert.deepEqual(await files(), ['Unu (7).tpsong', 'Unu.tpsong']);
  assert.match(await readFile(path.join(folder, 'Unu.tpsong'), 'utf8'), /al meu/);
}));

test('names a disk takes', () => {
  assert.equal(fileName('a/b: "c"?'), 'a-b- -c-');
  assert.equal(fileName('...'), 'x');
  assert.ok(fileName('x'.repeat(400)).length <= 120);
});

test('a song completed from its PowerPoint file is kept until the page has more words', () => inFolder(async open => {
  const full = song('1', 'Unu'), more = song('1', 'Unu');
  full.song._extensions.x.addedFromPowerPoint = ['v2'];
  full.song.versions[0].sections.push({ lines: [{ text: 'al doilea' }] });
  more.song.versions[0].sections.push({ lines: [{ text: 'al doilea' }, { text: 'al treilea' }] });
  await (await open()).save('1', full, '', 'Unu');
  assert.equal(await (await open()).save('1', song('1', 'Unu', 'alt rând'), '', 'Unu'), 'same');
  assert.equal(await (await open()).save('1', more, '', 'Unu'), 'updated');
}));

/** A site of so many songs, that says it has `total`. */
const made = (count, { total = count, refusesAt = 0 } = {}) => ({
  name: 'example.org', asked: [],
  id: d => d.song?._extensions?.x?.id,
  async *list() { yield { total, of: 'songs' }; for (let i = 1; i <= count; i++) yield { key: String(i), of: 'songs' }; },
  one: key => ({ key, of: 'songs' }),
  async read(client, { key }) {
    this.asked.push(key);
    if (+key === refusesAt) throw new Refused('answered 403');
    return key === '2' ? null : { document: song(key, `Cântec ${key}`), folder: 'a/b', name: `Cântec ${key}` };
  },
});

test('a run says what it did not get', () => inFolder(async (open, folder) => {
  const report = await run(made(4, { total: 6 }), { client: { requests: 0 }, library: await open() });
  assert.deepEqual([report.new, report.withoutContent, report.missing], [3, ['2'], ['songs: 4 of 6']]);
  assert.equal(JSON.parse(await readFile(path.join(folder, '_completeness.json'), 'utf8')).missing.length, 1);
}));

test('a run that was stopped goes on where it was', () => inFolder(async open => {
  const first = await run(made(5, { refusesAt: 4 }), { client: {}, library: await open() });
  assert.equal(first.stopped, 'answered 403');
  assert.deepEqual(first.missing, [], 'a stopped run does not know what is missing');
  const again = made(5), report = await run(again, { client: {}, library: await open(), options: { new: true } });
  assert.deepEqual(again.asked, ['2', '4', '5']);
  assert.deepEqual([report.new, report.skipped], [2, 2]);
}));

test('files beside two songs of one title are two files', () => inFolder(async (open, folder) => {
  const site = {
    ...made(2), one: key => ({ key, of: 'songs' }),
    read: async (client, { key }) => ({ document: song(key, 'Unu'), folder: 'a', name: 'Unu', files: [{ url: `u${key}`, folder: 'PowerPoint/a', extension: '.ppt' }] }),
  };
  for (const ids of ['1,2', '2']) await run(site, { client: { bytes: async url => new TextEncoder().encode(url) }, library: await open(), options: { ids } });
  assert.deepEqual((await readdir(path.join(folder, 'PowerPoint/a'))).sort(), ['Unu (2).ppt', 'Unu.ppt']);
  assert.equal(await readFile(path.join(folder, 'PowerPoint/a/Unu (2).ppt'), 'utf8'), 'u2');
}));

test('what the site no longer lists is named and kept', () => inFolder(async open => {
  await run(made(5), { client: {}, library: await open() });
  const report = await run(made(4), { client: {}, library: await open() });
  assert.deepEqual(report.notListed.map(({ id }) => id), ['5']);
  assert.equal((await open()).known.size, 4);
  const some = { ...made(4), narrows: ['book'] };
  assert.deepEqual((await run(some, { client: {}, library: await open(), options: { book: 'x' } })).notListed, [], 'one book was asked for');
}));

test('a list that breaks off still leaves a report', () => inFolder(async (open, folder) => {
  const site = { ...made(3), async *list() { yield { key: '1', of: 'songs' }; throw new Error('500'); } };
  const report = await run(site, { client: {}, library: await open() });
  assert.deepEqual([report.new, report.stopped], [1, '500']);
  assert.equal(JSON.parse(await readFile(path.join(folder, '_completeness.json'), 'utf8')).stopped, '500');
}));

test('a person can stop it between two songs', () => inFolder(async open => {
  let left = 2;
  const site = made(5), report = await run(site, { client: {}, library: await open(), control: { next: async () => left-- > 0 } });
  assert.deepEqual(site.asked, ['1', '2']);
  assert.equal(report.stopped, 'stopped');
}));

test('a page that was kept is not asked for again, and offline nothing is', async () => {
  const folder = await mkdtemp(path.join(tmpdir(), 'tp-pages-'));
  try {
    const cache = new Cache(folder), first = site([{ status: 200, body: bytes('ăî') }]);
    assert.equal(await new Client({ transport: first.transport, cache }).text('https://example.org/a?token=1&x=2'), 'ăî');
    // One site wants another number in every request.
    assert.equal(await new Client({ transport: first.transport, cache }).text('https://example.org/a?token=9&x=2'), 'ăî');
    assert.equal(first.asked.length, 1);
    const offline = new Client({ delay: null, transport: first.transport, cache });
    assert.equal(await offline.text('https://example.org/a?token=5&x=2'), 'ăî');
    await assert.rejects(async () => { if ((await offline.text('https://example.org/b')) === null) throw new Error('not kept'); });
    assert.equal(first.asked.length, 1, 'the site was asked while offline');
  } finally { await rm(folder, { recursive: true }); }
});

test('a name written with its accents apart is the same file', () => inFolder(async (open, folder, files) => {
  await writeFile(path.join(folder, 'Ța\u0306ri.tpsong'.normalize('NFD')), JSON.stringify(song('1', 'Țări')));
  const library = await open();
  assert.equal(await library.save('1', song('1', 'Țări', 'alt rând'), '', 'Țări'), 'updated');
  assert.deepEqual((await files()).map(name => name.normalize('NFC')), ['Țări.tpsong']);
}));
