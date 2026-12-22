// The generated userscripts, and the parts only they use.

import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import vm from 'node:vm';
import { SITES, userscript } from '../build-userscripts.mjs';
import { crc32, zip } from '../userscript/disk.mjs';

for (const name of SITES) {
  test(`${name}.user.js is made from the modules as they are now`, async () => {
    const made = await userscript(name);
    assert.equal(await readFile(new URL(`../${name}.user.js`, import.meta.url), 'utf8'), made, 'run node scrapers/build-userscripts.mjs');
    new vm.Script(made);                                    // parses as a plain script
    assert.doesNotMatch(made, /^\s*(?:import|export) /m);
  });

  test(`${name}: an address of a song leads to that song`, async () => {
    const { default: site } = await import(`../sites/${name}.mjs`);
    const at = address => site.at?.(new URL(address))?.key ?? null;
    const expected = {
      resursecrestine: [['https://www.resursecrestine.ro/acorduri/12/un-titlu', 'acorduri-12'], ['https://www.resursecrestine.ro/cantece/index-ultimele', null]],
      melodia: [['https://melodia.ro/cantari/Un-titlu', 'Un-titlu'], ['https://melodia.ro/cantari', null]],
      worshiptogether: [['https://www.worshiptogether.com/es/canciones/un-titulo', '/es/canciones/un-titulo/'], ['https://www.worshiptogether.com/songs/', null], ['https://www.worshiptogether.com/lists/x/', null]],
    }[name] ?? [];
    for (const [address, key] of expected) assert.equal(at(address), key, address);
    assert.ok(site.matches.length);
  });
}

test('a ZIP other programs open', () => {
  assert.equal(crc32(new TextEncoder().encode('123456789')), 0xcbf43926);
  const data = new TextEncoder().encode('rând'), parts = zip(new Map([['a/ș.tpsong', data], ['b.txt', new Uint8Array(0)]]));
  const bytes = Buffer.concat(parts);
  const end = bytes.length - 22;
  assert.equal(bytes.readUInt32LE(end), 0x06054b50);
  assert.equal(bytes.readUInt16LE(end + 10), 2);
  const directory = bytes.readUInt32LE(end + 16);
  assert.equal(bytes.readUInt32LE(directory), 0x02014b50);
  assert.equal(directory + bytes.readUInt32LE(end + 12), end, 'the directory ends where the end record starts');
  assert.equal(bytes.readUInt32LE(directory + 16), crc32(data));
});
