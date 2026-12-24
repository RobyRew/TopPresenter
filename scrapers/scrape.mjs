#!/usr/bin/env node
//
// Songs and Bibles from websites into files TopPresenter imports.
//
//   node scrapers/scrape.mjs                       the sites, and what each can do
//   node scrapers/scrape.mjs cantaricrestine       everything on it
//   node scrapers/scrape.mjs ebiblia --ids vdc     one item
//
// A second run only writes what is new or has changed on the site; with --new it
// does not even ask for what is already here, which is how to go on after a
// stop; with --renew it reads what an earlier version of these scrapers wrote,
// and passes over what this one has. It ends with _completeness.json: how many the site says it has, how many
// were read, and every one that was not.

import path from 'node:path';
import { Cache } from './lib/cache.mjs';
import { Client } from './lib/client.mjs';
import { Folder } from './lib/disk.mjs';
import { Library } from './lib/library.mjs';
import { run, summary } from './lib/run.mjs';

const SITES = ['cantaricrestine', 'resursecrestine', 'ebiblia', 'melodia', 'worshiptogether'];
const COMMON = {
  out: 'folder to write to', ids: 'only these, by their id on the site: 1,2,3', limit: 'stop after so many',
  new: 'pass over what is already in the folder: only the newest, or to go on after a stop',
  renew: 'pass over what this version has written: to read an older library again, in as many goes as it takes',
  cache: 'a folder that keeps the pages as they came: one that is in it is not asked for again',
  offline: 'only from the --cache, the site is not asked',
  delay: 'milliseconds between two requests', print: 'show the first one, write nothing',
};

function read(argv) {
  const out = {};
  for (let i = 0; i < argv.length; i++) {
    if (!argv[i].startsWith('--')) throw new Error(`"${argv[i]}" is not an option`);
    const [name, value] = argv[i].slice(2).split(/=(.*)/s);
    out[name] = value ?? (argv[i + 1] === undefined || argv[i + 1].startsWith('--') ? true : argv[++i]);
  }
  return out;
}

const describe = options => Object.entries(options).map(([name, text]) => `  --${name.padEnd(10)} ${text}`).join('\n');

async function main() {
  const [name, ...rest] = process.argv.slice(2);
  if (!name || name.startsWith('-') || !SITES.includes(name)) {
    console.log(`node scrapers/scrape.mjs <site> [options]\n\n${describe(COMMON)}\n`);
    for (const each of SITES) {
      const { default: site } = await import(`./sites/${each}.mjs`);
      console.log(`${each}  (${site.name})\n${describe(site.options)}`);
    }
    return name && !name.startsWith('-') ? 2 : 0;
  }
  const { default: site } = await import(`./sites/${name}.mjs`);
  const options = read(rest);
  const unknown = Object.keys(options).find(key => !(key in COMMON) && !(key in site.options));
  if (unknown) throw new Error(`${name} has no option --${unknown}`);
  const say = text => process.stderr.write(`${text}\n`);
  if (options.offline && !options.cache) throw new Error('--offline needs a --cache');
  const cache = options.cache ? new Cache(path.resolve(String(options.cache))) : null;
  const client = new Client({ delay: options.offline ? null : +(options.delay ?? site.delay), log: say, cache });
  if (options.print) {
    for await (const item of options.ids ? [site.one(String(options.ids).split(',')[0].trim(), options)] : site.list(client, options)) {
      const result = item.key === undefined ? null : await site.read(client, item, options);
      if (result) { console.log(JSON.stringify(result.document, null, 2)); return 0; }
    }
    return 1;
  }
  const folder = path.resolve(options.out ?? path.join('ExtraAssets', site.folder));
  const library = await new Library(new Folder(folder, site.within), site.id).open();
  say(`${library.known.size} already in ${folder}`);
  const report = await run(site, { client, library, options, say: text => text && say(text) });
  for (const line of summary(report)) say(line);
  // Asked for by name: an answer is owed for each one.
  const empty = options.ids ? report.withoutContent : [];
  if (empty.length) say(`no content at: ${empty.join(', ')}`);
  return report.stopped || report.failed.length || report.missing.length || report.incomplete.length || empty.length ? 1 : 0;
}

main().then(code => { process.exitCode = code; }, error => { console.error(error.message); process.exitCode = 1; });
