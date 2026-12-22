// What a site is saved into. A song is known by its id on the site, never by
// its file name: two songs of one book with the same title overwrote each
// other, and a song that was renamed on the site became a second file.
//
// The disk is given: a folder for the command (lib/disk.mjs), a folder or an
// archive in the browser (userscript/disk.mjs). Paths are relative, with "/".

/** What a file says, without when it was made. */
async function content(document) {
  const { exportInfo, ...rest } = document;
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(JSON.stringify(rest)));
  return [...new Uint8Array(digest)].map(byte => byte.toString(16).padStart(2, '0')).join('');
}

export class Library {
  /** `id`: reads the site's id out of a document. */
  constructor(disk, id) { Object.assign(this, { disk, id, known: new Map(), taken: new Set(), written: 0, updated: 0, same: 0 }); }

  async open() {
    for await (const { path, text } of this.disk.files()) {
      if (!/\.(?:tpsong|tpbible)$/i.test(path)) continue;
      this.taken.add(this.#key(path));
      try {
        const document = JSON.parse(await text()), id = this.id(document);
        if (id) this.known.set(String(id), { path, hash: await content(document) });
      } catch { /* not one of ours */ }
    }
    return this;
  }

  /** "written", "updated" or "same". Files are never deleted here. */
  async save(id, document, folder, name) {
    const before = this.known.get(String(id)), hash = await content(document);
    const base = [...folder.split('/').filter(Boolean), name].map(fileName).join('/');
    const wanted = this.#free(base, document.format === 'TopPresenter Bible' ? '.tpbible' : '.tpsong', id, before?.path);
    if (before?.hash === hash && before.path === wanted) { this.same += 1; return 'same'; }
    if (before && before.path !== wanted) { await this.disk.move(before.path, wanted); this.taken.delete(this.#key(before.path)); }
    await this.disk.write(wanted, JSON.stringify(document, null, 2));
    this.taken.add(this.#key(wanted));
    this.known.set(String(id), { path: wanted, hash });
    if (before) { this.updated += 1; return 'updated'; }
    this.written += 1;
    return 'written';
  }

  // The usual macOS volume does not tell "Domnul" from "domnul".
  #key(path) { return path.normalize('NFC').toLowerCase(); }

  #free(base, extension, id, own) {
    const isFree = path => path === own || !this.taken.has(this.#key(path));
    return isFree(base + extension) ? base + extension : `${base} (${id})${extension}`;
  }
}

export const fileName = name => String(name).replace(/[/\\:?%*|"<>\u0000-\u001f]+/g, '-').replace(/\s+/g, ' ').replace(/^\.+/, '').trim().slice(0, 120) || 'x';
