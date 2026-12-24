// One site into one library, for the command and for the userscripts.

import { Refused } from './client.mjs';
import { fileName } from './library.mjs';
import { VERSION } from './tpsong.mjs';

/**
 * `options`: ids, limit, new, renew, and the site's own. `control.next()` is awaited
 * before every item, and ends the run when it gives false.
 * → the report that is also written as _completeness.json.
 */
export async function run(site, { client, library, options = {}, say = () => {}, control = null }) {
  const totals = {}, seen = {}, failed = [], empty = [], incomplete = [], limit = +(options.limit ?? Infinity);
  let read = 0, skipped = 0, stopped = null;
  const items = options.ids ? String(options.ids).split(',').map(id => site.one(id.trim(), options)) : site.list(client, options);
  try {
    for await (const item of items) {
      if (item.total !== undefined) { totals[item.of] = item.total; say(`${item.of}: ${item.total} on the site`, { total: Object.values(totals).reduce((a, b) => a + b, 0) }); continue; }
      if (item.failed) { failed.push(item.failed); continue; }
      const of = item.of ?? 'all';
      seen[of] ??= new Set();
      if (seen[of].has(item.key)) continue;
      if (control && !(await control.next())) { stopped = 'stopped'; break; }
      seen[of].add(item.key);
      const here = library.known.get(String(item.key));
      if (here && (options.new || (options.renew && here.version === VERSION))) { skipped += 1; continue; }
      try {
        const result = await site.read(client, item, options);
        if (result) await save(result, item.key); else empty.push(item.key);
        if (result?.incomplete) incomplete.push(`${item.key}: ${result.incomplete}`);
      } catch (error) {
        if (error instanceof Refused || isFull(error)) throw error;
        failed.push(`${item.key}: ${error.message}`);
      }
      read += 1;
      say(null, { done: read + skipped });
      if (read % 100 === 0) say(`  ${read} read, ${library.written} new, ${library.updated} changed`);
      if (read >= limit) break;
    }
  } catch (error) {
    // Whatever it was, what was read until then is in the report.
    stopped = error.message;
  }

  async function save({ document, folder, name, files = [] }, key) {
    await library.save(key, document, folder, name);
    // By the name the song has got: two songs of one title are two files.
    const own = library.known.get(String(key)).path.split('/').pop().replace(/\.\w+$/, '');
    for (const file of files) {
      const bytes = await client.bytes(file.url);
      if (bytes) await library.disk.write([...file.folder.split('/').map(fileName), own + file.extension].join('/'), bytes);
      else failed.push(file.url);
    }
  }

  const listed = Object.fromEntries(Object.entries(seen).map(([of, keys]) => [of, keys.size]));
  const isWhole = !options.ids && limit === Infinity && !stopped;
  const missing = isWhole ? Object.entries(totals).filter(([of, total]) => (listed[of] ?? 0) < total).map(([of, total]) => `${of}: ${listed[of] ?? 0} of ${total}`) : [];
  // Nothing is deleted: a song that is gone from the site may be one that is sung.
  const isAll = isWhole && !failed.length && !(site.narrows ?? []).some(name => options[name]);
  const listedKeys = new Set(Object.values(seen).flatMap(keys => [...keys]));
  const notListed = isAll ? [...library.known].filter(([id]) => !listedKeys.has(id)).map(([id, { path }]) => ({ id, path })) : [];
  const report = {
    date: new Date().toISOString(), site: site.name, onSite: totals, listed, requests: client.requests,
    new: library.written, changed: library.updated, unchanged: library.same, skipped, withoutContent: empty, failed, incomplete, missing, notListed, stopped,
  };
  await library.disk.write([site.within?.[0], '_completeness.json'].filter(Boolean).join('/'), JSON.stringify(report, null, 2));
  return report;
}

const isFull = error => error.code === 'ENOSPC' || error.name === 'QuotaExceededError';

/** The report in one line, and what a person has to know under it. */
export function summary(report) {
  return [
    `${report.new} new, ${report.changed} changed, ${report.unchanged} unchanged, ${report.skipped} skipped, ${report.withoutContent.length} without content, ${report.failed.length} failed`,
    ...report.missing.map(line => `not all listed: ${line}`), ...report.incomplete.map(line => `not whole: ${line}`), ...report.failed.slice(0, 10),
    ...(report.notListed.length ? [`${report.notListed.length} files here are of songs the site no longer lists (in _completeness.json); they are kept`] : []), ...(report.stopped ? [report.stopped] : []),
  ];
}
