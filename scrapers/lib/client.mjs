// One request at a time, with a pause between them, and an end to it when a
// site says no.

const NAME = 'TopPresenter-Scraper/3.0';
const pause = ms => new Promise(done => setTimeout(done, ms));

/** The site refuses, or asks for a person: nothing here tries to get past it. */
export class Refused extends Error {}

/** For a page of a list: one that cannot be had is reported, and the others are read. */
export const unlessRefused = error => { if (error instanceof Refused) throw error; return null; };

export class Client {
  /** `cache`: pages that came before (lib/cache.mjs). `delay` null: only those, the site is not asked. */
  constructor({ delay = 1000, retries = 3, log = () => {}, transport = null, cache = null } = {}) {
    Object.assign(this, { delay: delay === null ? null : Math.max(delay, 300), retries, log, transport: transport ?? viaFetch, cache, last: 0, requests: 0 });
  }

  /** The body of a page, or null when there is no such page. `isList`: it says what is new, so an old one is no use. */
  async text(url, { isList = false } = {}) {
    const bytes = await this.bytes(url, { isList });
    if (bytes === null) return null;
    const body = new TextDecoder().decode(bytes);
    if (body.length < 40_000 && /<title>[^<]*(?:just a moment|attention required|verific[aă]|are you (?:a )?human)/i.test(body.slice(0, 4000))) {
      throw new Refused(`${new URL(url).host} shows a page for people only: stopped.`);
    }
    return body;
  }

  async bytes(url, { isList = false } = {}) {
    if (this.cache && (!isList || this.delay === null)) {
      const kept = await this.cache.get(url);
      if (kept) return kept;
    }
    if (this.delay === null) throw new Error(`${url}: not in the cache`);
    const body = await this.#ask(url);
    if (body && this.cache) await this.cache.put(url, body);
    return body;
  }

  async #ask(url) {
    for (let attempt = 0; ; attempt++) {
      await pause(Math.max(0, this.last + this.delay - Date.now()));
      this.last = Date.now();
      this.requests += 1;
      let answer;
      try { answer = await this.transport(url); } catch (error) {
        if (this.transport === viaFetch && typeof process !== 'undefined' && (error.cause?.code ?? '') === 'EBADF') {
          // Node without a network of its own (a macOS that keeps it out).
          this.transport = viaCurl;
          attempt -= 1;
          continue;
        }
        if (attempt >= this.retries) throw new Error(`${url}: ${error.cause?.code ?? error.message}`);
        await pause(1000 * 2 ** attempt);
        continue;
      }
      const { status, body, retryAfter } = answer;
      if (status === 404 || status === 410) return null;
      if (status === 429 && attempt < this.retries && retryAfter && retryAfter <= 300) {
        this.log(`the site asks to wait ${retryAfter} s`);
        await pause(retryAfter * 1000);
        continue;
      }
      if (status === 401 || status === 403 || status === 429) throw new Refused(`${new URL(url).host} answered ${status}: stopped. Use the userscript in your own browser, or ask the site.`);
      if (status >= 200 && status < 300) return body;
      if (attempt >= this.retries) throw new Error(`${url}: ${status}`);
      await pause(1000 * 2 ** attempt);
    }
  }

  async json(url, options) {
    const body = await this.text(url, options);
    return body === null ? null : JSON.parse(body);
  }
}

async function viaFetch(url) {
  // A browser sets its own name, and refuses to have it changed.
  const headers = typeof window === 'undefined' ? { 'User-Agent': NAME } : {};
  // In a userscript the page is asked for as the person who reads it.
  const answer = await fetch(url, { headers, credentials: 'same-origin' });
  return { status: answer.status, body: new Uint8Array(await answer.arrayBuffer()), retryAfter: +answer.headers.get('retry-after') || 0 };
}

async function viaCurl(url) {
  const { execFile } = await import('node:child_process');
  const mark = '\n--toppresenter--';
  const out = await new Promise((done, fail) => execFile('/usr/bin/curl',
    ['-sSL', '--compressed', '--max-time', '120', '-A', NAME, '-w', `${mark}%{http_code} %header{retry-after}`, '--', url],
    { maxBuffer: 1 << 28, encoding: 'buffer' }, (error, stdout, stderr) => (error ? fail(new Error(String(stderr).trim() || error.message)) : done(stdout))));
  const at = out.lastIndexOf(mark), [status, wait] = out.subarray(at + mark.length).toString().split(' ');
  return { status: +status, body: new Uint8Array(out.subarray(0, at)), retryAfter: +wait || 0 };
}
