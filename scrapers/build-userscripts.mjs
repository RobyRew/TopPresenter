#!/usr/bin/env node
//
// The userscripts, made from the same modules as the command:
//
//   node scrapers/build-userscripts.mjs            writes scrapers/<site>.user.js
//   node scrapers/build-userscripts.mjs --check    says whether they are current
//
// The modules import nothing from outside this folder, so each becomes a
// function that returns what it exports.

import { readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { VERSION } from './lib/tpsong.mjs';

const root = path.dirname(fileURLToPath(import.meta.url));
const ABOUT = {
  cantaricrestine: 'Songs of cantaricrestine.ro, through its public API: one book or all of them.',
  resursecrestine: 'Lyrics and chord charts of resursecrestine.ro: the open song or all of them.',
  ebiblia: 'Bible translations of ebiblia.ro with their words of Christ, notes, headings, cross-references and Strong’s numbers.',
  melodia: 'Saves the songs of melodia.ro that you open, with their chords, and shows which ones you do not have yet.',
  worshiptogether: 'Saves the songs of worshiptogether.com that you open, with chords, key, tempo and CCLI number, and shows which ones you do not have yet.',
};

async function bundle(entry, panel) {
  const order = [];
  const visit = async file => {
    if (order.some(module => module.file === file)) return;
    const text = await readFile(path.join(root, file), 'utf8'), names = [];
    const from = to => path.posix.join(path.posix.dirname(file), to);
    for (const m of text.matchAll(/^import .*? from '(\.[^']+)';$/gm)) await visit(from(m[1]));
    if (/^import .*? from '[^.]/m.test(text)) throw new Error(`${file} needs something a browser does not have`);
    const body = text
      .replace(/^import \{([^}]*)\} from '(\.[^']+)';$/gm, (_, list, to) => `const {${list.replace(/ as /g, ': ')}} = modules['${from(to)}'];`)
      .replace(/^export default /gm, () => { names.push('default: site'); return 'const site = '; })
      .replace(/^export ((?:async )?(?:function\*?|class|const) )([\w$]+)/gm, (_, kind, name) => { names.push(name); return kind + name; });
    if (/^(?:import|export)\b/m.test(body)) throw new Error(`${file}: an import or export this cannot rewrite`);
    order.push({ file, code: `modules['${file}'] = (() => {\n${body.trimEnd()}\nreturn { ${names.join(', ')} };\n})();` });
  };
  for (const file of [entry, panel]) await visit(file);
  return order.map(module => module.code).join('\n\n');
}

export async function userscript(name) {
  const { default: site } = await import(`./sites/${name}.mjs`);
  // One site is read whole, of another only what a person opens.
  const panel = site.isWhole ? 'userscript/panel.mjs' : 'userscript/visits-panel.mjs';
  const header = [
    ['name', `${site.name} → TopPresenter`], ['namespace', `toppresenter.${name}`], ['version', VERSION], ['description', ABOUT[name]],
    ...site.matches.map(match => ['match', match]), ['run-at', 'document-idle'], ['noframes', ''], ['grant', 'none'],
  ].map(([key, value]) => `// @${key.padEnd(12)} ${value}`.trimEnd());
  return `// ==UserScript==\n${header.join('\n')}\n// ==/UserScript==\n\n// Made by build-userscripts.mjs from lib/, sites/ and userscript/: change those.\n\n`
    + `(() => {\n'use strict';\nconst modules = {};\n\n${await bundle(`sites/${name}.mjs`, panel)}\n\nmodules['${panel}'].start(modules['sites/${name}.mjs'].default);\n})();\n`;
}

export const SITES = Object.keys(ABOUT);

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  for (const name of SITES) {
    const file = path.join(root, `${name}.user.js`), made = await userscript(name);
    if (!process.argv.includes('--check')) await writeFile(file, made);
    else if (await readFile(file, 'utf8').catch(() => '') !== made) { console.error(`${name}.user.js is not current`); process.exitCode = 1; }
  }
}
