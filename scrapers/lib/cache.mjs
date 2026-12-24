// The pages of a site as they came, in a folder. The songs can then be made
// again from them without asking the site a second time: a run over all of
// resursecrestine.ro is some 32 000 requests, a second apart.

import { createHash } from 'node:crypto';
import { mkdir, readFile, rename, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { promisify } from 'node:util';
import { gunzip, gzip } from 'node:zlib';

const pack = promisify(gzip), unpack = promisify(gunzip);

export class Cache {
  constructor(root) { this.root = root; }

  #file(url) {
    // cantaricrestine.ro wants another number in every request.
    const name = createHash('sha256').update(url.replace(/([?&])token=\d+&?/, '$1')).digest('hex');
    return path.join(this.root, name.slice(0, 2), `${name.slice(2, 34)}.gz`);
  }

  async get(url) {
    try { return new Uint8Array(await unpack(await readFile(this.#file(url)))); } catch { return null; }
  }

  async put(url, body) {
    const file = this.#file(url);
    await mkdir(path.dirname(file), { recursive: true });
    await writeFile(`${file}.part`, await pack(body));
    await rename(`${file}.part`, file);
  }
}
