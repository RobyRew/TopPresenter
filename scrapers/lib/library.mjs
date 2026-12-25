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

/** How many different lines of words a song has. A page may show only the beginning of one. */
export function lineCount(document) {
  const lines = (document.song?.versions ?? []).flatMap(v => v.sections ?? []).flatMap(s => s.lines ?? []);
  return new Set(lines.map(line => plainKey(line.text ?? '')).filter(Boolean)).size;
}
export const chordCount = document => (document.song?.versions ?? []).flatMap(v => v.sections ?? []).flatMap(s => s.lines ?? []).reduce((n, line) => n + (line.chords?.length ?? 0), 0);
/** Verses were added that the site's own PowerPoint file has and its page does not. */
const isCompleted = document => Object.values(document.song?._extensions ?? {}).some(site => site?.addedFromPowerPoint?.length > 0);
const plainKey = text => text.normalize('NFD').replace(/[^\p{L}]+/gu, '').toLowerCase();

export class Library {
  /** `id`: reads the site's id out of a document. */
  constructor(disk, id) { Object.assign(this, { disk, id, known: new Map(), taken: new Set(), written: 0, updated: 0, same: 0 }); }

  async open() {
    for await (const { path, text } of this.disk.files()) {
      if (!/\.(?:tpsong|tpbible)$/i.test(path)) continue;
      this.taken.add(this.#key(path));
      try {
        const document = JSON.parse(await text()), id = this.id(document);
        if (id) this.known.set(String(id), await this.#entry(path, document));
      } catch { /* not one of ours */ }
    }
    return this;
  }

  /** As `open` left it another time. */
  with(known) {
    this.known = new Map(known);
    this.isRemembered = true;
    for (const { path } of this.known.values()) this.taken.add(this.#key(path));
    return this;
  }

  /** "written", "updated" or "same". Files are never deleted here. */
  async save(id, document, folder, name) {
    const [base, extension] = await this.meet(id, document, folder, name);
    const before = this.known.get(String(id)), entry = await this.#entry('', document), { hash, version } = entry;
    const wanted = this.#free(base, extension, id, before?.path), isSame = before?.hash === hash && before.path === wanted;
    if (isSame && before.version === version) { this.same += 1; return 'same'; }
    // It has the verses of its PowerPoint file, which the page leaves out.
    if (before?.isCompleted && entry.lines <= before.lines) { this.same += 1; return 'same'; }
    if (before && before.path !== wanted) { await this.disk.move(before.path, wanted); this.taken.delete(this.#key(before.path)); }
    await this.disk.write(wanted, JSON.stringify(document, null, 2));
    this.taken.add(this.#key(wanted));
    this.known.set(String(id), { ...entry, path: wanted });
    // Written all the same: --renew goes by the version in the file.
    if (isSame) { this.same += 1; return 'same'; }
    if (before) { this.updated += 1; return 'updated'; }
    this.written += 1;
    return 'written';
  }

  async #entry(path, document) {
    return { path, hash: await content(document), version: document.exportInfo?.exporterVersion ?? '', lines: lineCount(document), chords: chordCount(document), isCompleted: isCompleted(document) };
  }

  /**
   * A browser remembers what it saved, and the folder may hold more: put there
   * by the command, or by another browser. The files in the way are looked at
   * before one is written: the song itself, or another one whose name it has.
   */
  async meet(id, document, folder, name) {
    const base = [...folder.split('/').filter(Boolean), name].map(fileName).join('/'), extension = document.format === 'TopPresenter Bible' ? '.tpbible' : '.tpsong';
    // Taken out of the folder since: it is written again.
    const own = this.known.get(String(id));
    if (this.isRemembered && own && this.disk.text && await this.disk.text(own.path) === null) { this.known.delete(String(id)); this.taken.delete(this.#key(own.path)); }
    for (const path of this.disk.text ? [base + extension, `${base} (${id})${extension}`] : []) {
      if (this.taken.has(this.#key(path))) continue;
      const text = await this.disk.text(path);
      if (text === null) continue;
      this.taken.add(this.#key(path));
      try {
        const document = JSON.parse(text);
        if (String(this.id(document)) === String(id) && !this.known.has(String(id))) this.known.set(String(id), await this.#entry(path, document));
      } catch { /* not one of ours, and not to be written over */ }
    }
    return [base, extension];
  }

  // The usual macOS volume does not tell "Domnul" from "domnul".
  #key(path) { return path.normalize('NFC').toLowerCase(); }

  #free(base, extension, id, own) {
    // Its own name may be on the disk with its accents written apart: the same file all the same.
    const isFree = path => (own !== undefined && this.#key(path) === this.#key(own)) || !this.taken.has(this.#key(path));
    return isFree(base + extension) ? base + extension : `${base} (${id})${extension}`;
  }
}

export const fileName = name => String(name).replace(/[/\\:?%*|"<>\u0000-\u001f]+/g, '-').replace(/\s+/g, ' ').replace(/^\.+/, '').trim().slice(0, 120) || 'x';
