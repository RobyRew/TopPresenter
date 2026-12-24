// A folder on this computer.

import { mkdir, readdir, readFile, rename, writeFile } from 'node:fs/promises';
import path from 'node:path';

export class Folder {
  /** `within`: the only folders of it that are read. */
  constructor(root, within = ['.']) { Object.assign(this, { root, within }); }

  async *files() {
    for (const part of this.within) {
      const folder = path.join(this.root, part);
      await mkdir(folder, { recursive: true });
      for (const entry of await readdir(folder, { recursive: true, withFileTypes: true })) {
        const file = path.join(entry.parentPath, entry.name);
        if (entry.isFile()) yield { path: path.relative(this.root, file).split(path.sep).join('/'), text: () => readFile(file, 'utf8') };
      }
    }
  }

  /** Whole or not at all: a run that is stopped leaves no half file. */
  async write(name, data) {
    const file = path.join(this.root, name);
    await mkdir(path.dirname(file), { recursive: true });
    await writeFile(`${file}.part`, data);
    await rename(`${file}.part`, file);
  }

  /** What a file says, or null where there is none. */
  async text(name) { return readFile(path.join(this.root, name), 'utf8').catch(error => { if (error.code === 'ENOENT') return null; throw error; }); }

  async move(from, to) {
    await mkdir(path.dirname(path.join(this.root, to)), { recursive: true });
    await rename(path.join(this.root, from), path.join(this.root, to));
  }
}
